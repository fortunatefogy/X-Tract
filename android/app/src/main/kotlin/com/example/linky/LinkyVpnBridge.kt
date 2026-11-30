package com.example.linky

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import de.blinkt.openvpn.core.ConfigParser
import de.blinkt.openvpn.core.ConnectionStatus
import de.blinkt.openvpn.core.OpenVPNService
import de.blinkt.openvpn.core.ProfileManager
import de.blinkt.openvpn.core.VPNLaunchHelper
import de.blinkt.openvpn.core.VpnStatus
import io.flutter.plugin.common.MethodChannel
import java.io.StringReader

/**
 * Thin bridge between Flutter and the bundled OpenVPN engine. Adapted from
 * OpenGateVPN's VpnManager (GPL) but exposes state/telemetry instead of a UI.
 */
object LinkyVpnBridge {
    private const val TAG = "LinkyVpn"

    @Volatile
    private var channel: MethodChannel? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var listenersAttached = false

    @Volatile
    private var statsEnabled = true

    private val stateListener = object : VpnStatus.StateListener {
        override fun updateState(
            state: String?,
            logmessage: String?,
            localizedResId: Int,
            level: ConnectionStatus?,
            intent: Intent?,
        ) {
            val payload = mapOf(
                "state" to state,
                "message" to logmessage,
                "level" to level?.name,
            )
            mainHandler.post {
                try {
                    channel?.invokeMethod("onVpnState", payload)
                } catch (_: Exception) {
                }
            }
        }

        override fun setConnectedVPN(uuid: String?) {}
    }

    private val byteListener = VpnStatus.ByteCountListener { input, output, diffIn, diffOut ->
        if (statsEnabled) {
            mainHandler.post {
                try {
                    channel?.invokeMethod(
                        "onVpnStats",
                        mapOf(
                            "inBytes" to input,
                            "outBytes" to output,
                            "diffIn" to diffIn,
                            "diffOut" to diffOut,
                        ),
                    )
                } catch (_: Exception) {
                }
            }
        }
    }

    fun attach(methodChannel: MethodChannel) {
        channel = methodChannel
        statsEnabled = true
        if (listenersAttached) return
        listenersAttached = true
        try {
            VpnStatus.addStateListener(stateListener)
            VpnStatus.addByteCountListener(byteListener)
        } catch (error: Throwable) {
            Log.e(TAG, "Could not attach OpenVPN listeners", error)
        }
    }

    fun detach() {
        channel = null
    }

    /** Pauses per-second byte forwarding while the app is backgrounded. */
    fun setForeground(active: Boolean) {
        statsEnabled = active
    }

    fun snapshot(): Map<String, Any?> = mapOf(
        "active" to runCatching { VpnStatus.isVPNActive() }.getOrDefault(false),
    )

    /** Launches the tunnel; returns false when the profile could not be parsed/launched. */
    fun start(context: Context, base64Config: String): Boolean {
        return try {
            val decoded = Base64.decode(base64Config, Base64.DEFAULT)
            var config = String(decoded, Charsets.UTF_8)

            // Match OpenGateVPN: fail fast, avoid a fixed local port, clean exit.
            if (!config.contains("nobind")) config += "\nnobind\n"
            if (!config.contains("connect-retry-max")) {
                config += "\nconnect-retry-max 2\nconnect-timeout 8\nresolv-retry 2\n"
            }
            if (!config.contains("explicit-exit-notify")) {
                config += "\nexplicit-exit-notify 2\n"
            }
            // VPN Gate/SoftEther profiles normally rely on server-pushed routes;
            // force a full tunnel explicitly so all app traffic goes through it.
            if (!config.contains("redirect-gateway")) {
                config += "\nredirect-gateway def1\n"
            }

            val parser = ConfigParser()
            parser.parseConfig(StringReader(config))
            val profile = parser.convertProfile()
            // VPN Gate relays accept anonymous connections with placeholder credentials.
            profile.mUsername = "vpn"
            profile.mPassword = "vpn"
            profile.mProfileCreator = context.packageName

            ProfileManager.setTemporaryProfile(context, profile)
            VPNLaunchHelper.startOpenVpn(profile, context, "Linky VPN", true)
            true
        } catch (error: Exception) {
            Log.e(TAG, "Failed to start VPN", error)
            false
        }
    }

    fun stop(context: Context): Boolean {
        return try {
            ProfileManager.setConntectedVpnProfileDisconnected(context)
            val intent = Intent(context, OpenVPNService::class.java).apply {
                action = OpenVPNService.DISCONNECT_VPN
            }
            context.startService(intent)
            true
        } catch (error: Exception) {
            Log.e(TAG, "Failed to stop VPN", error)
            false
        }
    }
}
