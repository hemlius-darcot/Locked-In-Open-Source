package com.dayaura.lock

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile

class DayAuraPackageInstallReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        if (intent.action != Intent.ACTION_PACKAGE_ADDED) return

        val packageName = intent.data?.schemeSpecificPart ?: return
        if (packageName == context.packageName || DAYAURA_APP_PACKAGES.contains(packageName)) return // never freeze Locked In or companion DayAura

        val isReplacing = intent.getBooleanExtra(Intent.EXTRA_REPLACING, false)
        if (isReplacing) return // ignore app updates

        val isTimeLock = DayAuraDeviceAdminReceiver.isTimeLockActive(context)
        Log.i("DayAuraInstall", "New app installed: $packageName, TimeLock active: $isTimeLock")

        if (isTimeLock) {
            if (isApprovedGuardApp(context, packageName)) {
                DayAuraDeviceAdminReceiver.suspendSingleApp(context, packageName, false)
                unmarkFrozenGuardApp(context, packageName)
                return
            }

            // 1. Instant Hardware Freeze via Device Owner (0ms - Gray Icon)
            DayAuraDeviceAdminReceiver.suspendSingleApp(context, packageName, true)
            markFrozenGuardApp(context, packageName)

            // 2. Fetch app label
            val pm = context.packageManager
            val appLabel = try {
                val appInfo = pm.getApplicationInfo(packageName, 0)
                pm.getApplicationLabel(appInfo).toString()
            } catch (_: Exception) {
                packageName
            }

            // 3. Save to cross-process disk-backed pending queue
            val newlyAdded = savePendingApp(context, packageName, appLabel)

            // 4. Notify Flutter UI (direct if main process, or cross-process explicit broadcast from :guardian)
            val sentDirect = MainActivity.sendAppInstallEventToFlutter(packageName, appLabel)
            if (!sentDirect) {
                try {
                    val reloadIntent = Intent(ACTION_RELOAD_SMART_GUARD).apply {
                        setPackage(context.packageName)
                        putExtra("packageName", packageName)
                        putExtra("appName", appLabel)
                    }
                    context.sendBroadcast(reloadIntent)
                } catch (_: Exception) {}
            }

            // 5. Post High-Priority Notification informing user that Smart Guard is inspecting
            if (newlyAdded) {
                showSmartInstallScanningNotification(context, packageName, appLabel)
            }
        }
    }

    private fun showSmartInstallScanningNotification(context: Context, packageName: String, appLabel: String) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channelId = "dayaura_smart_install_guard"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val chan = NotificationChannel(
                    channelId,
                    "DayAura Smart Install Guard",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Notifications for newly installed app inspection under Time Lock"
                }
                nm.createNotificationChannel(chan)
            }

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pi = if (launchIntent != null) {
                PendingIntent.getActivity(context, 7788, launchIntent, flags)
            } else null

            val notif = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("🛡️ Smart Guard: $appLabel Suspended")
                .setContentText("App frozen by Device Owner. AI inspection is active.")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .apply {
                    if (pi != null) setContentIntent(pi)
                }
                .build()

            nm.notify(packageName.hashCode(), notif)
        } catch (e: Exception) {
            Log.e("DayAuraInstall", "Notification error: ", e)
        }
    }

    companion object {
        val DAYAURA_APP_PACKAGES = setOf("com.dayaura.app", "com.example.routine_app")
        const val ACTION_RELOAD_SMART_GUARD = "com.dayaura.lock.RELOAD_SMART_GUARD"
        private const val STATE_FILE_NAME = "smart_install_guard_state.json"
        private const val LOCK_FILE_NAME = "smart_install_guard_state.lock"
        private val stateLock = Any()

        private fun stateFile(context: Context): File = File(context.filesDir, STATE_FILE_NAME)
        private fun lockFile(context: Context): File = File(context.filesDir, LOCK_FILE_NAME)

        private inline fun <T> withLockedState(context: Context, writeBack: Boolean, block: (JSONObject) -> T): T {
            synchronized(stateLock) {
                context.filesDir.mkdirs()
                RandomAccessFile(lockFile(context), "rw").use { raf ->
                    val channelLock = raf.channel.lock()
                    try {
                        val file = stateFile(context)
                        val state = if (file.exists()) {
                            try {
                                JSONObject(file.readText())
                            } catch (_: Exception) {
                                JSONObject()
                            }
                        } else {
                            migrateFromLegacyPrefs(context)
                        }
                        ensureSchema(state)
                        val result = block(state)
                        if (writeBack || !file.exists()) {
                            val tmp = File(context.filesDir, "$STATE_FILE_NAME.tmp")
                            tmp.writeText(state.toString())
                            if (!tmp.renameTo(file)) {
                                file.writeText(state.toString())
                                tmp.delete()
                            }
                        }
                        return result
                    } finally {
                        try {
                            channelLock.release()
                        } catch (_: Exception) {}
                    }
                }
            }
        }

        private fun migrateFromLegacyPrefs(context: Context): JSONObject {
            val state = JSONObject()
            val pendingObj = JSONObject()
            val frozenArr = JSONArray()
            val approvedArr = JSONArray()
            try {
                val prefs = context.getSharedPreferences("smart_install_guard_prefs", Context.MODE_PRIVATE)
                val legacyPending = prefs.getStringSet("pending_packages", emptySet()) ?: emptySet()
                for (item in legacyPending) {
                    val parts = item.split("|||")
                    val pkg = parts.getOrNull(0) ?: ""
                    val label = parts.getOrNull(1) ?: pkg
                    if (pkg.isNotEmpty()) {
                        pendingObj.put(pkg, label)
                    }
                }
                val legacyFrozen = prefs.getStringSet("frozen_guard_packages", emptySet()) ?: emptySet()
                for (pkg in legacyFrozen) {
                    if (pkg.isNotEmpty()) frozenArr.put(pkg)
                }
                val legacyApproved = prefs.getStringSet("approved_guard_packages", emptySet()) ?: emptySet()
                for (pkg in legacyApproved) {
                    if (pkg.isNotEmpty()) approvedArr.put(pkg)
                }
            } catch (_: Exception) {}
            state.put("pending", pendingObj)
            state.put("frozen", frozenArr)
            state.put("approved", approvedArr)
            return state
        }

        private fun ensureSchema(state: JSONObject) {
            if (state.optJSONObject("pending") == null) state.put("pending", JSONObject())
            if (state.optJSONArray("frozen") == null) state.put("frozen", JSONArray())
            if (state.optJSONArray("approved") == null) state.put("approved", JSONArray())
        }

        private fun jsonArrayToSet(arr: JSONArray?): MutableSet<String> {
            val set = LinkedHashSet<String>()
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    val v = arr.optString(i, "")
                    if (v.isNotEmpty()) set.add(v)
                }
            }
            return set
        }

        private fun setToJsonArray(set: Set<String>): JSONArray {
            val arr = JSONArray()
            for (item in set) {
                if (item.isNotEmpty()) arr.put(item)
            }
            return arr
        }

        fun savePendingApp(context: Context, pkg: String, label: String): Boolean {
            if (pkg.isEmpty()) return false
            return withLockedState(context, writeBack = true) { state ->
                val pending = state.getJSONObject("pending")
                val isNew = !pending.has(pkg)
                pending.put(pkg, if (label.isNotEmpty()) label else pkg)
                isNew
            }
        }

        fun removePendingApp(context: Context, pkg: String) {
            if (pkg.isEmpty()) return
            withLockedState(context, writeBack = true) { state ->
                state.getJSONObject("pending").remove(pkg)
            }
        }

        fun getPendingApps(context: Context): List<Map<String, String>> {
            return withLockedState(context, writeBack = false) { state ->
                val pending = state.getJSONObject("pending")
                val list = mutableListOf<Map<String, String>>()
                val keys = pending.keys()
                while (keys.hasNext()) {
                    val pkg = keys.next()
                    if (pkg.isNotEmpty()) {
                        val label = pending.optString(pkg, pkg).ifEmpty { pkg }
                        list.add(mapOf("packageName" to pkg, "appName" to label))
                    }
                }
                list
            }
        }

        fun isPendingGuardApp(context: Context, pkg: String): Boolean {
            if (pkg.isEmpty()) return false
            return withLockedState(context, writeBack = false) { state ->
                state.getJSONObject("pending").has(pkg)
            }
        }

        fun markFrozenGuardApp(context: Context, pkg: String) {
            if (pkg.isEmpty()) return
            withLockedState(context, writeBack = true) { state ->
                val frozen = jsonArrayToSet(state.optJSONArray("frozen"))
                frozen.add(pkg)
                state.put("frozen", setToJsonArray(frozen))
                val approved = jsonArrayToSet(state.optJSONArray("approved"))
                if (approved.remove(pkg)) {
                    state.put("approved", setToJsonArray(approved))
                }
            }
        }

        fun unmarkFrozenGuardApp(context: Context, pkg: String) {
            if (pkg.isEmpty()) return
            withLockedState(context, writeBack = true) { state ->
                val frozen = jsonArrayToSet(state.optJSONArray("frozen"))
                if (frozen.remove(pkg)) {
                    state.put("frozen", setToJsonArray(frozen))
                }
            }
        }

        fun getFrozenGuardApps(context: Context): Set<String> {
            return withLockedState(context, writeBack = false) { state ->
                jsonArrayToSet(state.optJSONArray("frozen"))
            }
        }

        fun markApprovedGuardApp(context: Context, pkg: String) {
            if (pkg.isEmpty()) return
            withLockedState(context, writeBack = true) { state ->
                val approved = jsonArrayToSet(state.optJSONArray("approved"))
                approved.add(pkg)
                state.put("approved", setToJsonArray(approved))
                val frozen = jsonArrayToSet(state.optJSONArray("frozen"))
                if (frozen.remove(pkg)) {
                    state.put("frozen", setToJsonArray(frozen))
                }
                state.getJSONObject("pending").remove(pkg)
            }
        }

        fun isApprovedGuardApp(context: Context, pkg: String): Boolean {
            if (pkg.isEmpty()) return false
            return withLockedState(context, writeBack = false) { state ->
                jsonArrayToSet(state.optJSONArray("approved")).contains(pkg)
            }
        }

        fun getApprovedGuardApps(context: Context): Set<String> {
            return withLockedState(context, writeBack = false) { state ->
                jsonArrayToSet(state.optJSONArray("approved"))
            }
        }

        fun clearGuardSessionStates(context: Context) {
            withLockedState(context, writeBack = true) { state ->
                state.put("pending", JSONObject())
                state.put("frozen", JSONArray())
                state.put("approved", JSONArray())
            }
            try {
                context.getSharedPreferences("smart_install_guard_prefs", Context.MODE_PRIVATE)
                    .edit()
                    .remove("pending_packages")
                    .remove("frozen_guard_packages")
                    .remove("approved_guard_packages")
                    .apply()
            } catch (_: Exception) {}
        }
    }
}
