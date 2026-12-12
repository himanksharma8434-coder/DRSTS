import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
    private var bleChannelHandler: BleChannelHandler?
    private var gpsChannelHandler: OfflineGpsHandler?
    private var qrChannelHandler: QrPackageChannelHandler?

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GeneratedPluginRegistrant.register(with: self)

        // Register native BLE, offline GPS & package QR platform channel handlers
        if let controller = window?.rootViewController as? FlutterViewController {
            bleChannelHandler = BleChannelHandler(messenger: controller.binaryMessenger)
            gpsChannelHandler = OfflineGpsHandler(messenger: controller.binaryMessenger)
            qrChannelHandler = QrPackageChannelHandler(
                controller: controller,
                messenger: controller.binaryMessenger
            )
        }

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    override func applicationWillTerminate(_ application: UIApplication) {
        bleChannelHandler?.dispose()
        gpsChannelHandler?.dispose()
        qrChannelHandler?.dispose()
    }
}
