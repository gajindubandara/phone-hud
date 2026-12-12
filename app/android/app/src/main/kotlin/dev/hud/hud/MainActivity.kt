package dev.hud.hud

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.BatteryManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import androidx.core.content.FileProvider
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// A few small things done here instead of with plugins (smaller APK, less code loaded at start):
// keep the screen on, the app's private folder, night-dim brightness, the paired computers' keys sealed with a
// key from Android's Keystore (SECURITY §3, §10), the Wi-Fi multicast lock for discovery, and the device name.
class MainActivity : FlutterActivity(), SensorEventListener {
    private var multicastLock: WifiManager.MulticastLock? = null
    private var channel: MethodChannel? = null
    private var luxWanted = false // Dart wants light readings (screen-off in the dark is on)
    private var luxOn = false
    private var lastLux = -1f
    private var lastLuxAt = 0L

    // HUD shows over the lock screen when the phone has no secure lock (a swipe-only lock hides nothing, and the
    // clock should be there after any wake-up: the power button, Huawei's double tap, the light). With a PIN,
    // pattern or password it is over the lock screen only right after a light wake: cleared whenever the screen goes
    // off. (Not in onStop: this Huawei reports the stop late, after the wake-up.)
    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) = overLockScreen(false)
    }

    // The charger plugged in or out, told to Dart at once for the top bar's battery (only while HUD is on screen).
    private val power = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            channel?.invokeMethod("power", i.action == Intent.ACTION_POWER_CONNECTED)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Only while this window is visible; Android drops it when HUD leaves the screen.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        registerReceiver(screenOff, IntentFilter(Intent.ACTION_SCREEN_OFF))
        overLockScreen(false)
        lightWake(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        lightWake(intent)
    }

    override fun onResume() {
        super.onResume()
        DarkOff.stop(this) // on screen again, by light or by hand
        listenLux(luxWanted)
        registerReceiver(power, IntentFilter().apply {
            addAction(Intent.ACTION_POWER_CONNECTED)
            addAction(Intent.ACTION_POWER_DISCONNECTED)
        })
    }

    override fun onPause() {
        unregisterReceiver(power)
        listenLux(false)
        super.onPause()
    }

    override fun onDestroy() {
        unregisterReceiver(screenOff)
        multicast(false)
        super.onDestroy()
    }

    /** Woken by the light (DarkOff): show HUD over the lock screen and turn the screen on. */
    private fun lightWake(i: Intent?) {
        if (i?.getBooleanExtra(DarkOff.EXTRA_WAKE, false) != true) return
        overLockScreen(true)
        channel?.invokeMethod("lightWake", null) // Dart goes back to Home (the clock)
    }

    @Suppress("DEPRECATION")
    private fun overLockScreen(turnOn: Boolean) {
        val secure = (getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager).isDeviceSecure
        val show = turnOn || !secure
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(show)
            setTurnScreenOn(turnOn)
        } else {
            val a = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED
            val b = WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) window.addFlags(a) else window.clearFlags(a)
            if (turnOn) window.addFlags(b) else window.clearFlags(b)
        }
    }

    /** The light sensor while HUD is on screen, for the countdown: changes of at least 1 lux and 10 %, at most
     *  one a second, sent to Dart. */
    private fun listenLux(on: Boolean) {
        if (on == luxOn) return
        val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val s = sm.getDefaultSensor(Sensor.TYPE_LIGHT) ?: return
        luxOn = on
        if (on) {
            lastLux = -1f
            sm.registerListener(this, s, SensorManager.SENSOR_DELAY_NORMAL)
        } else {
            sm.unregisterListener(this)
        }
    }

    override fun onSensorChanged(e: SensorEvent) {
        val v = e.values[0]
        val now = SystemClock.elapsedRealtime()
        val delta = kotlin.math.abs(v - lastLux)
        if (lastLux >= 0 && (delta < 1f || delta < lastLux * 0.1f) && now - lastLuxAt < 30_000) return
        if (now - lastLuxAt < 1_000 && lastLux >= 0) return
        lastLux = v
        lastLuxAt = now
        channel?.invokeMethod("lux", v.toDouble())
    }

    override fun onAccuracyChanged(s: Sensor?, a: Int) {}

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hud/platform")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                // Screen off in the dark (DarkOff.kt).
                "lightListen" -> {
                    luxWanted = call.arguments == true
                    listenLux(luxWanted)
                    result.success(getSystemService(SensorManager::class.java)?.getDefaultSensor(Sensor.TYPE_LIGHT) != null)
                }
                "darkOffAllowed" -> result.success(DarkOff.adminActive(this))
                "darkOffAsk" -> {
                    startActivity(DarkOff.adminRequest(this))
                    result.success(null)
                }
                "screenOff" -> result.success(DarkOff.sleep(this, ((call.arguments as? Double) ?: 15.0).toFloat()))
                "sleepNow" -> result.success(DarkOff.sleepNow(this, ((call.arguments as? Double) ?: 15.0).toFloat()))
                "heatOff" -> result.success(DarkOff.sleepHot(this, ((call.arguments as? Double) ?: 38.0).toFloat()))
                "filesDir" -> result.success(filesDir.absolutePath)
                // A checked update (app_update.dart): Android's own install screen, which installs it only if it is
                // signed with HUD's key. HUD may first need "Install unknown apps", which the user allows in Settings.
                "installApk" -> {
                    val file = File(call.arguments as String)
                    if (file.parentFile?.canonicalPath != File(filesDir, "updates").canonicalPath || !file.isFile) {
                        result.error("path", "not an update", null)
                    } else if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        result.success("permission")
                    } else {
                        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success("ok")
                    }
                }
                // The phone's battery for the top bar: Android's last battery broadcast (no receiver kept).
                "battery" -> {
                    val i = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                    val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                    val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                    val plugged = i?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
                    result.success(mapOf(
                        "percent" to if (level < 0 || scale <= 0) -1 else level * 100 / scale,
                        "charging" to (plugged != 0), // on the charger (also when full)
                        "temp" to (i?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
                            ?.takeIf { it != Int.MIN_VALUE }?.let { it / 10.0 }),
                    ))
                }
                // Night dim: this window's brightness, 0.0–1.0, or a negative value for the system's own.
                "setBrightness" -> {
                    val v = (call.arguments as? Double) ?: -1.0
                    window.attributes = window.attributes.apply {
                        screenBrightness = if (v < 0) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                                           else v.toFloat().coerceIn(0.01f, 1f)
                    }
                    result.success(null)
                }
                "secretLoad" -> result.success(Secrets.load(this))
                "secretSave" -> {
                    val text = call.arguments as? String
                    if (text == null) result.error("arg", "text expected", null)
                    else try {
                        Secrets.save(this, text)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("keystore", e.javaClass.simpleName, null)
                    }
                }
                "multicast" -> {
                    multicast(call.arguments == true)
                    result.success(null)
                }
                "deviceName" -> result.success(
                    Settings.Global.getString(contentResolver, "device_name")?.takeIf { it.isNotBlank() }
                        ?: "${Build.MANUFACTURER} ${Build.MODEL}")
                else -> result.notImplemented()
            }
        }
    }

    /** Android drops broadcast packets for apps without this lock; held only while HUD is on screen. */
    private fun multicast(on: Boolean) {
        if (on) {
            if (multicastLock == null) {
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                multicastLock = wifi.createMulticastLock("hud-discovery").apply { setReferenceCounted(false) }
            }
            multicastLock?.takeIf { !it.isHeld }?.acquire()
        } else {
            multicastLock?.takeIf { it.isHeld }?.release()
        }
    }
}

/**
 * One small text (the paired computers and their keys, as JSON), sealed with AES-GCM under a key that lives in
 * Android's Keystore and never leaves it. The sealed bytes are a file in the app's private folder; the app is
 * excluded from backups (allowBackup=false), and a backup would be useless without the Keystore key anyway.
 */
private object Secrets {
    private const val ALIAS = "hud-secrets"
    private const val FILE = "secrets.bin"
    private const val IV_BYTES = 12

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build())
        return gen.generateKey()
    }

    fun load(ctx: Context): String? {
        val f = File(ctx.filesDir, FILE)
        if (!f.exists()) return null
        return try {
            val bytes = f.readBytes()
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, IV_BYTES))
            String(c.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES), Charsets.UTF_8)
        } catch (e: Exception) {
            // Keystore key gone (e.g. app data moved) or file damaged: the computers must be paired again.
            Log.w("HUD", "secrets unreadable: ${e.javaClass.simpleName}")
            null
        }
    }

    fun save(ctx: Context, text: String) {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        val sealed = c.iv + c.doFinal(text.toByteArray(Charsets.UTF_8))
        val tmp = File(ctx.filesDir, "$FILE.tmp")
        tmp.writeBytes(sealed)
        if (!tmp.renameTo(File(ctx.filesDir, FILE))) throw java.io.IOException("rename failed")
    }
}
