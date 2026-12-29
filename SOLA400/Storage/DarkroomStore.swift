import Foundation
import Combine
import UIKit
import Photos
import CoreImage
import CoreLocation

final class DarkroomStore: ObservableObject {
    @Published var photos: [DevelopedPhoto] = []
    @Published var customLUTs: [CustomLUT] = []
    @Published var autoSaveToPhotos: Bool = true
    @Published var developSpeed: DevelopRitualSpeed = .slow {
        didSet {
            UserDefaults.standard.set(developSpeed.rawValue, forKey: "sola400.developSpeed")
        }
    }

    private let fm = FileManager.default
    private let rollDir: URL
    private let indexURL: URL
    private let lutDir: URL
    private let lutIndexURL: URL
    private let workQueue = DispatchQueue(label: "com.sola400.darkroom.store", qos: .userInitiated)

    init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        rollDir = docs.appendingPathComponent("SolaRoll", isDirectory: true)
        indexURL = rollDir.appendingPathComponent("roll_index.json")
        lutDir = docs.appendingPathComponent("SolaLUTs", isDirectory: true)
        lutIndexURL = lutDir.appendingPathComponent("luts_index.json")
        try? fm.createDirectory(at: rollDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: lutDir, withIntermediateDirectories: true)
        if let savedSpeed = UserDefaults.standard.string(forKey: "sola400.developSpeed"),
           let parsed = DevelopRitualSpeed(rawValue: savedSpeed) {
            developSpeed = parsed
        }
        loadIndex()
        loadLUTIndex()
    }

    var latestThumbnail: UIImage? {
        guard let first = photos.first else { return nil }
        return loadThumbnail(for: first)
    }

    func loadThumbnail(for photo: DevelopedPhoto) -> UIImage? {
        let url = rollDir.appendingPathComponent(photo.thumbnailFilename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func loadDevelopedImage(for photo: DevelopedPhoto) -> UIImage? {
        let url = rollDir.appendingPathComponent(photo.developedFilename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func loadOriginalCGImage(for photo: DevelopedPhoto) -> CGImage? {
        let url = rollDir.appendingPathComponent(photo.originalFilename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        if photo.isRAW, let raw = CIRAWFilter(imageData: data, identifierHint: nil), let outCI = raw.outputImage {
            let ctx = CIContext(options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])
            return ctx.createCGImage(outCI, from: outCI.extent)
        }
        return UIImage(data: data)?.uprightCGImage()
    }

    /// Processes a captured or imported photo asynchronously, returning both the C-41 negative preview
    /// (for the developing animation!) and the finished developed print.
    func developAndStore(
        originalCG: CGImage,
        rawData: Data?,
        isRAW: Bool,
        focalLengthMM: Int,
        baseRecipe: FilmRecipe,
        applyAutoMetering: Bool,
        location: CLLocation?,
        onNegativeReady: @escaping (UIImage, String) -> Void,
        onFinished: @escaping (DevelopedPhoto, UIImage) -> Void
    ) {
        let nextIndex = photos.count + 1
        let frameCode = String(format: "%02dA", nextIndex)

        workQueue.async {
            let engine = MetalFilmEngine.shared

            // 1. Immediately generate lightweight C-41 amber negative for developing animation (~15ms)
            if let negImg = engine.renderStill(cgImage: originalCG, recipe: baseRecipe, maxDimension: 960, negativeMode: true) {
                DispatchQueue.main.async {
                    onNegativeReady(negImg, frameCode)
                }
            }

            // 2. Darkroom auto-metering (when user left exposure at 0.0 and is in SOLA 400 stock, not pure custom LUT)
            var finalRecipe = baseRecipe
            let autoEV = engine.computeAutoPrintEV(cgImage: originalCG)
            let isPureCustomLUT = (baseRecipe.customLUTFilename != nil && !baseRecipe.customLUTStackWithFilm)
            if applyAutoMetering && !isPureCustomLUT && baseRecipe.stock == .sola400 && abs(baseRecipe.exposure) < 0.01 {
                finalRecipe.exposure = autoEV
            }

            // 3. Full-resolution Metal film development
            guard let developed = engine.renderStill(cgImage: originalCG, recipe: finalRecipe, maxDimension: 3600) else {
                return
            }

            let id = UUID()
            let origExt = isRAW ? "dng" : "jpg"
            let origName = "orig_\(id.uuidString).\(origExt)"
            let devName  = "dev_\(id.uuidString).jpg"
            let thumbName = "thumb_\(id.uuidString).jpg"

            if let dataToSave = rawData {
                try? dataToSave.write(to: self.rollDir.appendingPathComponent(origName))
            } else if let jpg = UIImage(cgImage: originalCG).jpegData(compressionQuality: 0.94) {
                try? jpg.write(to: self.rollDir.appendingPathComponent(origName))
            }

            if let devData = developed.jpegData(compressionQuality: 0.98) {
                try? devData.write(to: self.rollDir.appendingPathComponent(devName))
            }
            if let thumb = self.makeThumbnail(from: developed, maxSide: 420),
               let tData = thumb.jpegData(compressionQuality: 0.84) {
                try? tData.write(to: self.rollDir.appendingPathComponent(thumbName))
            }

            let entry = DevelopedPhoto(
                id: id,
                frameCode: frameCode,
                capturedAt: Date(),
                originalFilename: origName,
                developedFilename: devName,
                thumbnailFilename: thumbName,
                focalLengthMM: focalLengthMM,
                isRAW: isRAW,
                autoEV: autoEV,
                recipe: finalRecipe
            )

            DispatchQueue.main.async {
                self.photos.insert(entry, at: 0)
                self.saveIndex()
                if self.autoSaveToPhotos {
                    self.saveToSystemPhotoLibrary(image: developed, location: location)
                }
                onFinished(entry, developed)
            }
        }
    }

    func updateRedeveloped(photoID: UUID, newRecipe: FilmRecipe, renderedImage: UIImage) {
        guard let idx = photos.firstIndex(where: { $0.id == photoID }) else { return }
        photos[idx].recipe = newRecipe
        let meta = photos[idx]
        saveIndex()

        workQueue.async {
            if let devData = renderedImage.jpegData(compressionQuality: 0.98) {
                try? devData.write(to: self.rollDir.appendingPathComponent(meta.developedFilename))
            }
            if let thumb = self.makeThumbnail(from: renderedImage, maxSide: 420),
               let tData = thumb.jpegData(compressionQuality: 0.84) {
                try? tData.write(to: self.rollDir.appendingPathComponent(meta.thumbnailFilename))
            }
            DispatchQueue.main.async {
                self.objectWillChange.send()
            }
        }
    }

    func deletePhoto(_ photo: DevelopedPhoto) {
        photos.removeAll { $0.id == photo.id }
        saveIndex()
        for name in [photo.originalFilename, photo.developedFilename, photo.thumbnailFilename] {
            try? fm.removeItem(at: rollDir.appendingPathComponent(name))
        }
    }

    func saveToSystemPhotoLibrary(image: UIImage, location: CLLocation? = nil, completion: ((Bool) -> Void)? = nil) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetChangeRequest.creationRequestForAsset(from: image)
                if let loc = location { req.location = loc }
            }) { success, _ in
                DispatchQueue.main.async { completion?(success) }
            }
        }
    }

    private func makeThumbnail(from img: UIImage, maxSide: CGFloat) -> UIImage? {
        let scale = min(1.0, maxSide / max(img.size.width, img.size.height))
        let sz = CGSize(width: max(1, img.size.width * scale), height: max(1, img.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: sz)
        return renderer.image { _ in img.draw(in: CGRect(origin: .zero, size: sz)) }
    }

    func importCubeLUT(from url: URL) throws -> CustomLUT {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let text = try String(contentsOf: url, encoding: .utf8)
        guard let (tex, size) = MetalFilmEngine.shared.parseCubeTexture(from: text) else {
            throw NSError(domain: "SOLA400", code: 1, userInfo: [NSLocalizedDescriptionKey: "不是有效的 .cube 3D LUT 文件"])
        }
        let id = UUID()
        let displayName = url.deletingPathExtension().lastPathComponent
        let filename = "lut_\(id.uuidString).cube"
        let dst = lutDir.appendingPathComponent(filename)
        try text.write(to: dst, atomically: true, encoding: .utf8)
        MetalFilmEngine.shared.registerCustomLUT(filename: filename, texture: tex)

        let entry = CustomLUT(id: id, name: displayName, filename: filename, gridSize: size, createdAt: Date())
        DispatchQueue.main.async {
            self.customLUTs.insert(entry, at: 0)
            self.saveLUTIndex()
        }
        return entry
    }

    func deleteCustomLUT(_ lut: CustomLUT) {
        customLUTs.removeAll { $0.id == lut.id }
        saveLUTIndex()
        MetalFilmEngine.shared.removeCustomLUT(filename: lut.filename)
        try? fm.removeItem(at: lutDir.appendingPathComponent(lut.filename))
    }

    private func loadLUTIndex() {
        guard let data = try? Data(contentsOf: lutIndexURL),
              let decoded = try? JSONDecoder().decode([CustomLUT].self, from: data) else { return }
        self.customLUTs = decoded
    }

    private func saveLUTIndex() {
        if let data = try? JSONEncoder().encode(customLUTs) {
            try? data.write(to: lutIndexURL)
        }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DevelopedPhoto].self, from: data) else { return }
        self.photos = decoded
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(photos) {
            try? data.write(to: indexURL)
        }
    }
}
