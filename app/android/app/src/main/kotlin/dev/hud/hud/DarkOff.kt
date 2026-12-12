package dev.hud.hud

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.admin.DeviceAdminReceiver
import android.app.admin.DevicePolicyManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log

// Screen off in the dark, on again in the light (SCREENS-AND-WIDGETS §5, PERFORMANCE §1.2's one exception).
//
// The countdown runs in Dart while HUD is on screen. At zero, DarkOff.sleep() starts the light watch and locks the
// phone (Android's "device admin" force-lock, the only way an app may turn the screen off). While the screen is off
// nothing runs except a system alarm every CHECK_MS: it listens to the light sensor for LISTEN_MS and goes back to
// sleep. Light
// above the level twice in a row (a few seconds apart, so a flash does not count) wakes the screen and
// shows HUD over the lock screen. HUD coming back on screen for any reason stops the watch.

/** The device-admin receiver: HUD asks only for "lock the screen" (res/xml/device_admin.xml). */
class HudAdmin : DeviceAdminReceiver()

object DarkOff {
    private const val TAG = "HUD"
    private const val PREFS = "dark-off"
    private const val CHECK_MS = 5_000L // between readings while dark (15 s felt slow: about 20 s to wake)
    private const val CONFIRM_MS = 1_000L // a second reading after a bright one (Android makes it about 5 s)
    private const val HEAT_CHECK_MS = 30_000L // between battery readings while the screen is off for heat
    private const val LISTEN_MS = 500L // the sensor first repeats its last value; the brightest in this time counts
    const val EXTRA_WAKE = "dev.hud.hud.LIGHT_WAKE"

    fun admin(ctx: Context) = ComponentName(ctx, HudAdmin::class.java)

    fun adminActive(ctx: Context): Boolean =
        (ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager).isAdminActive(admin(ctx))

    fun adminRequest(ctx: Context): Intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
        .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, admin(ctx))
        .putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION,
            "HUD turns the screen off when the room has been dark for a while, and on again when the light comes " +
                "back. It only asks to lock the screen.")

    /** Start watching the light, then turn the screen off. False when the permission is missing. */
    fun sleep(ctx: Context, wakeLux: Float): Boolean {
        if (!adminActive(ctx)) return false
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putFloat("wakeLux", wakeLux).putBoolean("on", true).putInt("bright", 0).putString("mode", "light").apply()
        schedule(ctx, CHECK_MS)
        (ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager).lockNow()
        return true
    }

    /** Turned off by hand (double tap): no countdown. The light brings the screen back, but only after the room has
     *  been dark once, so switching off in a lit room does not wake it again at once. A touch, the power button or
     *  Huawei's double-tap-to-wake work as always. */
    fun sleepNow(ctx: Context, wakeLux: Float): Boolean {
        if (!adminActive(ctx)) return false
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putFloat("wakeLux", wakeLux).putBoolean("on", true).putInt("bright", 0)
            .putString("mode", "manual").putBoolean("seenDark", false).apply()
        schedule(ctx, CHECK_MS)
        (ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager).lockNow()
        return true
    }

    /** Too hot (battery care): turn the screen off and wake it when the battery is at or below [resumeC]. */
    fun sleepHot(ctx: Context, resumeC: Float): Boolean {
        if (!adminActive(ctx)) return false
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putFloat("resumeC", resumeC).putBoolean("on", true).putString("mode", "heat").apply()
        schedule(ctx, HEAT_CHECK_MS)
        (ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager).lockNow()
        return true
    }

    /** The battery's temperature in °C from Android's last battery state (no receiver kept), or null. */
    private fun batteryTemp(ctx: Context): Float? {
        val i = ctx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return null
        val t = i.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
        return if (t == Int.MIN_VALUE) null else t / 10f
    }

    /** HUD is on screen again (by light or by hand): stop watching. */
    fun stop(ctx: Context) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("on", false)) return
        p.edit().putBoolean("on", false).apply()
        (ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(pending(ctx))
    }

    private fun pending(ctx: Context): PendingIntent = PendingIntent.getBroadcast(
        ctx, 0, Intent(ctx, LightCheck::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun schedule(ctx: Context, inMs: Long) {
        // Inexact and allowed in idle: no exact-alarm permission needed. On the charger there is no Doze, so it
        // comes within seconds; off the charger Android may stretch it to minutes.
        (ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager).setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME_WAKEUP, SystemClock.elapsedRealtime() + inMs, pending(ctx))
    }

    /** One reading: the alarm's own wake lock holds the phone awake until done() is called. */
    internal fun check(ctx: Context, done: () -> Unit) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("on", false)) return done()
        val power = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        if (power.isInteractive) { // the screen was turned on by hand: HUD will stop the watch when it shows
            schedule(ctx, CHECK_MS)
            return done()
        }
        if (p.getString("mode", "light") == "heat") { // off for heat: wait for the battery to cool
            val t = batteryTemp(ctx)
            Log.i(TAG, "heat check: ${t ?: "no reading"} °C (wake at ${p.getFloat("resumeC", 38f)} or below)")
            if (t != null && t <= p.getFloat("resumeC", 38f)) {
                p.edit().putBoolean("on", false).apply()
                wakeUp(ctx)
            } else {
                schedule(ctx, HEAT_CHECK_MS)
            }
            return done()
        }
        readLux(ctx) { lux ->
            val wake = p.getFloat("wakeLux", 15f)
            val manual = p.getString("mode", "light") == "manual"
            if (manual && lux != null && lux <= wake) p.edit().putBoolean("seenDark", true).apply()
            val armed = !manual || p.getBoolean("seenDark", false)
            val bright = if (armed && lux != null && lux > wake) p.getInt("bright", 0) + 1 else 0
            Log.i(TAG, "dark check: ${lux ?: "no reading"} lux (wake above $wake)")
            p.edit().putInt("bright", bright).apply()
            if (bright >= 2) {
                Log.i(TAG, "light is back ($lux lux): waking the screen")
                p.edit().putBoolean("on", false).apply()
                wakeUp(ctx)
            } else {
                schedule(ctx, if (bright == 1) CONFIRM_MS else CHECK_MS)
            }
            done()
        }
    }

    private fun readLux(ctx: Context, then: (Float?) -> Unit) {
        val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = sm.getDefaultSensor(Sensor.TYPE_LIGHT) ?: return then(null)
        val handler = Handler(Looper.getMainLooper())
        var best: Float? = null
        val listener = object : SensorEventListener {
            override fun onSensorChanged(e: SensorEvent) {
                best = maxOf(best ?: e.values[0], e.values[0])
            }
            override fun onAccuracyChanged(s: Sensor?, a: Int) {}
        }
        sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_GAME, handler)
        handler.postDelayed({
            sm.unregisterListener(listener)
            then(best)
        }, LISTEN_MS)
    }

    @Suppress("DEPRECATION") // FULL_WAKE_LOCK + ACQUIRE_CAUSES_WAKEUP: still the way to light the screen on Android 8
    private fun wakeUp(ctx: Context) {
        val power = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        power.newWakeLock(
            PowerManager.FULL_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
            "hud:light-wake",
        ).acquire(5_000)
        ctx.startActivity(Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_WAKE, true))
    }
}

/** The alarm: one light reading while the screen is off. */
class LightCheck : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val result = goAsync()
        DarkOff.check(ctx.applicationContext) { result.finish() }
    }
}
