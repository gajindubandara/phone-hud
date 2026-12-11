package dev.hud.hud

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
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
class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Only while this window is visible; Android drops it when HUD leaves the screen.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun onDestroy() {
        multicast(false)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hud/platform").setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> result.success(filesDir.absolutePath)
                // The phone's battery for the top bar: Android's last battery broadcast (no receiver kept).
                "battery" -> {
                    val i = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                    val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                    val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                    val status = i?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                    result.success(mapOf(
                        "percent" to if (level < 0 || scale <= 0) -1 else level * 100 / scale,
                        "charging" to (status == BatteryManager.BATTERY_STATUS_CHARGING ||
                                       status == BatteryManager.BATTERY_STATUS_FULL),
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
