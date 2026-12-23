package com.ghoggalisalim.smarthome

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.espressif.provisioning.DeviceConnectionEvent
import com.espressif.provisioning.ESPConstants
import com.espressif.provisioning.ESPDevice
import com.espressif.provisioning.WiFiAccessPoint
import com.espressif.provisioning.listeners.ResponseListener
import com.espressif.provisioning.listeners.WiFiScanListener
import com.espressif.provisioning.utils.MessengeHelper
import espressif.Constants
import espressif.NetworkConfig
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.greenrobot.eventbus.EventBus
import org.greenrobot.eventbus.Subscribe
import org.greenrobot.eventbus.ThreadMode
import java.util.Locale

/**
 * Bluetooth setup of the home's master boards (APP_SPEC v1.1, section 3) and
 * their console (APP_SPEC v1.5, section 8).
 *
 * Channel "myhome/board_ble":
 *   permissions()                 -> "granted" | "denied" | "bluetooth_off" | "no_ble"
 *   scan({prefix, millis})        -> [{name, address, rssi}]
 *   connect({address, pop, user}) -> null; opens the Security 2 session
 *   send({path, data})            -> String (custom endpoint, UTF-8 JSON)
 *   wifiScan()                    -> [{ssid, rssi, auth}]
 *   wifiConfig({ssid, password})  -> null; sends and applies prov-config
 *   disconnect()                  -> null
 * Errors use the codes: permission, bluetooth_off, not_found, connect_failed,
 * session_failed, send_failed, no_endpoint, disconnected, wifi_failed, busy,
 * timeout.
 */
class BoardBle(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "myhome/board_ble"
        const val SERVICE_UUID = "4d415354-4552-534d-4152-54484f4d4521"
        private const val PERMISSION_REQUEST = 4711
        private const val CONNECT_TIMEOUT_MS = 25000L
        private const val SEND_TIMEOUT_MS = 20000L
    }

    private val main = Handler(Looper.getMainLooper())
    private val found = HashMap<String, BluetoothDevice>()
    private var device: ESPDevice? = null
    private var pendingConnect: MethodChannel.Result? = null
    private var pendingPermission: MethodChannel.Result? = null
    private var connectTimeout: Runnable? = null
    private var pendingSend: MethodChannel.Result? = null
    private var sendTimeout: Runnable? = null

    private val adapter
        get() = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "permissions" -> permissions(result)
                "scan" -> scan(call.argument<String>("prefix") ?: "SHM-",
                    (call.argument<Int>("millis") ?: 6000).toLong(), result)
                "connect" -> connect(call.argument<String>("address")!!,
                    call.argument<String>("pop") ?: "",
                    call.argument<String>("user") ?: "wifiprov", result)
                "send" -> send(call.argument<String>("path")!!,
                    call.argument<String>("data") ?: "", result)
                "wifiScan" -> wifiScan(result)
                "wifiConfig" -> wifiConfig(call.argument<String>("ssid")!!,
                    call.argument<String>("password") ?: "", result)
                "disconnect" -> { disconnect(); result.success(null) }
                else -> result.notImplemented()
            }
        } catch (e: SecurityException) {
            result.error("permission", e.message, null)
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }

    // ----- Permissions -----

    private fun needed(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun hasAll() = needed().all {
        ContextCompat.checkSelfPermission(activity, it) == PackageManager.PERMISSION_GRANTED
    }

    private fun permissions(result: MethodChannel.Result) {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)) {
            result.success("no_ble"); return
        }
        if (hasAll()) { result.success(stateAfterGrant()); return }
        if (pendingPermission != null) { result.error("busy", null, null); return }
        pendingPermission = result
        ActivityCompat.requestPermissions(activity, needed(), PERMISSION_REQUEST)
    }

    private fun stateAfterGrant(): String =
        if (adapter?.isEnabled == true) "granted" else "bluetooth_off"

    /** Called by MainActivity. Returns true when the request was ours. */
    fun onPermissionResult(requestCode: Int): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val r = pendingPermission ?: return true
        pendingPermission = null
        r.success(if (hasAll()) stateAfterGrant() else "denied")
        return true
    }

    // ----- Scan for boards -----

    @SuppressLint("MissingPermission")
    private fun scan(prefix: String, millis: Long, result: MethodChannel.Result) {
        val a = adapter
        if (a == null || !a.isEnabled) { result.error("bluetooth_off", null, null); return }
        val scanner = a.bluetoothLeScanner
        if (scanner == null) { result.error("bluetooth_off", null, null); return }
        val seen = LinkedHashMap<String, Map<String, Any>>()
        val upper = prefix.uppercase(Locale.ROOT)
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, r: ScanResult) {
                val name = r.scanRecord?.deviceName ?: r.device.name ?: return
                if (!name.uppercase(Locale.ROOT).startsWith(upper)) return
                found[r.device.address] = r.device
                seen[r.device.address] = mapOf(
                    "name" to name, "address" to r.device.address, "rssi" to r.rssi)
            }
            override fun onBatchScanResults(results: MutableList<ScanResult>) {
                results.forEach { onScanResult(0, it) }
            }
        }
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        scanner.startScan(null, settings, callback)
        main.postDelayed({
            try { scanner.stopScan(callback) } catch (_: Exception) {}
            result.success(seen.values.sortedByDescending { it["rssi"] as Int })
        }, millis)
    }

    // ----- Connect and open the Security 2 session -----

    @SuppressLint("MissingPermission")
    private fun connect(address: String, pop: String, user: String, result: MethodChannel.Result) {
        if (pendingConnect != null) { result.error("busy", null, null); return }
        val bt = found[address]
        if (bt == null) { result.error("not_found", null, null); return }
        disconnect()
        val d = ESPDevice(activity.applicationContext, ESPConstants.TransportType.TRANSPORT_BLE,
            ESPConstants.SecurityType.SECURITY_2)
        d.setUserName(user)
        d.setProofOfPossession(pop)
        device = d
        pendingConnect = result
        if (!EventBus.getDefault().isRegistered(this)) EventBus.getDefault().register(this)
        val timeout = Runnable { finishConnect("timeout") }
        connectTimeout = timeout
        main.postDelayed(timeout, CONNECT_TIMEOUT_MS)
        d.connectBLEDevice(bt, SERVICE_UUID)
    }

    @Subscribe(threadMode = ThreadMode.MAIN)
    fun onConnectionEvent(event: DeviceConnectionEvent) {
        when (event.eventType) {
            ESPConstants.EVENT_DEVICE_CONNECTED -> {
                val d = device ?: return
                if (pendingConnect == null) return
                d.initSession(object : ResponseListener {
                    override fun onSuccess(returnData: ByteArray?) {
                        main.post { finishConnect(null) }
                    }
                    override fun onFailure(e: Exception?) {
                        main.post { finishConnect("session_failed") }
                    }
                })
            }
            ESPConstants.EVENT_DEVICE_CONNECTION_FAILED -> finishConnect("connect_failed")
            ESPConstants.EVENT_DEVICE_DISCONNECTED -> {
                finishConnect("connect_failed")
                // The link dropped after the session was open: forget the
                // device. A write on a dead link gets no callback, and the
                // library would then block the next one on the main thread.
                if (device != null) disconnect()
            }
        }
    }

    private fun finishConnect(error: String?) {
        connectTimeout?.let { main.removeCallbacks(it) }
        connectTimeout = null
        val r = pendingConnect ?: return
        pendingConnect = null
        if (error == null) {
            r.success(null)
        } else {
            disconnect()
            r.error(error, null, null)
        }
    }

    // ----- Custom endpoints -----

    /** One request at a time: the library cannot run two together. */
    private fun send(path: String, data: String, result: MethodChannel.Result) {
        val d = device ?: run { result.error("disconnected", null, null); return }
        if (pendingSend != null) { result.error("busy", null, null); return }
        pendingSend = result
        val timeout = Runnable {
            if (pendingSend === result) {
                finishSend(result) { it.error("timeout", null, null) }
                disconnect()
            }
        }
        sendTimeout = timeout
        main.postDelayed(timeout, SEND_TIMEOUT_MS)
        d.sendDataToCustomEndPoint(path, data.toByteArray(Charsets.UTF_8), object : ResponseListener {
            override fun onSuccess(returnData: ByteArray?) {
                main.post {
                    finishSend(result) {
                        it.success(String(returnData ?: ByteArray(0), Charsets.UTF_8))
                    }
                }
            }
            override fun onFailure(e: Exception?) {
                // The library's text when the board has no such endpoint.
                val missing = e?.message?.startsWith("Characteristic is not available") == true
                main.post {
                    finishSend(result) {
                        it.error(if (missing) "no_endpoint" else "send_failed", e?.message, null)
                    }
                }
            }
        })
    }

    /** Answers [r] once, if it is still the request in progress. */
    private fun finishSend(r: MethodChannel.Result, answer: (MethodChannel.Result) -> Unit) {
        if (pendingSend !== r) return
        sendTimeout?.let { main.removeCallbacks(it) }
        sendTimeout = null
        pendingSend = null
        answer(r)
    }

    // ----- Wi-Fi (standard prov-scan / prov-config) -----

    private fun wifiScan(result: MethodChannel.Result) {
        val d = device ?: run { result.error("connect_failed", null, null); return }
        d.scanNetworks(object : WiFiScanListener {
            override fun onWifiListReceived(list: ArrayList<WiFiAccessPoint>?) {
                val out = (list ?: arrayListOf())
                    .filter { !it.wifiName.isNullOrEmpty() }
                    .groupBy { it.wifiName }
                    .map { (_, same) -> same.maxBy { it.rssi } }
                    .sortedByDescending { it.rssi }
                    .map { mapOf("ssid" to it.wifiName, "rssi" to it.rssi, "auth" to it.security) }
                main.post { result.success(out) }
            }
            override fun onWiFiScanFailed(e: Exception?) {
                main.post { result.error("wifi_failed", e?.message, null) }
            }
        })
    }

    private fun wifiConfig(ssid: String, password: String, result: MethodChannel.Result) {
        val d = device ?: run { result.error("connect_failed", null, null); return }
        val config = MessengeHelper.prepareWiFiConfigMsg(ssid, password)
        d.sendDataToCustomEndPoint(ESPConstants.HANDLER_PROV_CONFIG, config, object : ResponseListener {
            override fun onSuccess(returnData: ByteArray?) {
                val ok = try {
                    NetworkConfig.NetworkConfigPayload.parseFrom(returnData)
                        .respSetWifiConfig.status == Constants.Status.Success
                } catch (_: Exception) { false }
                if (!ok) { main.post { result.error("wifi_failed", "set_config", null) }; return }
                d.sendDataToCustomEndPoint(ESPConstants.HANDLER_PROV_CONFIG,
                    MessengeHelper.prepareApplyWiFiConfigMsg(), object : ResponseListener {
                        override fun onSuccess(applyData: ByteArray?) {
                            val applied = try {
                                NetworkConfig.NetworkConfigPayload.parseFrom(applyData)
                                    .respApplyWifiConfig.status == Constants.Status.Success
                            } catch (_: Exception) { false }
                            main.post {
                                if (applied) result.success(null)
                                else result.error("wifi_failed", "apply_config", null)
                            }
                        }
                        override fun onFailure(e: Exception?) {
                            main.post { result.error("wifi_failed", e?.message, null) }
                        }
                    })
            }
            override fun onFailure(e: Exception?) {
                main.post { result.error("wifi_failed", e?.message, null) }
            }
        })
    }

    // ----- Disconnect -----

    fun disconnect() {
        try { device?.disconnectDevice() } catch (_: Exception) {}
        device = null
        pendingSend?.let { r -> finishSend(r) { it.error("disconnected", null, null) } }
        if (EventBus.getDefault().isRegistered(this)) EventBus.getDefault().unregister(this)
    }
}
