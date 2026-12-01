package com.example.linky

import android.app.ActivityManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

object ExtractorProgress {
    @Volatile
    var channel: MethodChannel? = null

    private val mainHandler = Handler(Looper.getMainLooper())

    @JvmStatic
    fun report(taskId: String, progress: Double) {
        val current = channel ?: return
        mainHandler.post {
            current.invokeMethod(
                "extractorProgress",
                mapOf("taskId" to taskId, "progress" to progress),
            )
        }
    }
}

abstract class LinkyFlutterActivity : AudioServiceFragmentActivity() {
    private var pendingSharedText: String? = null
    private var pendingBrowserUrl: String? = null
    private var shareChannel: MethodChannel? = null
    private val deepLinkHandler = Handler(Looper.getMainLooper())
    private var extractorChannel: MethodChannel? = null
    private val extractorExecutor = Executors.newSingleThreadExecutor()
    private val thumbnailExecutor = Executors.newFixedThreadPool(2)
    private val mediaExecutor = Executors.newFixedThreadPool(4)
    private var vpnPermissionResult: MethodChannel.Result? = null
    private val vpnPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { activityResult ->
        val pending = vpnPermissionResult
        vpnPermissionResult = null
        pending?.success(activityResult.resultCode == RESULT_OK)
    }

    protected open val shareModeName: String get() = "main"
    protected open val supportsShare: Boolean get() = false

    // Each activity owns its engine. Sharing one cached engine across the main
    // activity and the transparent share activity let a detached FlutterView
    // still deliver viewport metrics, which crashed with
    // "FlutterJNI is not attached to native" during layout.
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val engine = FlutterEngine(context)
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
            listOf(shareModeName, sharedText(intent) ?: ""),
        )
        return engine
    }

    override fun onDestroy() {
        if (ExtractorProgress.channel === extractorChannel) {
            ExtractorProgress.channel = null
        }
        shareChannel = null
        extractorChannel = null
        vpnPermissionResult = null
        LinkyVpnBridge.detach()
        extractorExecutor.shutdownNow()
        thumbnailExecutor.shutdownNow()
        mediaExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun isOnWifi(): Boolean {
        val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return false
        val network = manager.activeNetwork ?: return false
        val capabilities = manager.getNetworkCapabilities(network) ?: return false
        return capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }

    protected open fun announceMode() {
        shareChannel?.invokeMethod("shareModeChanged", shareModeName == "share")
    }

    /// Re-attach the shared yt-dlp progress bridge to this activity's engine,
    /// e.g. after a transparent share activity took it over and closed.
    protected fun restoreProgressChannel() {
        extractorChannel?.let { ExtractorProgress.channel = it }
    }

    protected open fun onShareReady() {}

    protected fun announceHidden(hidden: Boolean) {
        shareChannel?.invokeMethod("appHidden", hidden)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingSharedText = sharedText(intent)
        pendingBrowserUrl = intent?.getStringExtra("browser_url")
        intent?.removeExtra("browser_url")
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "linky/share_intent")
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getLaunchMode" -> {
                    result.success(shareModeName)
                }
                "minimizeSharePopup" -> {
                    moveTaskToBack(true)
                    result.success(true)
                }
                "shareReady" -> {
                    onShareReady()
                    result.success(true)
                }
                "closeSharePopup" -> {
                    result.success(true)
                    finish()
                }
                "getInitialSharedText" -> {
                    result.success(pendingSharedText)
                    pendingSharedText = null
                }
                "openInBrowser" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("invalid_url", "A page URL is required.", null)
                    } else if (supportsShare) {
                        startActivity(
                            Intent(this, MainActivity::class.java).apply {
                                addFlags(
                                    Intent.FLAG_ACTIVITY_NEW_TASK or
                                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                                )
                                putExtra("browser_url", url)
                            },
                        )
                        result.success(true)
                        finish()
                    } else {
                        shareChannel?.invokeMethod("openBrowser", url)
                        result.success(true)
                    }
                }
                "saveToGallery" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("invalid_path", "A file path is required.", null)
                    } else {
                        try {
                            result.success(saveToGallery(File(path)).toString())
                        } catch (error: Exception) {
                            result.error("gallery_save_failed", error.message, null)
                        }
                    }
                }
                "shareFile" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("invalid_path", "A file path is required.", null)
                    } else {
                        try {
                            launchFileIntent(path, Intent.ACTION_SEND)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("share_failed", error.message, null)
                        }
                    }
                }
                "shareFiles" -> {
                    val paths = call.argument<List<String>>("paths")
                    if (paths.isNullOrEmpty()) {
                        result.error("invalid_path", "At least one file path is required.", null)
                    } else {
                        try {
                            launchFilesIntent(paths)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("share_failed", error.message, null)
                        }
                    }
                }
                "openWithFile" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("invalid_path", "A file path is required.", null)
                    } else {
                        try {
                            launchFileIntent(path, Intent.ACTION_VIEW)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("open_with_failed", error.message, null)
                        }
                    }
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("invalid_path", "A file path is required.", null)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName"),
                            ),
                        )
                        result.error(
                            "install_permission",
                            "Allow Linky to install unknown apps, then try again.",
                            null,
                        )
                    } else {
                        try {
                            val apk = File(path)
                            if (!apk.isFile) {
                                throw IllegalArgumentException("The update file does not exist.")
                            }
                            val uri =
                                FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileprovider",
                                    apk,
                                )
                            val installIntent =
                                Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(
                                        uri,
                                        "application/vnd.android.package-archive",
                                    )
                                    addFlags(
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                            Intent.FLAG_ACTIVITY_NEW_TASK,
                                    )
                                }
                            startActivity(installIntent)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("install_failed", error.message, null)
                        }
                    }
                }
                "setAsRingtone" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("invalid_path", "A file path is required.", null)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                        !Settings.System.canWrite(this)
                    ) {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_WRITE_SETTINGS,
                                Uri.parse("package:$packageName"),
                            ),
                        )
                        result.error(
                            "write_settings",
                            "Allow modifying system settings, then try again.",
                            null,
                        )
                    } else {
                        try {
                            val source = File(path)
                            if (!source.isFile) {
                                throw IllegalArgumentException("The audio file does not exist.")
                            }
                            val kind = call.argument<String>("kind") ?: "ringtone"
                            val mime =
                                MimeTypeMap.getSingleton()
                                    .getMimeTypeFromExtension(source.extension.lowercase())
                                    ?: "audio/*"
                            val values =
                                ContentValues().apply {
                                    put(MediaStore.MediaColumns.DISPLAY_NAME, source.name)
                                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                        put(
                                            MediaStore.MediaColumns.RELATIVE_PATH,
                                            Environment.DIRECTORY_RINGTONES,
                                        )
                                    }
                                }
                            val collection =
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    MediaStore.Audio.Media.getContentUri(
                                        MediaStore.VOLUME_EXTERNAL_PRIMARY,
                                    )
                                } else {
                                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                                }
                            val uri =
                                contentResolver.insert(collection, values)
                                    ?: throw IllegalStateException("Could not add the audio file.")
                            contentResolver.openOutputStream(uri)?.use { output ->
                                source.inputStream().use { input -> input.copyTo(output) }
                            }
                            val type =
                                when (kind) {
                                    "alarm" -> RingtoneManager.TYPE_ALARM
                                    "notification" -> RingtoneManager.TYPE_NOTIFICATION
                                    else -> RingtoneManager.TYPE_RINGTONE
                                }
                            RingtoneManager.setActualDefaultRingtoneUri(this, type, uri)
                            result.success(uri.toString())
                        } catch (error: Exception) {
                            result.error("ringtone_failed", error.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "linky/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getMemoryInfo" -> {
                        try {
                            val manager =
                                getSystemService(ACTIVITY_SERVICE) as ActivityManager
                            val info = ActivityManager.MemoryInfo()
                            manager.getMemoryInfo(info)
                            result.success(
                                mapOf(
                                    "availableBytes" to info.availMem,
                                    "totalBytes" to info.totalMem,
                                    "thresholdBytes" to info.threshold,
                                    "lowMemory" to info.lowMemory,
                                ),
                            )
                        } catch (error: Exception) {
                            result.error("memory_info_failed", error.message, null)
                        }
                    }
                    "getStorageInfo" -> {
                        try {
                            val stat = StatFs(filesDir.absolutePath)
                            result.success(
                                mapOf(
                                    "freeBytes" to stat.availableBytes,
                                    "totalBytes" to stat.totalBytes,
                                ),
                            )
                        } catch (error: Exception) {
                            result.error("storage_info_failed", error.message, null)
                        }
                    }
                    "getExternalDirs" -> {
                        try {
                            result.success(
                                getExternalFilesDirs(null)
                                    .filterNotNull()
                                    .map { it.absolutePath },
                            )
                        } catch (error: Exception) {
                            result.error("external_dirs_failed", error.message, null)
                        }
                    }
                    "saveToPublicDownloads" -> {
                        val path = call.argument<String>("path")
                        val displayName = call.argument<String>("displayName")
                        if (path == null || displayName == null) {
                            result.error(
                                "invalid_public_download",
                                "File path and display name are required.",
                                null,
                            )
                        } else {
                            try {
                                result.success(
                                    saveToPublicDownloads(File(path), displayName) != null,
                                )
                            } catch (error: Exception) {
                                result.error(
                                    "public_download_failed",
                                    error.message,
                                    null,
                                )
                            }
                        }
                    }
                    "openFolder" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("invalid_path", "A folder path is required.", null)
                        } else {
                            try {
                                val directory = File(path)
                                if (!directory.exists()) directory.mkdirs()
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileprovider",
                                    directory,
                                )
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "vnd.android.document/directory")
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (error: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "decryptAes128" -> {
                        val data = call.argument<ByteArray>("data")
                        val key = call.argument<ByteArray>("key")
                        val iv = call.argument<ByteArray>("iv")
                        if (data == null || key == null || iv == null) {
                            result.error(
                                "invalid_aes_input",
                                "Encrypted data, key, and IV are required.",
                                null,
                            )
                        } else {
                            mediaExecutor.execute {
                                try {
                                    val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
                                    cipher.init(
                                        Cipher.DECRYPT_MODE,
                                        SecretKeySpec(key, "AES"),
                                        IvParameterSpec(iv),
                                    )
                                    val decrypted = cipher.doFinal(data)
                                    runOnUiThread { result.success(decrypted) }
                                } catch (error: Exception) {
                                    try {
                                        val cipher = Cipher.getInstance("AES/CBC/NoPadding")
                                        cipher.init(
                                            Cipher.DECRYPT_MODE,
                                            SecretKeySpec(key, "AES"),
                                            IvParameterSpec(iv),
                                        )
                                        val decrypted = cipher.doFinal(data)
                                        runOnUiThread { result.success(decrypted) }
                                    } catch (fallback: Exception) {
                                        runOnUiThread {
                                            result.error(
                                                "decrypt_failed",
                                                fallback.message ?: "AES-128 decryption failed.",
                                                null,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                    "remuxMedia" -> {
                        val inputPath = call.argument<String>("inputPath")
                        val outputPath = call.argument<String>("outputPath")
                        if (inputPath == null || outputPath == null) {
                            result.error(
                                "invalid_remux_input",
                                "Input and output paths are required.",
                                null,
                            )
                        } else {
                            mediaExecutor.execute {
                                try {
                                    MediaMuxerHelper.remux(inputPath, outputPath)
                                    runOnUiThread { result.success(outputPath) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "remux_failed",
                                            error.message ?: "The file could not be remuxed.",
                                            null,
                                        )
                                    }
                                }
                            }
                        }
                    }
                    "extractAudio" -> {
                        val inputPath = call.argument<String>("inputPath")
                        val outputPath = call.argument<String>("outputPath")
                        if (inputPath == null || outputPath == null) {
                            result.error(
                                "invalid_audio_input",
                                "Input and output paths are required.",
                                null,
                            )
                        } else {
                            mediaExecutor.execute {
                                try {
                                    MediaMuxerHelper.extractAudio(inputPath, outputPath)
                                    runOnUiThread { result.success(outputPath) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "extract_audio_failed",
                                            error.message ?: "The audio track could not be extracted.",
                                            null,
                                        )
                                    }
                                }
                            }
                        }
                    }
                    "muxMedia" -> {
                        val videoPath = call.argument<String>("videoPath")
                        val audioPath = call.argument<String>("audioPath")
                        val outputPath = call.argument<String>("outputPath")
                        if (videoPath == null || audioPath == null || outputPath == null) {
                            result.error(
                                "invalid_mux_input",
                                "Video, audio, and output paths are required.",
                                null,
                            )
                        } else {
                            mediaExecutor.execute {
                                try {
                                    MediaMuxerHelper.mux(videoPath, audioPath, outputPath)
                                    runOnUiThread { result.success(outputPath) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "mux_failed",
                                            error.message ?: "The tracks could not be merged.",
                                            null,
                                        )
                                    }
                                }
                            }
                        }
                    }
                    "getVideoThumbnail" -> {
                        val path = call.argument<String>("path")
                        val maxSize = call.argument<Int>("maxSize") ?: 256
                        if (path == null) {
                            result.error("invalid_path", "A file path is required.", null)
                        } else {
                            thumbnailExecutor.execute {
                                try {
                                    val output = videoThumbnail(File(path), maxSize)
                                    runOnUiThread { result.success(output) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "thumbnail_failed",
                                            error.message
                                                ?: "The thumbnail could not be created.",
                                            null,
                                        )
                                    }
                                }
                            }
                        }
                    }
                    "enterPip" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                            result.success(false)
                        } else {
                            try {
                                val params = PictureInPictureParams.Builder().build()
                                result.success(enterPictureInPictureMode(params))
                            } catch (error: Exception) {
                                result.error(
                                    "pip_failed",
                                    error.message ?: "Picture-in-picture failed.",
                                    null,
                                )
                            }
                        }
                    }
                    "getSystemAccent" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            try {
                                result.success(getColor(android.R.color.system_accent1_500))
                            } catch (error: Exception) {
                                result.success(0)
                            }
                        } else {
                            result.success(0)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "linky/notifications")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "downloadProgress" -> {
                            val taskId = call.argument<String>("taskId")
                            if (taskId.isNullOrBlank()) {
                                result.error(
                                    "invalid_task",
                                    "A download task id is required.",
                                    null,
                                )
                            } else {
                                showDownloadProgress(
                                    taskId = taskId,
                                    title = call.argument<String>("title")
                                        ?: "Media download",
                                    progress = call.argument<Int>("progress") ?: 0,
                                    indeterminate =
                                        call.argument<Boolean>("indeterminate")
                                            ?: false,
                                )
                                result.success(true)
                            }
                        }
                        "downloadComplete" -> {
                            showDownloadComplete(
                                title = call.argument<String>("title")
                                    ?: "Media download",
                                taskId = call.argument<String>("taskId"),
                                uploader = call.argument<String>("uploader"),
                                filePath = call.argument<String>("filePath"),
                            )
                            result.success(true)
                        }
                        "dismissNotification" -> {
                            val taskId = call.argument<String>("taskId")
                            if (!taskId.isNullOrBlank()) dismissNotification(taskId)
                            result.success(true)
                        }
                        "startDownloadService" -> {
                            DownloadForegroundService.start(this)
                            result.success(true)
                        }
                        "stopDownloadService" -> {
                            DownloadForegroundService.stop(this)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("notification_failed", error.message, null)
                }
            }
        val channel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "linky/extractor")
        extractorChannel = channel
        ExtractorProgress.channel = channel
        channel
            .setMethodCallHandler { call, result ->
                if (call.method == "isOnWifi") {
                    result.success(isOnWifi())
                    return@setMethodCallHandler
                }
                val engineMethods = setOf(
                    "engineInfo",
                    "latestEngineVersion",
                    "updateEngine",
                    "rollbackEngine",
                    "tagAudio",
                    "tagChapters",
                    "setYoutubeAuth",
                )
                if (call.method != "extractWithYtDlp" &&
                    call.method != "downloadWithYtDlp" &&
                    call.method != "extractPlaylist" &&
                    call.method !in engineMethods) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val url = call.argument<String>("url")
                if (call.method !in engineMethods && url.isNullOrBlank()) {
                    result.error("invalid_url", "A media page URL is required.", null)
                    return@setMethodCallHandler
                }
                val tagPath = call.argument<String>("path")
                if ((call.method == "tagAudio" || call.method == "tagChapters") &&
                    tagPath.isNullOrBlank()
                ) {
                    result.error("invalid_path", "A media file path is required.", null)
                    return@setMethodCallHandler
                }
                val cookieText = call.argument<String>("cookieText") ?: ""
                val formatId = call.argument<String>("formatId")
                val outputDirectory = call.argument<String>("outputDirectory")
                val audioFormatId = call.argument<String>("audioFormatId") ?: ""
                val videoUrl = call.argument<String>("videoUrl") ?: ""
                val audioUrl = call.argument<String>("audioUrl") ?: ""
                val headers = call.argument<String>("headers") ?: ""
                val outputName = call.argument<String>("outputName") ?: ""
                val videoMimeType = call.argument<String>("videoMimeType") ?: ""
                val audioMimeType = call.argument<String>("audioMimeType") ?: ""
                val taskId = call.argument<String>("taskId") ?: ""
                if (call.method == "downloadWithYtDlp" &&
                    (formatId.isNullOrBlank() || outputDirectory.isNullOrBlank())) {
                    result.error("invalid_download", "The selected media format or download folder is missing.", null)
                    return@setMethodCallHandler
                }
                extractorExecutor.execute {
                    try {
                        if (!Python.isStarted()) {
                            Python.start(AndroidPlatform(applicationContext))
                        }
                        val module = Python.getInstance().getModule(
                            if (call.method == "tagAudio" || call.method == "tagChapters") {
                                "linky_tags"
                            } else {
                                "linky_ytdlp"
                            },
                        )
                        val output = when (call.method) {
                            "tagAudio" -> module.callAttr(
                                "tag_audio",
                                tagPath,
                                call.argument<String>("metadata") ?: "",
                            ).toString()
                            "tagChapters" -> module.callAttr(
                                "tag_chapters",
                                tagPath,
                                call.argument<String>("chapters") ?: "[]",
                            ).toString()
                            "setYoutubeAuth" -> module.callAttr(
                                "set_youtube_auth",
                                call.argument<String>("poToken") ?: "",
                                call.argument<String>("visitorData") ?: "",
                            ).toString()
                            "engineInfo" -> module.callAttr("engine_info").toString()
                            "latestEngineVersion" -> module.callAttr(
                                "latest_engine_version",
                                call.argument<String>("channel") ?: "stable",
                            ).toString()
                            "updateEngine" -> module.callAttr(
                                "update_engine",
                                call.argument<String>("channel") ?: "stable",
                            ).toString()
                            "rollbackEngine" -> module.callAttr("rollback_engine").toString()
                            "extractPlaylist" -> module.callAttr(
                                "extract_playlist",
                                url,
                                cookieText,
                            ).toString()
                            "downloadWithYtDlp" -> module.callAttr(
                                "download",
                                url,
                                formatId,
                                outputDirectory,
                                cookieText,
                                audioFormatId,
                                videoUrl,
                                audioUrl,
                                headers,
                                outputName,
                                videoMimeType,
                                audioMimeType,
                                taskId,
                            ).toString()
                            else -> module.callAttr("extract", url, cookieText).toString()
                        }
                        runOnUiThread { result.success(output) }
                    } catch (error: Exception) {
                        runOnUiThread {
                            val code = when (call.method) {
                                "downloadWithYtDlp" -> "download_failed"
                                "engineInfo" -> "engine_info_failed"
                                "tagAudio" -> "tag_failed"
                                "tagChapters" -> "tag_failed"
                                "latestEngineVersion" -> "engine_info_failed"
                                "updateEngine" -> "engine_update_failed"
                                "rollbackEngine" -> "engine_rollback_failed"
                                else -> "extraction_failed"
                            }
                            result.error(
                                code,
                                error.message ?: "On-device yt-dlp request failed.",
                                null,
                            )
                        }
                    }
                }
            }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "linky/media_editor",
        ).setMethodCallHandler { call, result ->
            val input = call.argument<String>("input")
            val output = call.argument<String>("output")
            if (input.isNullOrBlank()) {
                result.error("invalid_input", "The source file is missing.", null)
                return@setMethodCallHandler
            }
            mediaExecutor.execute {
                try {
                    val payload: Any? = when (call.method) {
                        "trim" -> {
                            val startMs = (call.argument<Number>("startMs"))?.toLong()
                            val endMs = (call.argument<Number>("endMs"))?.toLong()
                            if (output.isNullOrBlank() || startMs == null || endMs == null) {
                                throw IllegalArgumentException("The trim range is missing.")
                            }
                            Media3Editor.trim(
                                applicationContext,
                                input,
                                output,
                                startMs,
                                endMs,
                            )
                        }
                        "crop" -> {
                            if (output.isNullOrBlank()) {
                                throw IllegalArgumentException("The crop output is missing.")
                            }
                            Media3Editor.crop(
                                applicationContext,
                                input,
                                output,
                                call.argument<Number>("left")?.toDouble() ?: 0.0,
                                call.argument<Number>("right")?.toDouble() ?: 0.0,
                                call.argument<Number>("top")?.toDouble() ?: 0.0,
                                call.argument<Number>("bottom")?.toDouble() ?: 0.0,
                            )
                        }
                        "split" -> {
                            val directory = call.argument<String>("outputDirectory")
                            val baseName = call.argument<String>("baseName") ?: "chapter"
                            val raw = call.argument<List<Map<String, Any?>>>("segments")
                                ?: throw IllegalArgumentException("No chapters were provided.")
                            Media3Editor.splitByChapters(
                                applicationContext,
                                input,
                                directory
                                    ?: throw IllegalArgumentException("The output folder is missing."),
                                baseName,
                                raw,
                            )
                        }
                        "multiCut" -> {
                            if (output.isNullOrBlank()) {
                                throw IllegalArgumentException("The output file is missing.")
                            }
                            val raw = call.argument<List<Map<String, Any?>>>("segments")
                                ?: throw IllegalArgumentException("No cut ranges were provided.")
                            Media3Editor.multiCut(
                                applicationContext,
                                input,
                                output,
                                raw,
                            )
                        }
                        else -> {
                            runOnUiThread { result.notImplemented() }
                            return@execute
                        }
                    }
                    runOnUiThread { result.success(payload) }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error("editor_failed", error.message ?: "Editing failed.", null)
                    }
                }
            }
        }
        // Only the main activity owns the VPN bridge; the transparent share
        // activity runs its own Flutter engine and must not steal the channel.
        if (!supportsShare) {
            val vpnChannel = MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "linky/vpn",
            )
            LinkyVpnBridge.attach(vpnChannel)
            vpnChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "preparePermission" -> {
                        val intent = VpnService.prepare(this)
                        if (intent == null) {
                            result.success(true)
                        } else {
                            vpnPermissionResult = result
                            try {
                                vpnPermissionLauncher.launch(intent)
                            } catch (error: Exception) {
                                vpnPermissionResult = null
                                result.error("vpn_permission", error.message, null)
                            }
                        }
                    }
                    "connect" -> {
                        val config = call.argument<String>("config")
                        if (config.isNullOrBlank()) {
                            result.error(
                                "invalid_config",
                                "The server configuration is missing.",
                                null,
                            )
                        } else {
                            result.success(LinkyVpnBridge.start(applicationContext, config))
                        }
                    }
                    "disconnect" -> result.success(LinkyVpnBridge.stop(applicationContext))
                    "status" -> result.success(LinkyVpnBridge.snapshot())
                    else -> result.notImplemented()
                }
            }
        }
        announceMode()
        if (supportsShare) {
            pendingSharedText?.let { shareChannel?.invokeMethod("sharedText", it) }
        } else {
            pendingSharedText?.let { text ->
                deepLinkHandler.postDelayed(
                    { shareChannel?.invokeMethod("sharedText", text) },
                    700,
                )
                pendingSharedText = null
            }
            pendingBrowserUrl?.let { url ->
                deepLinkHandler.postDelayed(
                    { shareChannel?.invokeMethod("openBrowser", url) },
                    700,
                )
            }
            pendingBrowserUrl = null
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (supportsShare && isShareIntent(intent)) {
            pendingSharedText = sharedText(intent)
            announceMode()
            pendingSharedText?.let { shareChannel?.invokeMethod("sharedText", it) }
            return
        }
        if (!supportsShare && intent.action == Intent.ACTION_VIEW && intent.data?.scheme == "linky") {
            val text = sharedText(intent)
            announceMode()
            if (!text.isNullOrBlank()) {
                deepLinkHandler.postDelayed(
                    { shareChannel?.invokeMethod("sharedText", text) },
                    250,
                )
            }
            return
        }
        announceMode()
        val browserUrl = intent.getStringExtra("browser_url")
        if (browserUrl != null) {
            intent.removeExtra("browser_url")
            shareChannel?.invokeMethod("openBrowser", browserUrl)
            return
        }
        if (intent.getBooleanExtra("open_downloads", false)) {
            shareChannel?.invokeMethod("openDownloads", true)
        }
    }

    protected fun isShareIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        return intent.action == Intent.ACTION_SEND ||
            intent.action == Intent.ACTION_SEND_MULTIPLE ||
            (intent.action == Intent.ACTION_VIEW && intent.data != null)
    }

    private fun sharedText(intent: Intent?): String? {
        val data = intent?.data
        if (data?.scheme == "linky") {
            val deepLink = data.getQueryParameter("url") ?: data.getQueryParameter("text")
            if (!deepLink.isNullOrBlank()) return deepLink
        }
        val text = intent?.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        return text?.takeIf { it.isNotBlank() } ?: data?.toString()
    }

    private fun showDownloadProgress(
        taskId: String,
        title: String,
        progress: Int,
        indeterminate: Boolean,
    ) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "linky_download_progress"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    channelId,
                    "Download progress",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                },
            )
        }
        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(if (indeterminate) "Downloading." else "$progress%")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(downloadsPendingIntent())
        if (indeterminate) {
            builder.setProgress(0, 0, true)
        } else {
            val clamped = progress.coerceIn(0, 100)
            builder.setProgress(100, clamped, false)
            if (Build.VERSION.SDK_INT >= 36) {
                builder.setStyle(
                    NotificationCompat.ProgressStyle().setProgress(clamped),
                )
            }
        }
        if (Build.VERSION.SDK_INT >= 36) {
            builder.setShortCriticalText(
                if (indeterminate) "Downloading" else "$progress%",
            )
            builder.setRequestPromotedOngoing(true)
        }
        manager.notify(notificationId(taskId), builder.build())
    }

    private fun showDownloadComplete(
        title: String,
        taskId: String?,
        uploader: String?,
        filePath: String?,
    ) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "linky_downloads"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    channelId,
                    "Downloads",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
        }
        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("Download complete")
            .setContentText(if (uploader.isNullOrBlank()) title else "$title · $uploader")
            .setAutoCancel(true)
            .setContentIntent(downloadsPendingIntent())
        if (!filePath.isNullOrBlank()) {
            val file = File(filePath)
            if (file.exists()) {
                notificationThumbnail(filePath)?.let { builder.setLargeIcon(it) }
                builder.addAction(
                    android.R.drawable.ic_menu_share,
                    "Share",
                    shareFilePendingIntent(file, title.hashCode()),
                )
            }
        }
        manager.notify(
            if (taskId.isNullOrBlank()) title.hashCode() else notificationId(taskId),
            builder.build(),
        )
    }

    private fun notificationThumbnail(path: String): Bitmap? {
        return try {
            val retriever = android.media.MediaMetadataRetriever()
            retriever.setDataSource(path)
            val frame = retriever.getFrameAtTime(1_000_000)
            retriever.release()
            frame
        } catch (_: Exception) {
            null
        }
    }

    private fun shareFilePendingIntent(file: File, requestCode: Int): PendingIntent {
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = contentResolver.getType(uri) ?: "*/*"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return PendingIntent.getActivity(
            this,
            requestCode,
            Intent.createChooser(shareIntent, "Share download"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun dismissNotification(taskId: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(notificationId(taskId))
    }

    private fun notificationId(taskId: String): Int = taskId.hashCode()

    private fun downloadsPendingIntent(): PendingIntent {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra("open_downloads", true)
        }
        return PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun launchFileIntent(path: String, action: String) {
        val file = File(path)
        if (!file.isFile) {
            throw IllegalArgumentException("The selected file no longer exists.")
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val extension = file.extension.lowercase()
        val mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
            ?: "application/octet-stream"
        val intent = Intent(action).apply {
            if (action == Intent.ACTION_SEND) {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = ClipData.newRawUri(file.name, uri)
            } else {
                setDataAndType(uri, mimeType)
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (action == Intent.ACTION_VIEW) {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        }
        startActivity(
            Intent.createChooser(
                intent,
                if (action == Intent.ACTION_SEND) "Share file" else "Open with",
            ),
        )
    }

    private fun launchFilesIntent(paths: List<String>) {
        val files = paths.map { File(it) }
        if (files.any { !it.isFile }) {
            throw IllegalArgumentException("One or more selected files no longer exist.")
        }
        val uris = ArrayList<Uri>(files.size)
        val mimes = ArrayList<String>(files.size)
        for (file in files) {
            uris.add(FileProvider.getUriForFile(this, "$packageName.fileprovider", file))
            val extension = file.extension.lowercase()
            mimes.add(
                MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
                    ?: "application/octet-stream",
            )
        }
        val first = mimes.first()
        val type = when {
            mimes.all { it == first } -> first
            mimes.all { it.substringBefore('/') == first.substringBefore('/') } ->
                "${first.substringBefore('/')}/*"
            else -> "*/*"
        }
        val clip = ClipData.newRawUri(files.first().name, uris.first())
        for (index in 1 until uris.size) {
            clip.addItem(ClipData.Item(uris[index]))
        }
        val intent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            this.type = type
            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            clipData = clip
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "Share files"))
    }

    private fun saveToPublicDownloads(file: File, displayName: String): Uri? {
        if (!file.isFile) throw IllegalArgumentException("The file no longer exists.")
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val extension = file.extension.lowercase()
        val mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
            ?: "application/octet-stream"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/Comet")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection =
            MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val resolver = contentResolver
        val destination = resolver.insert(collection, values)
            ?: throw IllegalStateException("Android could not add the file to Downloads.")
        try {
            val output = resolver.openOutputStream(destination)
                ?: throw IllegalStateException("Android could not open the Downloads file.")
            file.inputStream().use { input -> output.use { input.copyTo(it) } }
            resolver.update(
                destination,
                ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) },
                null,
                null,
            )
            return destination
        } catch (error: Exception) {
            resolver.delete(destination, null, null)
            throw error
        }
    }

    private fun videoThumbnail(file: File, maxSize: Int): String? {
        if (!file.isFile) return null
        val size = maxSize.coerceIn(48, 1024)
        val directory = File(cacheDir, "video_thumbs").apply { mkdirs() }
        val key = hashOf(
            "${file.absolutePath}|${file.lastModified()}|${file.length()}|$size",
        )
        val target = File(directory, "$key.jpg")
        if (target.isFile && target.length() > 0) return target.absolutePath

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(file.absolutePath)
            val frame = retriever.getFrameAtTime(
                0,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
            ) ?: retriever.frameAtTime ?: return null

            val rotation = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            val rotated = if (rotation % 360 != 0) {
                val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
                Bitmap.createBitmap(frame, 0, 0, frame.width, frame.height, matrix, true)
            } else {
                frame
            }

            val longest = maxOf(rotated.width, rotated.height)
            val scaled = if (longest > size && longest > 0) {
                val ratio = size.toFloat() / longest
                Bitmap.createScaledBitmap(
                    rotated,
                    (rotated.width * ratio).toInt().coerceAtLeast(1),
                    (rotated.height * ratio).toInt().coerceAtLeast(1),
                    true,
                )
            } else {
                rotated
            }

            FileOutputStream(target).use { output ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 82, output)
            }

            if (scaled !== frame && !scaled.isRecycled) scaled.recycle()
            if (rotated !== frame && rotated !== scaled && !rotated.isRecycled) {
                rotated.recycle()
            }
            if (!frame.isRecycled) frame.recycle()

            return if (target.isFile && target.length() > 0) target.absolutePath else null
        } finally {
            retriever.release()
        }
    }

    private fun hashOf(value: String): String {
        val digest = MessageDigest.getInstance("MD5").digest(value.toByteArray())
        return digest.joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    private fun saveToGallery(file: File): Uri {
        if (!file.isFile) throw IllegalArgumentException("The downloaded file no longer exists.")
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            throw UnsupportedOperationException("Gallery saving requires Android 10 or later.")
        }

        val extension = file.extension.lowercase()
        val mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
            ?: when (extension) {
                "avif" -> "image/avif"
                "m4v" -> "video/x-m4v"
                "mov" -> "video/quicktime"
                "3gp" -> "video/3gpp"
                else -> throw IllegalArgumentException("This file format cannot be saved to Gallery.")
            }
        val isVideo = mimeType.startsWith("video/")
        if (!isVideo && !mimeType.startsWith("image/")) {
            throw IllegalArgumentException("Only image and video files can be saved to Gallery.")
        }

        val collection = if (isVideo) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
        val relativePath = if (isVideo) "Movies/Comet" else "Pictures/Comet"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val destination = resolver.insert(collection, values)
            ?: throw IllegalStateException("Android could not add the file to Gallery.")

        try {
            val output = resolver.openOutputStream(destination)
                ?: throw IllegalStateException("Android could not open the Gallery file.")
            file.inputStream().use { input -> output.use { input.copyTo(it) } }
            val publishedValues = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            resolver.update(destination, publishedValues, null, null)
            return destination
        } catch (error: Exception) {
            resolver.delete(destination, null, null)
            throw error
        }
    }
}



