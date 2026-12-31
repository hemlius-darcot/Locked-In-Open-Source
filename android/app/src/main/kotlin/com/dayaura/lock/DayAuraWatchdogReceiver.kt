package com.dayaura.lock

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class DayAuraWatchdogReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_RESTART_GUARD = "com.dayaura.lock.RESTART_GUARD"
        const val ACTION_RELOAD_SETTINGS = "com.dayaura.lock.RELOAD_SETTINGS"
        const val ACTION_TIME_LOCK_EXPIRED = "com.dayaura.lock.TIME_LOCK_EXPIRED"

        private const val WATCHDOG_REQUEST_CODE = 999
        private const val EXPIRY_REQUEST_CODE = 998
        const val DEFAULT_BACKUP_WATCHDOG_MS = 5 * 60_000L

        fun scheduleWatchdog(context: Context, delayMs: Long = DEFAULT_BACKUP_WATCHDOG_MS) {
            try {
                val intent = Intent(context, DayAuraWatchdogReceiver::class.java).apply {
                    action = ACTION_RESTART_GUARD
                }
                val pi = PendingIntent.getBroadcast(
                    context,
                    WATCHDOG_REQUEST_CODE,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val triggerAt = System.currentTimeMillis() + delayMs

                // Only use exact alarms for immediate crash/kill recovery (<= 5s).
                // Routine backup checks use Doze-friendly inexact wakeup so CPU can sleep.
                if (delayMs <= 5_000L) {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                            am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                        } else {
                            am.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                        }
                    } catch (_: SecurityException) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                        } else {
                            am.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                        }
                    }
                } else {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                    } else {
                        am.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                    }
                }
            } catch (_: Exception) {}
        }

        /**
         * Schedules a single exact alarm at the Time Lock end timestamp so apps unfreeze
         * on time without polling every 10 seconds while the screen is off.
         */
        fun scheduleTimeLockExpiryAlarm(context: Context, untilEpochMs: Long) {
            try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val intent = Intent(context, DayAuraWatchdogReceiver::class.java).apply {
                    action = ACTION_TIME_LOCK_EXPIRED
                }
                val pi = PendingIntent.getBroadcast(
                    context,
                    EXPIRY_REQUEST_CODE,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                if (untilEpochMs <= System.currentTimeMillis()) {
                    am.cancel(pi)
                    return
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, untilEpochMs + 250L, pi)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                        am.setExact(AlarmManager.RTC_WAKEUP, untilEpochMs + 250L, pi)
                    } else {
                        am.set(AlarmManager.RTC_WAKEUP, untilEpochMs + 250L, pi)
                    }
                } catch (_: SecurityException) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, untilEpochMs + 250L, pi)
                    } else {
                        am.set(AlarmManager.RTC_WAKEUP, untilEpochMs + 250L, pi)
                    }
                }
            } catch (_: Exception) {}
        }

        fun cancelWatchdogAlarms(context: Context) {
            try {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val watchdogPi = PendingIntent.getBroadcast(
                    context,
                    WATCHDOG_REQUEST_CODE,
                    Intent(context, DayAuraWatchdogReceiver::class.java).apply {
                        action = ACTION_RESTART_GUARD
                    },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                am.cancel(watchdogPi)
                val expiryPi = PendingIntent.getBroadcast(
                    context,
                    EXPIRY_REQUEST_CODE,
                    Intent(context, DayAuraWatchdogReceiver::class.java).apply {
                        action = ACTION_TIME_LOCK_EXPIRED
                    },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                am.cancel(expiryPi)
            } catch (_: Exception) {}
        }
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null) return
        val action = intent?.action ?: ""

        when (action) {
            ACTION_RELOAD_SETTINGS -> {
                DayAuraAccessibilityService.reloadAllSettings()
            }
            ACTION_RESTART_GUARD,
            ACTION_TIME_LOCK_EXPIRED,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_USER_PRESENT -> {
                DayAuraAccessibilityService.reloadAllSettings()

                // If Time Lock is active, ensure all protection layers are running
                val prefs = context.getSharedPreferences("locked_in_prefs", Context.MODE_PRIVATE)
                val mode = prefs.getString("locked_in_mode", "") ?: ""
                val until = prefs.getLong("time_lock_until_epoch", prefs.getLong("locked_in_until_epoch", 0L))
                val isTimeLock = mode == "time_lock" && System.currentTimeMillis() < until
                val distractionPrefs = context.getSharedPreferences("distraction_apps_prefs", Context.MODE_PRIVATE)
                val vpnShieldEnabled = distractionPrefs.getBoolean("vpn_shield_enabled", false)

                if (isTimeLock) {
                    DayAuraDeviceAdminReceiver.suspendAllDistractingApps(context, true)
                    DayAuraDeviceAdminReceiver.enableKernelPrivateDns(context, true)
                    DayAuraDeviceAdminReceiver.enforceChromeEnterprisePolicies(context, true)
                }

                if (isTimeLock || vpnShieldEnabled) {
                    try {
                        val guardianIntent = Intent(context, DayAuraGuardianService::class.java)
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                context.startForegroundService(guardianIntent)
                            } else {
                                context.startService(guardianIntent)
                            }
                        } catch (_: Exception) {
                            context.startService(guardianIntent)
                        }
                    } catch (_: Exception) {}
                }

                if (!isTimeLock && vpnShieldEnabled) {
                    try {
                        if (android.net.VpnService.prepare(context) == null) {
                            val vpnIntent = Intent(context, DayAuraDnsVpnService::class.java)
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    context.startForegroundService(vpnIntent)
                                } else {
                                    context.startService(vpnIntent)
                                }
                            } catch (_: Exception) {
                                context.startService(vpnIntent)
                            }
                        }
                    } catch (_: Exception) {}
                }

                // Battery-friendly watchdog: exact one-shot expiry alarm + 5 min backup check
                if (isTimeLock) {
                    scheduleTimeLockExpiryAlarm(context, until)
                    scheduleWatchdog(context, DEFAULT_BACKUP_WATCHDOG_MS)
                } else if (vpnShieldEnabled) {
                    scheduleWatchdog(context, DEFAULT_BACKUP_WATCHDOG_MS)
                } else {
                    cancelWatchdogAlarms(context)
                    try {
                        context.stopService(Intent(context, DayAuraGuardianService::class.java))
                    } catch (_: Exception) {}
                    if (mode == "time_lock") {
                        // Time Lock has elapsed, un-suspend distracting apps and restore settings
                        DayAuraDeviceAdminReceiver.suspendAllDistractingApps(context, false)
                        DayAuraDeviceAdminReceiver.bindAlwaysOnVpn(context, false)
                        DayAuraDeviceAdminReceiver.enableKernelPrivateDns(context, false)
                        DayAuraDeviceAdminReceiver.enforceChromeEnterprisePolicies(context, false)
                    }
                }
            }
        }
    }
}
