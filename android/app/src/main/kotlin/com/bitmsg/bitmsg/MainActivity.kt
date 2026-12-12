package com.bitmsg.bitmsg

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bleHandler: BleMethodChannelHandler? = null
    private var gpsHandler: OfflineGpsHandler? = null
    private var qrHandler: QrPackageChannelHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        bleHandler = BleMethodChannelHandler(
            context = applicationContext,
            messenger = messenger
        )
        gpsHandler = OfflineGpsHandler(
            context = applicationContext,
            messenger = messenger
        )
        qrHandler = QrPackageChannelHandler(
            activity = this,
            messenger = messenger
        )
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (qrHandler?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bleHandler?.dispose()
        bleHandler = null
        gpsHandler?.dispose()
        gpsHandler = null
        qrHandler?.dispose()
        qrHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
