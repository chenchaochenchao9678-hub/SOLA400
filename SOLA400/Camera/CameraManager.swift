import Foundation
import Combine
import AVFoundation
import CoreLocation
import CoreImage
import UIKit

enum FlashSetting: String, CaseIterable {
    case off, on, auto

    var label: String {
        switch self {
        case .off:  return "闪光灯关"
        case .on:   return "闪光灯开"
        case .auto: return "闪光灯自动"
        }
    }

    var bannerText: String? {
        switch self {
        case .off:  return nil
        case .on:   return "闪光灯已开"
        case .auto: return "自动闪光灯"
        }
    }

    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off:  return .off
        case .on:   return .on
        case .auto: return .auto
        }
    }

    func next() -> FlashSetting {
        switch self {
        case .off:  return .on
        case .on:   return .auto
        case .auto: return .off
        }
    }
}

struct CapturedShot {
    let originalCGImage: CGImage
    let rawData: Data
    let isRAW: Bool
    let focalLengthMM: Int
    let location: CLLocation?
}

final class CameraManager: NSObject, ObservableObject {
    @Published var isAuthorized = false
    @Published var isFrontCamera = false
    @Published var selectedFocalMM: Int = 26
    @Published var availableFocalsMM: [Int] = [13, 26, 35, 52]
    @Published var flashSetting: FlashSetting = .off
    @Published var isAutoWhiteBalance: Bool = true
    @Published var preferProRAW: Bool = true
    @Published var proRAWSupported: Bool = false
    @Published var isHighRes48MP: Bool = false
    @Published var locationEnabled: Bool = false
    @Published var isCapturing: Bool = false
    @Published var lensSummary: String = "主摄 · 26 mm"

    var onLiveFrame: ((CVPixelBuffer, Bool) -> Void)?
    var onPhotoCaptured: ((CapturedShot) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.sola400.camera.session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "com.sola400.camera.video", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var currentDevice: AVCaptureDevice?
    private var baseMainZoomFactor: CGFloat = 1.0

    private let locationManager = CLLocationManager()
    private var latestLocation: CLLocation?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func checkPermissionsAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async { self.isAuthorized = true }
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { self.isAuthorized = granted }
                if granted { self.configureAndStart() }
            }
        default:
            DispatchQueue.main.async { self.isAuthorized = false }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func toggleLocation() {
        locationEnabled.toggle()
        if locationEnabled {
            locationManager.requestWhenInUseAuthorization()
            locationManager.startUpdatingLocation()
        } else {
            locationManager.stopUpdatingLocation()
        }
    }

    func toggleWhiteBalance() {
        isAutoWhiteBalance.toggle()
        sessionQueue.async {
            guard let dev = self.currentDevice else { return }
            do {
                try dev.lockForConfiguration()
                if self.isAutoWhiteBalance, dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    dev.whiteBalanceMode = .continuousAutoWhiteBalance
                } else if dev.isWhiteBalanceModeSupported(.locked) {
                    dev.whiteBalanceMode = .locked
                }
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    func toggleCamera() {
        let nextFront = !isFrontCamera
        DispatchQueue.main.async {
            self.isFrontCamera = nextFront
            self.updateLensSummary()
        }
        sessionQueue.async {
            self.reconfigureInput(front: nextFront)
        }
    }

    func selectFocalLength(_ mm: Int) {
        DispatchQueue.main.async {
            self.selectedFocalMM = mm
            self.updateLensSummary()
        }
        sessionQueue.async {
            guard !self.isFrontCamera, let dev = self.currentDevice else { return }
            // Map focal length relative to 26mm main lens (or 13mm ultra-wide at 0.5x)
            let ratio = CGFloat(mm) / 26.0
            let targetZoom = max(dev.minAvailableVideoZoomFactor, min(dev.maxAvailableVideoZoomFactor, self.baseMainZoomFactor * ratio))
            do {
                try dev.lockForConfiguration()
                dev.ramp(toVideoZoomFactor: targetZoom, withRate: 18.0)
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    func focus(at normalizedPoint: CGPoint) {
        sessionQueue.async {
            guard let dev = self.currentDevice else { return }
            do {
                try dev.lockForConfiguration()
                if dev.isFocusPointOfInterestSupported {
                    dev.focusPointOfInterest = normalizedPoint
                    dev.focusMode = .autoFocus
                }
                if dev.isExposurePointOfInterestSupported {
                    dev.exposurePointOfInterest = normalizedPoint
                    dev.exposureMode = .autoExpose
                }
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    func capturePhoto() {
        guard !isCapturing else { return }
        DispatchQueue.main.async { self.isCapturing = true }

        sessionQueue.async {
            let settings: AVCapturePhotoSettings
            if !self.isFrontCamera,
               self.preferProRAW,
               self.photoOutput.isAppleProRAWEnabled,
               let rawFormat = self.photoOutput.availableRawPhotoPixelFormatTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawFormat)
            } else if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }

            if self.photoOutput.supportedFlashModes.contains(self.flashSetting.avMode) {
                settings.flashMode = self.flashSetting.avMode
            }
            settings.photoQualityPrioritization = .quality

            if let conn = self.photoOutput.connection(with: .video) {
                self.applyPortraitOrientation(to: conn, mirror: self.isFrontCamera)
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureAndStart() {
        sessionQueue.async {
            if self.session.inputs.isEmpty {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                self.installDevice(front: false)

                self.videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.setSampleBufferDelegate(self, queue: self.videoQueue)
                if self.session.canAddOutput(self.videoOutput) {
                    self.session.addOutput(self.videoOutput)
                }

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                    self.photoOutput.maxPhotoQualityPrioritization = .quality
                    if self.photoOutput.isAppleProRAWSupported {
                        self.photoOutput.isAppleProRAWEnabled = true
                        DispatchQueue.main.async { self.proRAWSupported = true }
                    }
                }

                if let conn = self.videoOutput.connection(with: .video) {
                    self.applyPortraitOrientation(to: conn, mirror: false)
                }
                self.session.commitConfiguration()
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private func reconfigureInput(front: Bool) {
        session.beginConfiguration()
        for inp in session.inputs {
            session.removeInput(inp)
        }
        installDevice(front: front)
        if let conn = videoOutput.connection(with: .video) {
            applyPortraitOrientation(to: conn, mirror: front)
        }
        session.commitConfiguration()
    }

    private func installDevice(front: Bool) {
        let device: AVCaptureDevice?
        if front {
            device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        } else {
            // Prefer virtual multi-camera for seamless 0.5x (13mm) / 1x (26mm) / 2x (52mm) switching
            device = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        guard let dev = device, let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
            return
        }
        session.addInput(input)
        currentDevice = dev

        // Determine main 1x zoom factor on virtual multi-cam devices (e.g. 2.0 when ultra-wide is 1.0)
        if !front, let switchOver = dev.virtualDeviceSwitchOverVideoZoomFactors.first {
            let hasUltraWide = dev.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
            baseMainZoomFactor = hasUltraWide ? CGFloat(truncating: switchOver) : 1.0
            let focals: [Int] = hasUltraWide ? [13, 26, 35, 52] : [26, 35, 52, 77]
            DispatchQueue.main.async {
                self.availableFocalsMM = focals
                if !focals.contains(self.selectedFocalMM) { self.selectedFocalMM = 26 }
                self.updateLensSummary()
            }
            do {
                try dev.lockForConfiguration()
                let target = baseMainZoomFactor * (CGFloat(selectedFocalMM) / 26.0)
                dev.videoZoomFactor = max(dev.minAvailableVideoZoomFactor, min(dev.maxAvailableVideoZoomFactor, target))
                dev.unlockForConfiguration()
            } catch {}
        } else {
            baseMainZoomFactor = 1.0
        }
    }

    private func applyPortraitOrientation(to conn: AVCaptureConnection, mirror: Bool) {
        if #available(iOS 17.0, *) {
            if conn.isVideoRotationAngleSupported(90) {
                conn.videoRotationAngle = 90
            }
        } else if conn.isVideoOrientationSupported {
            conn.videoOrientation = .portrait
        }
        if conn.isVideoMirroringSupported {
            conn.isVideoMirrored = mirror
        }
    }

    private func updateLensSummary() {
        if isFrontCamera {
            lensSummary = "前置 · 23 mm"
        } else if selectedFocalMM <= 16 {
            lensSummary = "超广角 · \(selectedFocalMM) mm"
        } else if selectedFocalMM >= 50 {
            lensSummary = "长焦 · \(selectedFocalMM) mm"
        } else {
            lensSummary = "主摄 · \(selectedFocalMM) mm"
        }
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onLiveFrame?(pb, isFrontCamera)
    }
}

extension CameraManager: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        defer { DispatchQueue.main.async { self.isCapturing = false } }
        guard error == nil, let data = photo.fileDataRepresentation() else { return }

        let cgImage: CGImage?
        if photo.isRawPhoto, let rawFilter = CIRAWFilter(imageData: data, identifierHint: nil), let outCI = rawFilter.outputImage {
            let ctx = CIContext(options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])
            cgImage = ctx.createCGImage(outCI, from: outCI.extent)
        } else if let uiImg = UIImage(data: data) {
            cgImage = uiImg.uprightCGImage()
        } else {
            cgImage = nil
        }

        guard let finalCG = cgImage else { return }
        let shot = CapturedShot(
            originalCGImage: finalCG,
            rawData: data,
            isRAW: photo.isRawPhoto,
            focalLengthMM: isFrontCamera ? 23 : selectedFocalMM,
            location: locationEnabled ? latestLocation : nil
        )
        DispatchQueue.main.async {
            self.onPhotoCaptured?(shot)
        }
    }
}

extension CameraManager: CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        latestLocation = locations.last
    }
}

extension UIImage {
    func uprightCGImage() -> CGImage? {
        if imageOrientation == .up, let cg = cgImage { return cg }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let img = renderer.image { _ in
            self.draw(in: CGRect(origin: .zero, size: size))
        }
        return img.cgImage
    }
}
