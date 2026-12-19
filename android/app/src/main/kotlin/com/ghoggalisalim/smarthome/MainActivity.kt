package com.ghoggalisalim.smarthome

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var boardBle: BoardBle? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ble = BoardBle(this)
        boardBle = ble
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BoardBle.CHANNEL)
            .setMethodCallHandler(ble)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        if (boardBle?.onPermissionResult(requestCode) != true) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun onDestroy() {
        boardBle?.disconnect()
        super.onDestroy()
    }
}
