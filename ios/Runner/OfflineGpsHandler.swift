import CoreLocation
import Flutter
import Foundation

class OfflineGpsHandler: NSObject, CLLocationManagerDelegate {
    static let channelName = "com.bitmsg/offline_gps"

    private let channel: FlutterMethodChannel
    private let manager = CLLocationManager()
    private var pendingResult: FlutterResult?
    private var timeoutTimer: Timer?

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        channel.setMethodCallHandler(handle)
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "getCurrentLocation" else {
            result(FlutterMethodNotImplemented)
            return
        }

        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            result(FlutterError(
                code: "PERMISSION_DENIED",
                message: "Location permission is required for satellite GPS.",
                details: nil
            ))
            return
        }
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }

        pendingResult = result
        timeoutTimer?.invalidate()
        timeoutTimer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: false) { [weak self] _ in
            self?.finishWithTimeout()
        }
        manager.requestLocation()
    }

    private func finishWithTimeout() {
        guard let result = pendingResult else { return }
        pendingResult = nil
        if let loc = manager.location {
            result([
                "latitude": loc.coordinate.latitude,
                "longitude": loc.coordinate.longitude,
                "accuracy": max(0.0, loc.horizontalAccuracy),
                "provider": "last_known_gps",
                "timestamp": Int(loc.timestamp.timeIntervalSince1970 * 1000),
                "isFresh": false,
            ])
        } else {
            result(FlutterError(
                code: "GPS_TIMEOUT",
                message: "Timed out waiting for GPS fix.",
                details: nil
            ))
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let result = pendingResult, let loc = locations.last else { return }
        pendingResult = nil
        timeoutTimer?.invalidate()
        result([
            "latitude": loc.coordinate.latitude,
            "longitude": loc.coordinate.longitude,
            "accuracy": max(0.0, loc.horizontalAccuracy),
            "provider": "satellite_gps",
            "timestamp": Int(loc.timestamp.timeIntervalSince1970 * 1000),
            "isFresh": true,
        ])
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let result = pendingResult else { return }
        pendingResult = nil
        timeoutTimer?.invalidate()
        result(FlutterError(code: "GPS_ERROR", message: error.localizedDescription, details: nil))
    }

    func dispose() {
        timeoutTimer?.invalidate()
        channel.setMethodCallHandler(nil)
    }
}
