package com.cadman.veloce

import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import java.util.UUID

/**
 * Starts the tunnel from the last encrypted config. Used by the Quick
 * Settings tile and the boot receiver so both paths behave identically.
 */
object VpnStarter {
    const val PREFS = "veloce_vpn_prefs"
    const val KEY_AUTO_CONNECT_ON_BOOT = "auto_connect_on_boot"

    fun startFromStoredConfig(context: Context): Boolean {
        val lastConfig = SecureConfigStore.read(context) ?: return false
        // VpnService.prepare() returns non-null when the user has not granted
        // (or has revoked) the VPN consent; starting would fail silently.
        if (VpnService.prepare(context) != null) return false

        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val startIntent =
            Intent(context, VeloceVpnService::class.java).apply {
                action = VeloceVpnService.ACTION_START
                putExtra(VeloceVpnService.EXTRA_XRAY_CONFIG_JSON, lastConfig)
                putExtra(
                    VeloceVpnService.EXTRA_LOCAL_SOCKS_PORT,
                    prefs.getInt("last_socks_port", 10808),
                )
                putExtra(VeloceVpnService.EXTRA_SESSION_ID, UUID.randomUUID().toString())
                putExtra(
                    VeloceVpnService.EXTRA_CONFIG_ID,
                    prefs.getString("last_config_id", "") ?: "",
                )
                putExtra("split_enabled", prefs.getBoolean("last_split_enabled", false))
                putExtra("split_mode", prefs.getString("last_split_mode", "exclusive"))
                putStringArrayListExtra(
                    "selected_apps",
                    ArrayList(prefs.getStringSet("last_selected_apps", emptySet()) ?: emptySet()),
                )
                putStringArrayListExtra(
                    "excluded_ips",
                    ArrayList(prefs.getStringSet("last_excluded_ips", emptySet()) ?: emptySet()),
                )
            }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(startIntent)
        } else {
            context.startService(startIntent)
        }
        return true
    }
}