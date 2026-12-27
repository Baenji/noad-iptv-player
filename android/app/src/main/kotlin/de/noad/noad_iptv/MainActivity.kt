package de.noad.noad_iptv

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Rational
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** Bild-in-Bild, Systemlautstärke und Bildschirmhelligkeit für die Flutter-Oberfläche. */
class MainActivity : FlutterActivity() {
    private val pipAction = "de.noad.noad_iptv.PIP_TOGGLE"
    private var channel: MethodChannel? = null

    private var pipWanted = false
    private var playing = false
    private var videoWidth = 16
    private var videoHeight = 9

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == pipAction) channel?.invokeMethod("togglePlay", null)
        }
    }

    private val audio get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private val pipSupported
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Lautstärketasten regeln immer die Medienlautstärke.
        volumeControlStream = AudioManager.STREAM_MUSIC
        ContextCompat.registerReceiver(
            this, receiver, IntentFilter(pipAction), ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    override fun onDestroy() {
        unregisterReceiver(receiver)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noad/device")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "pipSupported" -> result.success(pipSupported)
                "updatePip" -> {
                    pipWanted = call.argument<Boolean>("wanted") ?: false
                    playing = call.argument<Boolean>("playing") ?: false
                    videoWidth = call.argument<Int>("width") ?: 16
                    videoHeight = call.argument<Int>("height") ?: 9
                    applyPipParams()
                    result.success(null)
                }
                "enterPip" -> result.success(enterPip())
                "getVolume" -> {
                    val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    result.success(audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max)
                }
                "setVolume" -> {
                    val v = (call.argument<Double>("value") ?: 0.0).coerceIn(0.0, 1.0)
                    val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    try {
                        audio.setStreamVolume(AudioManager.STREAM_MUSIC, (v * max).roundToInt(), 0)
                    } catch (_: SecurityException) {
                        // „Nicht stören“ kann das Ändern verbieten.
                    }
                    result.success(null)
                }
                "getBrightness" -> result.success(currentBrightness())
                "setBrightness" -> {
                    // -1 = wieder die Systemhelligkeit verwenden.
                    val v = call.argument<Double>("value") ?: -1.0
                    val lp = window.attributes
                    lp.screenBrightness = if (v < 0) -1f else v.coerceIn(0.01, 1.0).toFloat()
                    window.attributes = lp
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun currentBrightness(): Double {
        val own = window.attributes.screenBrightness
        if (own >= 0) return own.toDouble()
        return try {
            (Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255.0).coerceIn(0.0, 1.0)
        } catch (_: Exception) {
            0.5
        }
    }

    private fun pipParams(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        // Android erlaubt nur Seitenverhältnisse zwischen 1:2,39 und 2,39:1.
        val ratio = (videoWidth.toDouble() / videoHeight.coerceAtLeast(1)).coerceIn(0.42, 2.38)
        val intent = PendingIntent.getBroadcast(
            this, 1, Intent(pipAction).setPackage(packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val label = if (playing) "Pause" else "Weiter"
        val icon = if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val b = PictureInPictureParams.Builder()
            .setAspectRatio(Rational((ratio * 1000).roundToInt(), 1000))
            .setActions(listOf(RemoteAction(Icon.createWithResource(this, icon), label, label, intent)))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            b.setAutoEnterEnabled(pipWanted && playing)
            b.setSeamlessResizeEnabled(true)
        }
        return b.build()
    }

    private fun applyPipParams() {
        if (!pipSupported) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) pipParams()?.let { setPictureInPictureParams(it) }
        } catch (_: Exception) {
        }
    }

    private fun enterPip(): Boolean {
        if (!pipSupported || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            pipParams()?.let { enterPictureInPictureMode(it) } ?: false
        } catch (_: Exception) {
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Ab Android 12 übernimmt setAutoEnterEnabled.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S && pipWanted && playing) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pipChanged", isInPictureInPictureMode)
    }
}
