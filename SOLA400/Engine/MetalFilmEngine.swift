import Foundation
import Metal
import MetalKit
import CoreVideo
import CoreImage
import UIKit
import Vision
import simd

struct FilmUniforms {
    var exposure: Float
    var temp: Float
    var tint: Float
    var highlight: Float
    var skin: Float
    var halation: Float
    var grain: Float
    var contrast: Float
    var stock: Int32
    var hasLumiLut: Int32
    var hasCustomLut: Int32
    var customLutIntensity: Float
    var compareOriginal: Int32
    var negativeMode: Int32
    var customLutStack: Int32
    var hasHsl: Int32
    var faceCount: Int32
    var isLivePreview: Int32
    var resolution: SIMD2<Float>
    var blurDir: SIMD2<Float>
}

struct HSLUniforms {
    var c0: SIMD4<Float>
    var c1: SIMD4<Float>
    var c2: SIMD4<Float>
    var c3: SIMD4<Float>
    var c4: SIMD4<Float>
    var c5: SIMD4<Float>
    var c6: SIMD4<Float>
    var c7: SIMD4<Float>
}

struct FaceUniforms {
    var f0: SIMD4<Float>
    var f1: SIMD4<Float>
    var f2: SIMD4<Float>
    var f3: SIMD4<Float>
}

struct BlitUniforms {
    var uvScale: SIMD2<Float>
    var uvOffset: SIMD2<Float>
    var rotate90: Int32
    var mirrorX: Int32
}

final class MetalFilmEngine {
    static let shared = MetalFilmEngine()

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    private var textureCache: CVMetalTextureCache?

    private let brightPipeline: MTLComputePipelineState
    private let blurPipeline: MTLComputePipelineState
    private let filmPipeline: MTLComputePipelineState
    private let blitPipeline: MTLRenderPipelineState

    private var lumiLutTexture: MTLTexture?
    private var dummyLutTexture: MTLTexture!
    private var customLutCache: [String: MTLTexture] = [:]
    private let lutCacheLock = NSLock()
    private(set) var hasLumiLut: Bool = false

    // Reusable live-preview intermediate textures (avoid per-frame allocations at 60fps)
    private var liveOutTex: MTLTexture?
    private var liveHalA: MTLTexture?
    private var liveHalB: MTLTexture?

    private init() {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue(),
              let lib = dev.makeDefaultLibrary() else {
            fatalError("Metal device or default shader library unavailable.")
        }
        self.device = dev
        self.commandQueue = queue

        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &cache)

        do {
            brightPipeline = try dev.makeComputePipelineState(function: lib.makeFunction(name: "brightPassKernel")!)
            blurPipeline   = try dev.makeComputePipelineState(function: lib.makeFunction(name: "blurKernel")!)
            filmPipeline   = try dev.makeComputePipelineState(function: lib.makeFunction(name: "filmDevelopKernel")!)

            let rpDesc = MTLRenderPipelineDescriptor()
            rpDesc.vertexFunction = lib.makeFunction(name: "blitVertex")
            rpDesc.fragmentFunction = lib.makeFunction(name: "blitFragment")
            rpDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
            blitPipeline = try dev.makeRenderPipelineState(descriptor: rpDesc)
        } catch {
            fatalError("Failed to compile Metal pipelines: \(error)")
        }

        self.textureCache = cache
        dummyLutTexture = makeDummy3DTexture()
        loadBundledLumiLut()
    }

    private func makeDummy3DTexture() -> MTLTexture {
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba16Float
        desc.width = 1
        desc.height = 1
        desc.depth = 1
        desc.usage = [.shaderRead]
        let tex = device.makeTexture(descriptor: desc)!
        var px: [Float16] = [0, 0, 0, 1]
        tex.replace(region: MTLRegionMake3D(0, 0, 0, 1, 1, 1), mipmapLevel: 0, slice: 0, withBytes: &px, bytesPerRow: 8, bytesPerImage: 8)
        return tex
    }

    func parseCubeTexture(from text: String) -> (MTLTexture, Int)? {
        var size = 0
        var halves: [Float16] = []
        halves.reserveCapacity(33 * 33 * 33 * 4)

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, let s = Int(parts[1]) { size = s }
                continue
            }
            if let first = line.first, first.isLetter { continue }
            let parts = line.split(whereSeparator: \.isWhitespace)
            if parts.count >= 3,
               let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]) {
                halves.append(Float16(max(0.0, min(1.0, r))))
                halves.append(Float16(max(0.0, min(1.0, g))))
                halves.append(Float16(max(0.0, min(1.0, b))))
                halves.append(Float16(1.0))
            }
        }
        guard size >= 2, halves.count >= size * size * size * 4 else { return nil }

        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba16Float
        desc.width = size
        desc.height = size
        desc.depth = size
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }

        let region = MTLRegionMake3D(0, 0, 0, size, size, size)
        halves.withUnsafeBytes { ptr in
            tex.replace(
                region: region,
                mipmapLevel: 0,
                slice: 0,
                withBytes: ptr.baseAddress!,
                bytesPerRow: size * 8,
                bytesPerImage: size * size * 8
            )
        }
        return (tex, size)
    }

    func registerCustomLUT(filename: String, texture: MTLTexture) {
        lutCacheLock.lock()
        customLutCache[filename] = texture
        lutCacheLock.unlock()
    }

    func removeCustomLUT(filename: String) {
        lutCacheLock.lock()
        customLutCache.removeValue(forKey: filename)
        lutCacheLock.unlock()
    }

    private func resolveCustomLUT(filename: String?) -> MTLTexture? {
        guard let name = filename, !name.isEmpty else { return nil }
        lutCacheLock.lock()
        let cached = customLutCache[name]
        lutCacheLock.unlock()
        if let cached { return cached }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("SolaLUTs", isDirectory: true).appendingPathComponent(name)
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let (tex, _) = parseCubeTexture(from: text) else { return nil }
        registerCustomLUT(filename: name, texture: tex)
        return tex
    }

    private func loadBundledLumiLut() {
        guard let url = Bundle.main.url(forResource: "lumi400_fitted", withExtension: "cube"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let (tex, _) = parseCubeTexture(from: text) else {
            print("[MetalFilmEngine] lumi400_fitted.cube not found in bundle; falling back to analytic curve.")
            return
        }
        self.lumiLutTexture = tex
        self.hasLumiLut = true
    }

    // Safe 9-scene calibrated darkroom print metering:
    // Normal daylight / indoor portraits stay at 0.0 EV (never blow out faces or wash out darks).
    // Only genuinely underexposed dusk/night photos receive automatic print lift.
    func computeAutoPrintEV(cgImage: CGImage) -> Float {
        let sw = 96
        let sh = max(1, Int(round(Double(cgImage.height) * Double(sw) / Double(max(1, cgImage.width)))))
        var pixels = [UInt8](repeating: 0, count: sw * sh * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: sw,
            height: sh,
            bitsPerComponent: 8,
            bytesPerRow: sw * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0.0 }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sw, height: sh))

        let n = sw * sh
        var lumas = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let r = Float(pixels[i * 4]) / 255.0
            let g = Float(pixels[i * 4 + 1]) / 255.0
            let b = Float(pixels[i * 4 + 2]) / 255.0
            lumas[i] = 0.299 * r + 0.587 * g + 0.114 * b
        }
        lumas.sort()
        let p50 = lumas[min(n - 1, Int(Float(n) * 0.50))]
        let p98 = lumas[min(n - 1, Int(Float(n) * 0.98))]
        if p98 < 0.08 { return 0.0 }

        var ev: Float = 0.0
        if p98 < 0.58 && p50 < 0.14 {
            ev = -1.65 * log2(max(0.15, p98) / 0.80)
            ev = max(0.0, min(2.40, ev))
        } else if p98 < 0.78 && p50 >= 0.22 {
            // Flat-lit indoor / pastel scenes with generous highlight headroom: gentle <= +0.30 EV lift
            // lifts shaded skin cleanly into Lumi's smooth shoulder without blowing out dark scenes.
            ev = max(0.0, min(0.30, (0.78 - p98) * 2.5))
        } else if p50 > 0.52 && p98 > 0.88 {
            ev = -0.30
        }
        return round(ev / 0.05) * 0.05
    }

    func detectFaceEllipses(in cgImage: CGImage) -> (FaceUniforms, Int32) {
        let zero = SIMD4<Float>(0, 0, 0.01, 0.01)
        var arr = [zero, zero, zero, zero]
        var count: Int32 = 0

        let req = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        if (try? handler.perform([req])) != nil,
           let results = req.results, !results.isEmpty {
            let sorted = results.sorted { ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height) }
            for (idx, obs) in sorted.prefix(4).enumerated() {
                let box = obs.boundingBox
                let cx = Float(box.midX)
                let cy = Float(1.0 - box.midY) // Flip Vision bottom-left Y to Metal top-left UV
                let rx = max(0.03, Float(box.width) * 0.62)
                let ry = max(0.03, Float(box.height) * 0.68)
                arr[idx] = SIMD4<Float>(cx, cy, rx, ry)
                count += 1
            }
        }
        return (FaceUniforms(f0: arr[0], f1: arr[1], f2: arr[2], f3: arr[3]), count)
    }

    func downsampleCGImage(_ cgImage: CGImage, maxDimension: Int) -> CGImage {
        let natW = cgImage.width
        let natH = cgImage.height
        let scale = min(1.0, Double(maxDimension) / Double(max(natW, natH)))
        if scale >= 0.99 { return cgImage }
        let w = max(1, Int(round(Double(natW) * scale)))
        let h = max(1, Int(round(Double(natH) * scale)))
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return cgImage }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? cgImage
    }

    private func makeUniforms(recipe: FilmRecipe, w: Int, h: Int, hasCustomLut: Bool, faceCount: Int32 = 0, isLivePreview: Bool = false, compare: Bool = false, negative: Bool = false) -> FilmUniforms {
        FilmUniforms(
            exposure: recipe.exposure,
            temp: recipe.temp / 100.0,
            tint: recipe.tint / 100.0,
            highlight: recipe.highlight / 100.0,
            skin: recipe.skin / 100.0,
            halation: recipe.halation / 100.0,
            grain: recipe.grain / 100.0,
            contrast: recipe.contrast / 100.0,
            stock: recipe.stock.shaderIndex,
            hasLumiLut: hasLumiLut ? 1 : 0,
            hasCustomLut: hasCustomLut ? 1 : 0,
            customLutIntensity: recipe.customLUTIntensity,
            compareOriginal: compare ? 1 : 0,
            negativeMode: negative ? 1 : 0,
            customLutStack: recipe.customLUTStackWithFilm ? 1 : 0,
            hasHsl: recipe.hsl.isNeutral ? 0 : 1,
            faceCount: faceCount,
            isLivePreview: isLivePreview ? 1 : 0,
            resolution: SIMD2<Float>(Float(w), Float(h)),
            blurDir: SIMD2<Float>(0, 0)
        )
    }

    private func makeHSLUniforms(from hsl: HSLSettings) -> HSLUniforms {
        func pack(_ a: HSLAdjustment) -> SIMD4<Float> {
            SIMD4<Float>(a.hue / 100.0, a.saturation / 100.0, a.luminance / 100.0, 0.0)
        }
        return HSLUniforms(
            c0: pack(hsl.red),
            c1: pack(hsl.orange),
            c2: pack(hsl.yellow),
            c3: pack(hsl.green),
            c4: pack(hsl.cyan),
            c5: pack(hsl.blue),
            c6: pack(hsl.purple),
            c7: pack(hsl.magenta)
        )
    }

    private func ensureTexture(_ target: inout MTLTexture?, width: Int, height: Int, format: MTLPixelFormat) -> MTLTexture? {
        if let t = target, t.width == width, t.height == height, t.pixelFormat == format {
            return t
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .private
        target = device.makeTexture(descriptor: desc)
        return target
    }

    private func dispatch(encoder: MTLComputeCommandEncoder, pipeline: MTLComputePipelineState, width: Int, height: Int) {
        let tw = min(16, pipeline.threadExecutionWidth)
        let th = min(16, pipeline.maxTotalThreadsPerThreadgroup / tw)
        let tg = MTLSize(width: tw, height: th, depth: 1)
        let grid = MTLSize(width: width, height: height, depth: 1)
        encoder.setComputePipelineState(pipeline)
        encoder.dispatchThreads(grid, threadsPerThreadgroup: tg)
    }

    private func encodeFilmPasses(
        cmd: MTLCommandBuffer,
        srcTex: MTLTexture,
        halA: MTLTexture,
        halB: MTLTexture,
        dstTex: MTLTexture,
        recipe: FilmRecipe,
        faces: FaceUniforms = FaceUniforms(
            f0: SIMD4<Float>(0, 0, 0.01, 0.01),
            f1: SIMD4<Float>(0, 0, 0.01, 0.01),
            f2: SIMD4<Float>(0, 0, 0.01, 0.01),
            f3: SIMD4<Float>(0, 0, 0.01, 0.01)
        ),
        faceCount: Int32 = 0,
        isLivePreview: Bool = false,
        compare: Bool,
        negative: Bool
    ) {
        guard let enc = cmd.makeComputeCommandEncoder() else { return }
        let customTex = resolveCustomLUT(filename: recipe.customLUTFilename)
        var u = makeUniforms(recipe: recipe, w: dstTex.width, h: dstTex.height, hasCustomLut: customTex != nil, faceCount: faceCount, isLivePreview: isLivePreview, compare: compare, negative: negative)

        if !compare && !negative {
            // Pass 1: Bright pass
            enc.setTexture(srcTex, index: 0)
            enc.setTexture(halA, index: 1)
            enc.setBytes(&u, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            dispatch(encoder: enc, pipeline: brightPipeline, width: halA.width, height: halA.height)

            // Pass 2: Horizontal blur
            u.blurDir = SIMD2<Float>(1.0 / Float(halB.width), 0.0)
            enc.setTexture(halA, index: 0)
            enc.setTexture(halB, index: 1)
            enc.setBytes(&u, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            dispatch(encoder: enc, pipeline: blurPipeline, width: halB.width, height: halB.height)

            // Pass 3: Vertical blur
            u.blurDir = SIMD2<Float>(0.0, 1.0 / Float(halA.height))
            enc.setTexture(halB, index: 0)
            enc.setTexture(halA, index: 1)
            enc.setBytes(&u, length: MemoryLayout<FilmUniforms>.stride, index: 0)
            dispatch(encoder: enc, pipeline: blurPipeline, width: halA.width, height: halA.height)
        }

        // Pass 4: Film Develop
        var hslU = makeHSLUniforms(from: recipe.hsl)
        var faceU = faces
        enc.setTexture(srcTex, index: 0)
        enc.setTexture(halA, index: 1)
        enc.setTexture(lumiLutTexture ?? dummyLutTexture, index: 2)
        enc.setTexture(customTex ?? dummyLutTexture, index: 3)
        enc.setTexture(dstTex, index: 4)
        enc.setBytes(&u, length: MemoryLayout<FilmUniforms>.stride, index: 0)
        enc.setBytes(&hslU, length: MemoryLayout<HSLUniforms>.stride, index: 1)
        enc.setBytes(&faceU, length: MemoryLayout<FaceUniforms>.stride, index: 2)
        dispatch(encoder: enc, pipeline: filmPipeline, width: dstTex.width, height: dstTex.height)
        enc.endEncoding()
    }

    // 60fps Live Viewfinder render directly from camera CVPixelBuffer (zero CPU copy!)
    func renderLivePreview(
        pixelBuffer: CVPixelBuffer,
        isFrontCamera: Bool,
        recipe: FilmRecipe,
        to view: MTKView
    ) {
        guard let cache = textureCache,
              let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmd = commandQueue.makeCommandBuffer() else { return }

        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, w, h, 0, &cvTex
        )
        guard status == kCVReturnSuccess, let unwrapped = cvTex, let srcTex = CVMetalTextureGetTexture(unwrapped) else { return }

        let bw = max(64, w / 3)
        let bh = max(64, h / 3)
        guard let outTex = ensureTexture(&liveOutTex, width: w, height: h, format: .bgra8Unorm),
              let halA = ensureTexture(&liveHalA, width: bw, height: bh, format: .rgba8Unorm),
              let halB = ensureTexture(&liveHalB, width: bw, height: bh, format: .rgba8Unorm) else { return }

        encodeFilmPasses(cmd: cmd, srcTex: srcTex, halA: halA, halB: halB, dstTex: outTex, recipe: recipe, isLivePreview: true, compare: false, negative: false)

        // Aspect-fill blit into MTKView drawable
        let viewAspect = Float(view.drawableSize.width / max(1, view.drawableSize.height))
        let texAspect = Float(w) / Float(max(1, h))
        var uvScale = SIMD2<Float>(1, 1)
        var uvOffset = SIMD2<Float>(0, 0)
        if texAspect > viewAspect {
            let sx = viewAspect / texAspect
            uvScale.x = sx
            uvOffset.x = (1.0 - sx) * 0.5
        } else {
            let sy = texAspect / viewAspect
            uvScale.y = sy
            uvOffset.y = (1.0 - sy) * 0.5
        }
        var blitU = BlitUniforms(uvScale: uvScale, uvOffset: uvOffset, rotate90: 0, mirrorX: isFrontCamera ? 1 : 0)

        if let rEnc = cmd.makeRenderCommandEncoder(descriptor: rpd) {
            rEnc.setRenderPipelineState(blitPipeline)
            rEnc.setFragmentTexture(outTex, index: 0)
            rEnc.setFragmentBytes(&blitU, length: MemoryLayout<BlitUniforms>.stride, index: 0)
            rEnc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            rEnc.endEncoding()
        }
        cmd.present(drawable)
        cmd.commit()
    }

    // High-resolution still photo processing (preserves raw device RGB without P3 shift!)
    func renderStill(
        cgImage: CGImage,
        recipe: FilmRecipe,
        maxDimension: Int = 3600,
        compareOriginal: Bool = false,
        negativeMode: Bool = false,
        cachedFaces: (FaceUniforms, Int32)? = nil
    ) -> UIImage? {
        let natW = cgImage.width
        let natH = cgImage.height
        let scale = min(1.0, Double(maxDimension) / Double(max(natW, natH)))
        let w = max(1, Int(round(Double(natW) * scale)))
        let h = max(1, Int(round(Double(natH) * scale)))

        var rawBytes = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rawBytes,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let srcDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        srcDesc.usage = [.shaderRead]
        guard let srcTex = device.makeTexture(descriptor: srcDesc) else { return nil }
        srcTex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: rawBytes, bytesPerRow: w * 4)

        let bw = max(64, w / 3)
        let bh = max(64, h / 3)
        let halDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: bw, height: bh, mipmapped: false)
        halDesc.usage = [.shaderRead, .shaderWrite]
        halDesc.storageMode = .private

        let dstDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        dstDesc.usage = [.shaderWrite]
        dstDesc.storageMode = .shared

        guard let halA = device.makeTexture(descriptor: halDesc),
              let halB = device.makeTexture(descriptor: halDesc),
              let dstTex = device.makeTexture(descriptor: dstDesc),
              let cmd = commandQueue.makeCommandBuffer() else { return nil }

        let (faceU, faceCount): (FaceUniforms, Int32)
        if let cached = cachedFaces {
            faceU = cached.0
            faceCount = cached.1
        } else if !compareOriginal && !negativeMode {
            let detected = detectFaceEllipses(in: cgImage)
            faceU = detected.0
            faceCount = detected.1
        } else {
            faceU = FaceUniforms(
                f0: SIMD4<Float>(0, 0, 0.01, 0.01),
                f1: SIMD4<Float>(0, 0, 0.01, 0.01),
                f2: SIMD4<Float>(0, 0, 0.01, 0.01),
                f3: SIMD4<Float>(0, 0, 0.01, 0.01)
            )
            faceCount = 0
        }

        encodeFilmPasses(cmd: cmd, srcTex: srcTex, halA: halA, halB: halB, dstTex: dstTex, recipe: recipe, faces: faceU, faceCount: faceCount, isLivePreview: false, compare: compareOriginal, negative: negativeMode)
        cmd.commit()
        cmd.waitUntilCompleted()

        var outBytes = [UInt8](repeating: 0, count: w * h * 4)
        dstTex.getBytes(&outBytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

        guard let outCtx = CGContext(
            data: &outBytes,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let outCG = outCtx.makeImage() else { return nil }

        return UIImage(cgImage: outCG)
    }

    // Export a darkroom film contact sheet with sprockets, frame numbers & dates
    func generateContactSheet(entries: [(UIImage, DevelopedPhoto)]) -> UIImage? {
        guard !entries.isEmpty else { return nil }
        let cols = min(3, max(1, entries.count))
        let rows = Int(ceil(Double(entries.count) / Double(cols)))
        let cellW: CGFloat = 640
        let cellH: CGFloat = 500
        let pad: CGFloat = 44
        let gap: CGFloat = 24
        let headerH: CGFloat = 110
        let footerH: CGFloat = 60
        let sheetW = pad * 2 + CGFloat(cols) * cellW + CGFloat(cols - 1) * gap
        let sheetH = headerH + footerH + CGFloat(rows) * (cellH + 34)

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: sheetW, height: sheetH))
        return renderer.image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: sheetW, height: sheetH))

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 30, weight: .bold),
                .foregroundColor: UIColor(red: 0.98, green: 0.73, blue: 0.12, alpha: 1)
            ]
            let subAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .medium),
                .foregroundColor: UIColor(white: 0.60, alpha: 1)
            ]
            NSString(string: "SOLA 400 · CONTACT SHEET").draw(at: CGPoint(x: pad, y: 30), withAttributes: titleAttr)
            let today = entries.first?.1.dateSectionKey ?? ""
            NSString(string: "FRAMES: \(entries.count)   DATE: \(today)").draw(at: CGPoint(x: pad, y: 70), withAttributes: subAttr)

            for (idx, (img, meta)) in entries.enumerated() {
                let c = idx % cols
                let r = idx / cols
                let x = pad + CGFloat(c) * (cellW + gap)
                let y = headerH + CGFloat(r) * (cellH + 34)

                let cardRect = CGRect(x: x, y: y, width: cellW, height: cellH)
                UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1).setFill()
                UIBezierPath(roundedRect: cardRect, cornerRadius: 10).fill()

                let innerW = cellW - 24
                let innerH = cellH - 54
                let sc = min(innerW / max(1, img.size.width), innerH / max(1, img.size.height))
                let dw = img.size.width * sc
                let dh = img.size.height * sc
                img.draw(in: CGRect(x: x + (cellW - dw) / 2, y: y + 14 + (innerH - dh) / 2, width: dw, height: dh))

                let labelAttr: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .bold),
                    .foregroundColor: UIColor(red: 0.98, green: 0.73, blue: 0.12, alpha: 1)
                ]
                NSString(string: "▶ \(meta.frameCode)  \(meta.recipe.stock.displayName)  \(meta.focalLengthMM)mm")
                    .draw(at: CGPoint(x: x + 14, y: y + cellH - 32), withAttributes: labelAttr)
            }
        }
    }
}
