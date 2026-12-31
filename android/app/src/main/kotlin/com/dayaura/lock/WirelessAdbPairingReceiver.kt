package com.dayaura.lock

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.RemoteInput

/**
 * Receives the 6-digit Wireless Debugging pairing code directly from the
 * top notification's inline RemoteInput box without leaving Developer Options.
 */
class WirelessAdbPairingReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != LocalWirelessAdbHelper.ACTION_PAIR_FROM_NOTIFICATION) return
        val results = RemoteInput.getResultsFromIntent(intent) ?: return
        val rawCode = results.getCharSequence(LocalWirelessAdbHelper.KEY_PAIRING_CODE)?.toString() ?: return

        val pendingResult = goAsync()
        Thread {
            try {
                LocalWirelessAdbHelper.handleInlineNotificationPairing(
                    context.applicationContext,
                    rawCode
                )
            } finally {
                pendingResult.finish()
            }
        }.start()
    }
}
