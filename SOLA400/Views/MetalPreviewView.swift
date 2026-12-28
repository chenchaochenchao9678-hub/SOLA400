import SwiftUI
import MetalKit
import CoreVideo

final class LiveMetalBridge: NSObject, MTKViewDelegate, ObservableObject {
    weak var mtkView: MTKView?
    var recipe: FilmRecipe = FilmStock.sola400.defaultRecipe
    private var latestBuffer: CVPixelBuffer?
    private var latestIsFront: Bool = false
    private let lock = NSLock()

    func updateFrame(_ pb: CVPixelBuffer, isFront: Bool) {
        lock.lock()
        latestBuffer = pb
        latestIsFront = isFront
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.mtkView?.draw()
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        lock.lock()
        let pb = latestBuffer
        let front = latestIsFront
        lock.unlock()

        guard let buffer = pb else { return }
        MetalFilmEngine.shared.renderLivePreview(
            pixelBuffer: buffer,
            isFrontCamera: front,
            recipe: recipe,
            to: view
        )
    }
}

struct MetalPreviewView: UIViewRepresentable {
    let bridge: LiveMetalBridge
    let recipe: FilmRecipe
    var onTapPoint: ((CGPoint) -> Void)?

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MetalFilmEngine.shared.device)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = false
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.clearColor = MTLClearColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1)
        view.delegate = bridge
        bridge.mtkView = view

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        bridge.recipe = recipe
        context.coordinator.onTapPoint = onTapPoint
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapPoint: onTapPoint)
    }

    final class Coordinator: NSObject {
        var onTapPoint: ((CGPoint) -> Void)?
        init(onTapPoint: ((CGPoint) -> Void)?) { self.onTapPoint = onTapPoint }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let v = gesture.view, v.bounds.width > 0, v.bounds.height > 0 else { return }
            let pt = gesture.location(in: v)
            let norm = CGPoint(x: pt.x / v.bounds.width, y: pt.y / v.bounds.height)
            onTapPoint?(norm)
        }
    }
}
