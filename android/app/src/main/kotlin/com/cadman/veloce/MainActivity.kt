package com.cadman.veloce

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.VpnService
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import libXray.LibXray
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.util.UUID

class MainActivity : FlutterActivity() {
    private val CONTROL_CHANNEL = "com.cadman.veloce/control"
    private val APPS_CHANNEL = "com.cadman.veloce/apps"
    private val VPN_PERMISSION_REQUEST_CODE = 24601

    private var pendingResult: MethodChannel.Result? = null
    private var pendingXrayConfigJson: String? = null
    private var pendingLocalSocksPort: Int = 10808
    private var pendingSplitEnabled: Boolean = false
    private var pendingSplitMode: String = "exclusive"
    private var pendingSelectedApps: List<String> = emptyList()
    private var pendingExcludedIps: List<String> = emptyList()
    private var pendingStartSessionId: String? = null
    private var pendingConfigId: String = ""

    private var lastRxBytes: Long = 0L
    private var lastTxBytes: Long = 0L
    private var lastSampleTime: Long = 0L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // ۱. پشتیبانی از کانال دریافت لیست برنامه‌ها
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APPS_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getInstalledApps") {
                val includeSystem = call.argument<Boolean>("includeSystem") ?: false
                Thread {
                    try {
                        val apps = getInstalledAppsList(includeSystem)
                        runOnUiThread { result.success(apps) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("ERR_APPS", e.localizedMessage, null) }
                    }
                }.start()
            } else {
                result.notImplemented()
            }
        }

        // ۲. پشتیبانی از کانال اصلی کنترل VPN
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CONTROL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledApps" -> {
                    val includeSystem = call.argument<Boolean>("includeSystem") ?: false
                    Thread {
                        try {
                            val apps = getInstalledAppsList(includeSystem)
                            runOnUiThread { result.success(apps) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERR_APPS", e.localizedMessage, null) }
                        }
                    }.start()
                }

                "start" -> {
                    val xrayConfigJson = call.argument<String>("xrayConfigJson")
                    val localSocksPort = call.argument<Int>("localSocksPort") ?: 10808
                    val splitEnabled = call.argument<Boolean>("splitEnabled") ?: false
                    val splitMode = call.argument<String>("splitMode") ?: "exclusive"
                    val selectedApps = call.argument<List<String>>("selectedApps") ?: listOf()
                    val excludedIps = call.argument<List<String>>("excludedIps") ?: listOf()
                    val sessionId = call.argument<String>("sessionId") ?: UUID.randomUUID().toString()
                    val configId = call.argument<String>("configId") ?: ""

                    if (xrayConfigJson == null) {
                        result.error("bad_args", "xrayConfigJson missing", null)
                        return@setMethodCallHandler
                    }
                    val prepareIntent = VpnService.prepare(this)
                    if (prepareIntent != null) {
                        // اگر یک درخواست قبلی هنوز معلق مانده باشد، اول آن را رد کن تا
                        // هیچ MethodChannel.Result برای همیشه بی‌پاسخ نماند.
                        pendingResult?.error(
                            "vpn_start_superseded",
                            "replaced by a newer start request",
                            null,
                        )
                        pendingResult = result
                        pendingXrayConfigJson = xrayConfigJson
                        pendingLocalSocksPort = localSocksPort
                        pendingSplitEnabled = splitEnabled
                        pendingSplitMode = splitMode
                        pendingSelectedApps = selectedApps
                        pendingExcludedIps = excludedIps
                        pendingStartSessionId = sessionId
                        pendingConfigId = configId
                        startActivityForResult(prepareIntent, VPN_PERMISSION_REQUEST_CODE)
                    } else {
                        try {
                            startVpnService(
                                xrayConfigJson,
                                localSocksPort,
                                splitEnabled,
                                splitMode,
                                selectedApps,
                                excludedIps,
                                sessionId,
                                configId,
                            )
                            awaitVpnResult(result, sessionId)
                        } catch (e: Exception) {
                            result.error(
                                "vpn_start_failed",
                                e.localizedMessage ?: e.javaClass.simpleName,
                                null,
                            )
                        }
                    }
                }

                "stop" -> {
                    lastSampleTime = 0L
                    lastRxBytes = 0L
                    lastTxBytes = 0L

                    val intent =
                        Intent(this, VeloceVpnService::class.java).apply {
                            action = VeloceVpnService.ACTION_STOP
                            putExtra(
                                VeloceVpnService.EXTRA_SESSION_ID,
                                call.argument<String>("sessionId"),
                            )
                        }
                    startService(intent)
                    result.success(null)
                }

                "state" -> {
                    result.success(VeloceVpnService.stateSnapshot())
                }

                "cancelStart" -> {
                    val sessionId = call.argument<String>("sessionId")
                    if (sessionId == null) {
                        result.error("bad_args", "sessionId missing", null)
                        return@setMethodCallHandler
                    }
                    val intent =
                        Intent(this, VeloceVpnService::class.java).apply {
                            action = VeloceVpnService.ACTION_CANCEL_START
                            putExtra(VeloceVpnService.EXTRA_SESSION_ID, sessionId)
                        }
                    startService(intent)
                    result.success(null)
                }

                "status" -> {
                    result.success(VeloceVpnService.isRunning)
                }

                "reconnecting" -> {
                    result.success(VeloceVpnService.isReconnecting)
                }

                "diagnostics" -> {
                    val snapshot = VeloceVpnService.diagnosticsSnapshot().toMutableMap()
                    snapshot["androidSdk"] = Build.VERSION.SDK_INT
                    snapshot["abi"] = Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"
                    result.success(snapshot)
                }

                "saveSplitSettings" -> {
                    val splitEnabled = call.argument<Boolean>("splitEnabled") ?: false
                    val splitMode = call.argument<String>("splitMode") ?: "exclusive"
                    val selectedApps = call.argument<List<String>>("selectedApps") ?: listOf()
                    val excludedIps = call.argument<List<String>>("excludedIps") ?: listOf()
                    getSharedPreferences("veloce_vpn_prefs", MODE_PRIVATE)
                        .edit()
                        .putBoolean("last_split_enabled", splitEnabled)
                        .putString("last_split_mode", splitMode)
                        .putStringSet("last_selected_apps", LinkedHashSet(selectedApps))
                        .putStringSet("last_excluded_ips", LinkedHashSet(excludedIps))
                        .apply()
                    result.success(null)
                }

                "testPing" -> {
                    val xrayConfigJson = call.argument<String>("xrayConfigJson")
                    if (xrayConfigJson == null) {
                        result.error("bad_args", "xrayConfigJson missing", null)
                        return@setMethodCallHandler
                    }

                    CoroutineScope(Dispatchers.IO).launch {
                        var tempFile: File? = null
                        try {
                            val configFile = File.createTempFile("ping_", ".json", noBackupFilesDir)
                            tempFile = configFile
                            configFile.writeText(xrayConfigJson)

                            val request =
                                JSONObject().apply {
                                    put("apiVersion", 1)
                                    put("method", "pingBatch")
                                    put(
                                        "payload",
                                        JSONObject().apply {
                                             put("configs", JSONArray().put(JSONObject().put("configPath", configFile.absolutePath)))
                                            // واحد timeout دست libXray است (ثانیه).
                                            put("timeout", 10)
                                            put("url", "https://www.google.com/generate_204")
                                        },
                                    )
                                }

                            val responseJson = LibXray.invoke(request.toString())
                            if (BuildConfig.DEBUG) {
                                android.util.Log.d("VelocePing", "pingBatch raw: $responseJson")
                            }
                            val response = JSONObject(responseJson)
                            var delayMs: Long = -1

                            if (response.optBoolean("success", false)) {
                                val data = response.optJSONObject("data")
                                val results = data?.optJSONArray("results")
                                if (results != null && results.length() > 0) {
                                    val item = results.getJSONObject(0)
                                    val itemSuccess = item.optBoolean("success", true)
                                    val itemError = item.optString("error", "")
                                    val rawDelay = item.opt("delay")
                                    val delay =
                                        when (rawDelay) {
                                            is Number -> rawDelay.toLong()
                                            is String -> rawDelay.toLongOrNull() ?: -1L
                                            else -> -1L
                                        }
                                    // libXray برای آیتم ناموفق success=false و delay=10000 (خطا)
                                    // یا 11000 (تایم‌اوت) برمی‌گرداند؛ این‌ها تاخیر واقعی نیستند.
                                    if (!itemSuccess || delay >= 10000L) {
                                        if (BuildConfig.DEBUG) {
                                            android.util.Log.d(
                                                "VelocePing",
                                                "ping item failed: success=$itemSuccess delay=$delay error=$itemError",
                                            )
                                        }
                                    } else {
                                        delayMs = delay
                                    }
                                }
                            } else if (BuildConfig.DEBUG) {
                                android.util.Log.d(
                                    "VelocePing",
                                    "pingBatch success=false err=${response.optString("error")}",
                                )
                            }

                            val delayInt = delayMs.takeIf { it >= 1L }?.coerceAtMost(Int.MAX_VALUE.toLong())?.toInt()
                            withContext(Dispatchers.Main) {
                                // null یعنی سرور در دسترس نیست (Dart آن را unreachable نشان می‌دهد).
                                result.success(delayInt)
                            }
                        } catch (e: Exception) {
                            // فقط نوع/پیام استثنا لاگ می‌شود؛ محتوای کانفیگ یا آدرس سرور در لاگ نمی‌رود.
                            android.util.Log.w("VelocePing", "testPing failed: ${e.javaClass.simpleName}: ${e.message}")
                            withContext(Dispatchers.Main) { result.success(null) }
                        } finally {
                            tempFile?.delete()
                        }
                    }
                }

                "loadCustomServers" -> {
                    result.success(SecureConfigStore.readCustomServers(this))
                }

                "saveCustomServers" -> {
                    val payload = call.argument<String>("json")
                    if (payload == null) {
                        result.error("bad_args", "json missing", null)
                    } else if (SecureConfigStore.saveCustomServers(this, payload)) {
                        result.success(null)
                    } else {
                        result.error("storage_failed", "keystore write failed", null)
                    }
                }

                "clearStoredConfig" -> {
                    SecureConfigStore.clearLastConfig(this)
                    result.success(null)
                }

                "clearCustomServers" -> {
                    SecureConfigStore.clearCustomServers(this)
                    result.success(null)
                }

                "setAutoConnectOnBoot" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    getSharedPreferences(VpnStarter.PREFS, MODE_PRIVATE)
                        .edit()
                        .putBoolean(VpnStarter.KEY_AUTO_CONNECT_ON_BOOT, enabled)
                        .apply()
                    result.success(null)
                }

                "speed" -> {
                    result.success(getDeviceSpeed())
                }

                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted =
                checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            if (!granted) {
                val prefs = getSharedPreferences("veloce_vpn_prefs", MODE_PRIVATE)
                if (!prefs.getBoolean("notification_permission_asked", false)) {
                    prefs.edit().putBoolean("notification_permission_asked", true).apply()
                    requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 101)
                }
            }
        }
    }

    private fun awaitVpnResult(
        result: MethodChannel.Result,
        sessionId: String,
    ) {
        CoroutineScope(Dispatchers.IO).launch {
            var waited = 0L
            var success = false
            var failureCode = "vpn_start_timeout"
            var failureMessage = "timed out waiting for this session"

            // startService() is asynchronous. A result is only successful when
            // the native state belongs to this exact session; a previous
            // tunnel's isRunning flag must never leak into a new request.
            while (waited < 30000L) {
                val state = VeloceVpnService.stateSnapshot()
                val stateSession = state["sessionId"] as? String ?: ""
                val running = state["running"] as? Boolean ?: false
                val starting = state["starting"] as? Boolean ?: false
                val reconnecting = state["reconnecting"] as? Boolean ?: false
                val stopping = state["stopping"] as? Boolean ?: false
                val lastError = state["lastError"] as? String ?: ""
                val rejectedSession = state["lastRejectedSessionId"] as? String ?: ""
                val rejectedReason = state["lastRejectedReason"] as? String ?: ""

                if (stateSession == sessionId && running) {
                    success = true
                    break
                }

                if (rejectedSession == sessionId) {
                    failureCode = "vpn_start_superseded"
                    failureMessage = rejectedReason.ifEmpty { "start_rejected" }
                    break
                }

                if (stateSession == sessionId) {
                    if (!starting && !reconnecting && !stopping) {
                        failureCode = "vpn_start_failed"
                        failureMessage = lastError.ifEmpty { "stopped" }
                        break
                    }
                } else if (stateSession.isNotEmpty() &&
                    (running || starting || reconnecting || stopping)
                ) {
                    // Another session owns the service now; this request lost.
                    failureCode = "vpn_start_superseded"
                    failureMessage = "superseded_by_$stateSession"
                    break
                }

                delay(150)
                waited += 150
            }

            withContext(Dispatchers.Main) {
                if (success) {
                    result.success(true)
                } else {
                    result.error(failureCode, failureMessage, null)
                }
            }
        }
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_PERMISSION_REQUEST_CODE) {
            val result = pendingResult
            val json = pendingXrayConfigJson
            val port = pendingLocalSocksPort
            val splitEnabled = pendingSplitEnabled
            val splitMode = pendingSplitMode
            val selectedApps = pendingSelectedApps
            val excludedIps = pendingExcludedIps
            val sessionId = pendingStartSessionId ?: UUID.randomUUID().toString()
            val configId = pendingConfigId

            pendingResult = null
            pendingXrayConfigJson = null
            pendingStartSessionId = null
            pendingConfigId = ""

            if (resultCode == RESULT_OK && json != null) {
                try {
                    startVpnService(
                        json,
                        port,
                        splitEnabled,
                        splitMode,
                        selectedApps,
                        excludedIps,
                        sessionId,
                        configId,
                    )
                    // pendingResult بالا null شد؛ باید از متغیر محلی استفاده شود، وگرنه
                    // نتیجه‌ی MethodChannel هرگز کامل نمی‌شود (اولین اتصال بی‌پاسخ می‌ماند).
                    result?.let { awaitVpnResult(it, sessionId) }
                } catch (e: Exception) {
                    result?.error(
                        "vpn_start_failed",
                        e.localizedMessage ?: e.javaClass.simpleName,
                        null,
                    )
                }
            } else {
                result?.success(false)
            }
        }
    }

    override fun onDestroy() {
        // اگر اکتویتی پیش از بازگشت نتیجه‌ی مجوز VPN نابود شود، فراخوانی Dart نباید معلق بماند.
        pendingResult?.success(false)
        pendingResult = null
        pendingXrayConfigJson = null
        pendingStartSessionId = null
        pendingConfigId = ""
        super.onDestroy()
    }

    private fun getInstalledAppsList(includeSystem: Boolean): List<Map<String, Any>> {
        val pm = packageManager
        val packages = pm.getInstalledApplications(PackageManager.GET_META_DATA)
        val appList = mutableListOf<Map<String, Any>>()

        for (appInfo in packages) {
            val isSystemApp = (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            if (!includeSystem && isSystemApp) continue

            val appName = pm.getApplicationLabel(appInfo).toString()
            val packageName = appInfo.packageName
            val iconBytes = getAppIconBytes(pm.getApplicationIcon(appInfo))

            val map = HashMap<String, Any>()
            map["name"] = appName
            map["package"] = packageName
            map["isSystem"] = isSystemApp
            if (iconBytes != null) map["icon"] = iconBytes

            appList.add(map)
        }
        return appList.sortedBy { (it["name"] as String).lowercase() }
    }

    private fun getAppIconBytes(drawable: Drawable): ByteArray? =
        try {
            val bitmap =
                if (drawable is BitmapDrawable) {
                    drawable.bitmap
                } else {
                    val bmp =
                        Bitmap.createBitmap(
                            drawable.intrinsicWidth.coerceAtLeast(1),
                            drawable.intrinsicHeight.coerceAtLeast(1),
                            Bitmap.Config.ARGB_8888,
                        )
                    val canvas = Canvas(bmp)
                    drawable.setBounds(0, 0, canvas.width, canvas.height)
                    drawable.draw(canvas)
                    bmp
                }
            val scaledBitmap = Bitmap.createScaledBitmap(bitmap, 48, 48, true)
            val stream = ByteArrayOutputStream()
            scaledBitmap.compress(Bitmap.CompressFormat.PNG, 70, stream)
            stream.toByteArray()
        } catch (e: Exception) {
            null
        }

    private fun startVpnService(
        xrayConfigJson: String,
        localSocksPort: Int,
        splitEnabled: Boolean,
        splitMode: String,
        selectedApps: List<String>,
        excludedIps: List<String>,
        sessionId: String,
        configId: String,
    ) {
        val actualSocksPort = chooseLocalSocksPort(localSocksPort)
        lastSampleTime = 0L
        lastRxBytes = 0L
        lastTxBytes = 0L

        val intent =
            Intent(this, VeloceVpnService::class.java).apply {
                action = VeloceVpnService.ACTION_START
                putExtra(VeloceVpnService.EXTRA_XRAY_CONFIG_JSON, xrayConfigJson)
                putExtra(VeloceVpnService.EXTRA_LOCAL_SOCKS_PORT, actualSocksPort)
                putExtra(VeloceVpnService.EXTRA_SESSION_ID, sessionId)
                putExtra(VeloceVpnService.EXTRA_CONFIG_ID, configId)
                putExtra("split_enabled", splitEnabled)
                putExtra("split_mode", splitMode)
                putStringArrayListExtra("selected_apps", ArrayList(selectedApps))
                putStringArrayListExtra("excluded_ips", ArrayList(excludedIps))
            }
        val prefs = getSharedPreferences("veloce_vpn_prefs", MODE_PRIVATE)
        prefs.edit().apply {
            putInt("last_socks_port", actualSocksPort)
            putBoolean("last_split_enabled", splitEnabled)
            putString("last_split_mode", splitMode)
            // کاشی Quick Settings از همین مقادیر برای اتصال استفاده می‌کند؛ بدون
            // این دو، تونل با split tunneling فعال ولی لیست خالی بالا می‌آمد.
            putStringSet("last_selected_apps", LinkedHashSet(selectedApps))
            putStringSet("last_excluded_ips", LinkedHashSet(excludedIps))
            putString("last_config_id", configId)
            apply()
        }
        SecureConfigStore.save(this, xrayConfigJson)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun chooseLocalSocksPort(preferred: Int): Int {
        if (preferred in 1024..65535 && isPortFree(preferred)) return preferred
        return try {
            ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { it.localPort }
        } catch (_: Exception) {
            10808
        }
    }

    private fun isPortFree(port: Int): Boolean =
        try {
            ServerSocket(port, 1, InetAddress.getByName("127.0.0.1")).use { true }
        } catch (_: Exception) {
            false
        }

    private fun getDeviceSpeed(): Map<String, Long> {
        // Prefer Xray's loopback metrics: these counters describe only the
        // tunnel, not every app on the device. Device totals are only used
        // before Xray exposes a counter, and are never mixed into a running
        // tunnel series (different units would look like a real transfer).
        if (!VeloceVpnService.statsAvailable) {
            return mapOf(
                "downBps" to 0L,
                "upBps" to 0L,
                "source" to SOURCE_NONE.toLong(),
            )
        }
        val currentRx = VeloceVpnService.totalDownBytes
        val currentTx = VeloceVpnService.totalUpBytes
        val now = System.currentTimeMillis()

        // Counters restart from zero on reconnect/xray restart.
        if (currentRx < lastRxBytes || currentTx < lastTxBytes) {
            lastSampleTime = 0L
            lastRxBytes = 0L
            lastTxBytes = 0L
        }

        // A zero counter is a valid sample; only an unsampled baseline is not.
        if (lastSampleTime == 0L) {
            lastRxBytes = currentRx
            lastTxBytes = currentTx
            lastSampleTime = now
            return mapOf(
                "downBps" to 0L,
                "upBps" to 0L,
                "source" to SOURCE_TUNNEL.toLong(),
            )
        }

        val elapsedSec = (now - lastSampleTime) / 1000.0
        if (elapsedSec <= 0) {
            return mapOf(
                "downBps" to 0L,
                "upBps" to 0L,
                "source" to SOURCE_TUNNEL.toLong(),
            )
        }

        val rxDelta = currentRx - lastRxBytes
        val txDelta = currentTx - lastTxBytes

        lastRxBytes = currentRx
        lastTxBytes = currentTx
        lastSampleTime = now

        return mapOf(
            "downBps" to if (rxDelta > 0) (rxDelta / elapsedSec).toLong() else 0L,
            "upBps" to if (txDelta > 0) (txDelta / elapsedSec).toLong() else 0L,
            "source" to SOURCE_TUNNEL.toLong(),
        )
    }

    companion object {
        /** No tunnel counter is available; the UI must not show a speed. */
        private const val SOURCE_NONE = 0L

        /** Counters come from Xray's own tunnel statistics. */
        private const val SOURCE_TUNNEL = 1L
    }
}
