package com.cadman.veloce

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/** Restores the VPN after a reboot when the user opted in. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val prefs = context.getSharedPreferences(VpnStarter.PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(VpnStarter.KEY_AUTO_CONNECT_ON_BOOT, false)) return
        try {
            VpnStarter.startFromStoredConfig(context)
        } catch (e: Exception) {
            Log.w("VeloceBoot", "auto-connect failed: ${e.javaClass.simpleName}")
        }
    }
}