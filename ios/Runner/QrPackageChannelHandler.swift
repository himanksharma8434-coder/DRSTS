import AVFoundation
import CoreImage
import Flutter
import UIKit

/// Native iOS QR handler for `com.bitmsg/package_qr`:
///   - `scanQrWithCamera` -> AVCaptureSession live QR viewfinder
///   - `scanQrFromGallery` -> UIImagePickerController + CIDetector(CIDetectorTypeQRCode)
///   - `saveQrImageToGallery` -> saves generated PNG into Photos library
class QrPackageChannelHandler: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
    static let channelName = "com.bitmsg/package_qr"

    private let channel: FlutterMethodChannel
    private weak var hostController: UIViewController?
    private var pendingResult: FlutterResult?

    init(controller: UIViewController, messenger: FlutterBinaryMessenger) {
        self.hostController = controller
        self.channel = FlutterMethodChannel(name: QrPackageChannelHandler.channelName, binaryMessenger: messenger)
        super.init()
        self.channel.setMethodCallHandler(handle)
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "scanQrWithCamera":
            launchCameraScanner(result: result)
        case "scanQrFromGallery":
            launchGalleryPicker(result: result)
        case "saveQrImageToGallery":
            handleSaveQrImage(call, result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func launchCameraScanner(result: @escaping FlutterResult) {
        guard pendingResult == nil, let host = hostController else {
            result(FlutterError(code: "BUSY", message: "Scanner unavailable.", details: nil))
            return
        }
        pendingResult = result
        let scannerVC = IosQrScannerViewController { [weak self] code in
            self?.pendingResult?(code)
            self?.pendingResult = nil
        }
        scannerVC.modalPresentationStyle = .fullScreen
        host.present(scannerVC, animated: true)
    }

    private func launchGalleryPicker(result: @escaping FlutterResult) {
        guard pendingResult == nil, let host = hostController else {
            result(FlutterError(code: "BUSY", message: "Picker unavailable.", details: nil))
            return
        }
        pendingResult = result
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = self
        host.present(picker, animated: true)
    }

    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true)
        guard let result = pendingResult else { return }
        pendingResult = nil

        guard let image = info[.originalImage] as? UIImage,
              let ciImage = CIImage(image: image),
              let detector = CIDetector(
                  ofType: CIDetectorTypeQRCode,
                  context: nil,
                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
              ) else {
            result(FlutterError(code: "DECODE_ERROR", message: "Could not read selected image.", details: nil))
            return
        }

        let features = detector.features(in: ciImage).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        if let first = features.first {
            result(first)
        } else {
            result(FlutterError(code: "NO_QR_FOUND", message: "No QR code detected in this image.", details: nil))
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        pendingResult?(nil)
        pendingResult = nil
    }

    private func handleSaveQrImage(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let typedData = args["pngBytes"] as? FlutterStandardTypedData,
              let image = UIImage(data: typedData.data) else {
            result(FlutterError(code: "INVALID_ARGS", message: "pngBytes is required.", details: nil))
            return
        }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        result("Photos/BitmsgQR")
    }

    func dispose() {
        pendingResult?(nil)
        pendingResult = nil
        channel.setMethodCallHandler(nil)
    }
}

private class IosQrScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let onComplete: (String?) -> Void
    private var captureSession: AVCaptureSession?
    private var finished = false

    init(onComplete: @escaping (String?) -> Void) {
        self.onComplete = onComplete
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let session = AVCaptureSession()
        captureSession = session

        guard let videoDevice = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: videoDevice),
              session.canAddInput(input) else {
            finish(with: nil)
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            finish(with: nil)
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
        output.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.layer.bounds
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)

        let closeBtn = UIButton(type: .system)
        closeBtn.setTitle("Close", for: .normal)
        closeBtn.tintColor = .white
        closeBtn.backgroundColor = UIColor(white: 0.1, alpha: 0.8)
        closeBtn.layer.cornerRadius = 18
        closeBtn.frame = CGRect(x: 20, y: 54, width: 84, height: 36)
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        view.addSubview(closeBtn)

        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }

    @objc private func closeTapped() {
        finish(with: nil)
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        if let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
           let val = obj.stringValue {
            finish(with: val)
        }
    }

    private func finish(with value: String?) {
        guard !finished else { return }
        finished = true
        captureSession?.stopRunning()
        dismiss(animated: true) {
            self.onComplete(value)
        }
    }
}
