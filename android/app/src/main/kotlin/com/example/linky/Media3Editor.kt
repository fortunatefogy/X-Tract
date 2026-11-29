package com.example.linky

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.effect.Crop
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

object Media3Editor {
    fun trim(
        context: Context,
        inputPath: String,
        outputPath: String,
        startMs: Long,
        endMs: Long,
    ): String {
        val input = File(inputPath)
        if (!input.isFile) throw IllegalArgumentException("The source file is missing.")
        if (startMs < 0 || endMs <= startMs) {
            throw IllegalArgumentException("The trim range is invalid.")
        }
        val output = File(outputPath)
        if (output.exists()) output.delete()
        output.parentFile?.mkdirs()

        val clipping = MediaItem.ClippingConfiguration.Builder()
            .setStartPositionMs(startMs)
            .setEndPositionMs(endMs)
            .build()
        val mediaItem = MediaItem.Builder()
            .setUri(Uri.fromFile(input))
            .setClippingConfiguration(clipping)
            .build()
        val edited = EditedMediaItem.Builder(mediaItem).build()

        val latch = CountDownLatch(1)
        var failure: Exception? = null
        val transformer = Transformer.Builder(context)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(
                    composition: Composition,
                    exportResult: ExportResult,
                ) {
                    latch.countDown()
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    failure = exportException
                    latch.countDown()
                }
            })
            .build()

        Handler(Looper.getMainLooper()).post {
            try {
                transformer.start(edited, output.absolutePath)
            } catch (error: Exception) {
                failure = error
                latch.countDown()
            }
        }

        if (!latch.await(10, TimeUnit.MINUTES)) {
            transformer.cancel()
            throw IllegalStateException("The trim operation timed out.")
        }
        failure?.let { throw it }
        if (!output.isFile || output.length() <= 0L) {
            throw IllegalStateException("The trimmed file was not written.")
        }
        return output.absolutePath
    }

    fun crop(
        context: Context,
        inputPath: String,
        outputPath: String,
        left: Double,
        right: Double,
        top: Double,
        bottom: Double,
    ): String {
        val input = File(inputPath)
        if (!input.isFile) throw IllegalArgumentException("The source file is missing.")
        if (left < 0 || right < 0 || top < 0 || bottom < 0 ||
            left + right >= 1 || top + bottom >= 1
        ) {
            throw IllegalArgumentException("The crop range is invalid.")
        }
        val output = File(outputPath)
        if (output.exists()) output.delete()
        output.parentFile?.mkdirs()

        val effect = Crop(
            (-1.0 + 2.0 * left).toFloat(),
            (1.0 - 2.0 * right).toFloat(),
            (-1.0 + 2.0 * bottom).toFloat(),
            (1.0 - 2.0 * top).toFloat(),
        )
        val mediaItem = MediaItem.Builder().setUri(Uri.fromFile(input)).build()
        val edited = EditedMediaItem.Builder(mediaItem)
            .setEffects(Effects(emptyList(), listOf(effect)))
            .build()
        runTransformer(context, edited, output, "crop")
        return output.absolutePath
    }

    fun splitByChapters(
        context: Context,
        inputPath: String,
        outputDirectory: String,
        baseName: String,
        segments: List<Map<String, Any?>>,
    ): List<String> {
        val input = File(inputPath)
        if (!input.isFile) throw IllegalArgumentException("The source file is missing.")
        val directory = File(outputDirectory)
        directory.mkdirs()
        val results = mutableListOf<String>()
        segments.forEachIndexed { index, segment ->
            val startMs = (segment["startMs"] as? Number)?.toLong()
                ?: throw IllegalArgumentException("A chapter start is missing.")
            val endMs = (segment["endMs"] as? Number)?.toLong()
                ?: throw IllegalArgumentException("A chapter end is missing.")
            val title = (segment["title"] as? String)
                ?.replace(Regex("""[\\/:*?"<>|]"""), " ")
                ?.trim()
                ?.take(60)
                ?.ifBlank { "Chapter ${index + 1}" }
                ?: "Chapter ${index + 1}"
            val output = File(directory, "$baseName-${index + 1}-$title.mp4")
            results.add(trim(context, inputPath, output.absolutePath, startMs, endMs))
        }
        return results
    }

    fun multiCut(
        context: Context,
        inputPath: String,
        outputPath: String,
        segments: List<Map<String, Any?>>,
    ): String {
        val input = File(inputPath)
        if (!input.isFile) throw IllegalArgumentException("The source file is missing.")
        if (segments.isEmpty()) {
            throw IllegalArgumentException("No cut ranges were provided.")
        }
        val output = File(outputPath)
        if (output.exists()) output.delete()
        output.parentFile?.mkdirs()
        val items = segments.map { segment ->
            val startMs = (segment["startMs"] as? Number)?.toLong()
                ?: throw IllegalArgumentException("A cut start is missing.")
            val endMs = (segment["endMs"] as? Number)?.toLong()
                ?: throw IllegalArgumentException("A cut end is missing.")
            val clipping = MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(startMs)
                .setEndPositionMs(endMs)
                .build()
            EditedMediaItem.Builder(
                MediaItem.Builder()
                    .setUri(Uri.fromFile(input))
                    .setClippingConfiguration(clipping)
                    .build(),
            ).build()
        }
        val sequence = EditedMediaItemSequence.Builder(items).build()
        val composition = Composition.Builder(sequence).build()

        val latch = CountDownLatch(1)
        var failure: Exception? = null
        val transformer = Transformer.Builder(context)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(
                    composition: Composition,
                    exportResult: ExportResult,
                ) {
                    latch.countDown()
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    failure = exportException
                    latch.countDown()
                }
            })
            .build()
        Handler(Looper.getMainLooper()).post {
            try {
                transformer.start(composition, output.absolutePath)
            } catch (error: Exception) {
                failure = error
                latch.countDown()
            }
        }
        if (!latch.await(10, TimeUnit.MINUTES)) {
            transformer.cancel()
            throw IllegalStateException("The multi-cut operation timed out.")
        }
        failure?.let { throw it }
        if (!output.isFile || output.length() <= 0L) {
            throw IllegalStateException("The multi-cut output was not written.")
        }
        return output.absolutePath
    }

    private fun runTransformer(
        context: Context,
        edited: EditedMediaItem,
        output: File,
        label: String,
    ) {
        val latch = CountDownLatch(1)
        var failure: Exception? = null
        val transformer = Transformer.Builder(context)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(
                    composition: Composition,
                    exportResult: ExportResult,
                ) {
                    latch.countDown()
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    failure = exportException
                    latch.countDown()
                }
            })
            .build()
        Handler(Looper.getMainLooper()).post {
            try {
                transformer.start(edited, output.absolutePath)
            } catch (error: Exception) {
                failure = error
                latch.countDown()
            }
        }
        if (!latch.await(10, TimeUnit.MINUTES)) {
            transformer.cancel()
            throw IllegalStateException("The $label operation timed out.")
        }
        failure?.let { throw it }
        if (!output.isFile || output.length() <= 0L) {
            throw IllegalStateException("The $label output was not written.")
        }
    }
}
