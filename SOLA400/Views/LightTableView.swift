import SwiftUI
import PhotosUI
import CoreImage
import UniformTypeIdentifiers

struct LightTableView: View {
    @EnvironmentObject var store: DarkroomStore
    @Environment(\.dismiss) private var dismiss

    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var selectedPhoto: DevelopedPhoto?
    @State private var isImporting = false
    @State private var toastMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    private var groupedByDate: [(String, [DevelopedPhoto])] {
        let dict = Dictionary(grouping: store.photos) { $0.dateSectionKey }
        return dict.keys.sorted(by: >).map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                SolaTheme.creamBg.ignoresSafeArea()

                if store.photos.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 22) {
                            ForEach(groupedByDate, id: \.0) { dateKey, items in
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Text(dateKey)
                                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                                            .foregroundColor(SolaTheme.inkDark)
                                        Text("· \(items.count) 帧")
                                            .font(.system(size: 12))
                                            .foregroundColor(SolaTheme.inkMuted)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)

                                    LazyVGrid(columns: columns, spacing: 14) {
                                        ForEach(items) { photo in
                                            lightTableCard(photo)
                                                .onTapGesture {
                                                    Taptic.tap()
                                                    selectedPhoto = photo
                                                }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                        .padding(.vertical, 14)
                    }
                }

                if isImporting {
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(SolaTheme.kodakYellow)
                        Text("暗房正在冲洗导入底片...")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white)
                    }
                    .padding(20)
                    .background(SolaTheme.gripSlate.opacity(0.95))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                if let msg = toastMessage {
                    VStack {
                        Text(msg)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(SolaTheme.inkDark)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(SolaTheme.kodakYellow)
                            .clipShape(Capsule())
                            .shadow(radius: 8)
                            .padding(.top, 12)
                        Spacer()
                    }
                    .transition(.opacity)
                }
            }
            .navigationTitle("观片台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "camera.fill")
                            Text("拍摄")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(SolaTheme.inkDark)
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if !store.photos.isEmpty {
                        Button("联系表") {
                            exportContactSheet()
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(SolaTheme.inkDark)
                    }

                    PhotosPicker(selection: $pickedItems, maxSelectionCount: 10, matching: .images) {
                        Text("+ 导入")
                            .font(.system(size: 14, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(SolaTheme.kodakYellow)
                            .foregroundColor(SolaTheme.inkDark)
                            .clipShape(Capsule())
                    }
                }
            }
            .onChange(of: pickedItems) { items in
                guard !items.isEmpty else { return }
                importSelectedPhotos(items)
            }
            .fullScreenCover(item: $selectedPhoto) { photo in
                PhotoDarkroomDetailView(photo: photo)
                    .environmentObject(store)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "film.stack")
                .font(.system(size: 44))
                .foregroundColor(SolaTheme.inkMuted)
            Text("观片台还是空的")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(SolaTheme.inkDark)
            Text("按下快门拍摄，或点右上角「+ 导入」相册原图/RAW 进行冲洗")
                .font(.system(size: 13))
                .foregroundColor(SolaTheme.inkMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

    private func lightTableCard(_ photo: DevelopedPhoto) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.14, green: 0.14, blue: 0.16)
                if let thumb = store.loadThumbnail(for: photo) {
                    Image(uiImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: 175)
                        .clipped()
                }
            }
            .frame(height: 175)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(8)

            HStack {
                Text(photo.frameCode)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(SolaTheme.kodakYellow)
                Text(photo.recipe.stock.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                if photo.isRAW {
                    Text("RAW")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.14))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .background(SolaTheme.gripSlate)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.10), radius: 6, y: 3)
    }

    private func showToast(_ msg: String) {
        withAnimation { toastMessage = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { toastMessage = nil }
        }
    }

    private func importSelectedPhotos(_ items: [PhotosPickerItem]) {
        isImporting = true
        pickedItems = []
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let isRAW = (CIRAWFilter(imageData: data, identifierHint: nil) != nil) && (UIImage(data: data) == nil)
                    let cgImg: CGImage?
                    if let rawFilter = CIRAWFilter(imageData: data, identifierHint: nil), let outCI = rawFilter.outputImage {
                        let ctx = CIContext(options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])
                        cgImg = ctx.createCGImage(outCI, from: outCI.extent)
                    } else {
                        cgImg = UIImage(data: data)?.uprightCGImage()
                    }
                    if let validCG = cgImg {
                        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                            store.developAndStore(
                                originalCG: validCG,
                                rawData: data,
                                isRAW: isRAW,
                                focalLengthMM: 26,
                                baseRecipe: FilmStock.sola400.defaultRecipe,
                                applyAutoMetering: true,
                                location: nil,
                                onNegativeReady: { _, _ in },
                                onFinished: { _, _ in cont.resume() }
                            )
                        }
                    }
                }
            }
            await MainActor.run {
                isImporting = false
                Taptic.success()
                showToast("已冲洗导入 \(items.count) 张底片")
            }
        }
    }

    private func exportContactSheet() {
        let subset = Array(store.photos.prefix(12))
        let pairs: [(UIImage, DevelopedPhoto)] = subset.compactMap { meta in
            guard let img = store.loadDevelopedImage(for: meta) else { return nil }
            return (img, meta)
        }
        guard let sheet = MetalFilmEngine.shared.generateContactSheet(entries: pairs) else { return }
        store.saveToSystemPhotoLibrary(image: sheet) { ok in
            Taptic.success()
            showToast(ok ? "胶片联系表已保存到系统相册" : "请在设置中开启相册保存权限")
        }
    }
}

/// 单通道防积压实时预览调度器：无论拨盘/HSL 滑块拖动多快，始终只执行最新一帧且绝不重复跑 Vision 人脸检测
final class PreviewRenderCoordinator: ObservableObject {
    private let queue = DispatchQueue(label: "com.sola400.darkroom.preview", qos: .userInteractive)
    private let lock = NSLock()
    private var isRendering = false
    private var pending: (CGImage, FilmRecipe, Bool, (FaceUniforms, Int32)?)?
    private var onImage: ((UIImage) -> Void)?

    func schedule(
        previewCG: CGImage,
        recipe: FilmRecipe,
        compareOriginal: Bool,
        cachedFaces: (FaceUniforms, Int32)?,
        completion: @escaping (UIImage) -> Void
    ) {
        lock.lock()
        pending = (previewCG, recipe, compareOriginal, cachedFaces)
        onImage = completion
        let shouldStart = !isRendering
        if shouldStart { isRendering = true }
        lock.unlock()

        if shouldStart {
            queue.async { [weak self] in
                self?.drainLoop()
            }
        }
    }

    private func drainLoop() {
        while true {
            lock.lock()
            guard let job = pending else {
                isRendering = false
                lock.unlock()
                return
            }
            let cb = onImage
            pending = nil
            lock.unlock()

            let (cg, rec, cmp, faces) = job
            if let img = MetalFilmEngine.shared.renderStill(
                cgImage: cg,
                recipe: rec,
                maxDimension: 1080,
                compareOriginal: cmp,
                cachedFaces: faces
            ) {
                DispatchQueue.main.async {
                    cb?(img)
                }
            }
        }
    }
}

// MARK: - 单张底片暗房二次无损冲洗页
struct PhotoDarkroomDetailView: View {
    let photo: DevelopedPhoto
    @EnvironmentObject var store: DarkroomStore
    @Environment(\.dismiss) private var dismiss

    @State private var recipe: FilmRecipe
    @State private var selectedParam: DialParameter = .exposure
    @State private var editTab: Int = 0 // 0 = 基础拨盘, 1 = HSL 分色
    @State private var originalCG: CGImage?
    @State private var previewCG: CGImage?
    @State private var cachedFaces: (FaceUniforms, Int32)?
    @State private var previewImage: UIImage?
    @State private var comparingOriginal: Bool = false
    @State private var showLUTImporter: Bool = false
    @State private var toastMsg: String?
    @StateObject private var renderCoordinator = PreviewRenderCoordinator()

    init(photo: DevelopedPhoto) {
        self.photo = photo
        _recipe = State(initialValue: photo.recipe)
    }

    var body: some View {
        ZStack {
            SolaTheme.gripDarker.ignoresSafeArea()

            VStack(spacing: 0) {
                // 顶栏
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(8)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(photo.frameCode) · \(recipe.stock.displayName)")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundColor(SolaTheme.kodakYellow)
                        Text("\(photo.dateSectionKey) · \(photo.focalLengthMM)mm \(photo.isRAW ? "· RAW" : "")")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.55))
                    }

                    Spacer()

                    Button("自动测光") {
                        recipe.exposure = photo.autoEV
                        Taptic.tick()
                        rerenderPreview()
                        saveCurrentRecipe()
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.10))
                    .foregroundColor(.white)
                    .clipShape(Capsule())

                    Button("保存相册") {
                        exportFullRes()
                    }
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(SolaTheme.kodakYellow)
                    .foregroundColor(SolaTheme.inkDark)
                    .clipShape(Capsule())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                // 中央照片预览（长按对比原图）
                ZStack {
                    if let img = previewImage {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal, 12)
                    } else {
                        ProgressView().tint(SolaTheme.kodakYellow)
                    }

                    if comparingOriginal {
                        VStack {
                            Text("原图 ORIGINAL")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.75))
                                .foregroundColor(SolaTheme.kodakYellow)
                                .clipShape(Capsule())
                                .padding(.top, 12)
                            Spacer()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 0.08, pressing: { pressing in
                    comparingOriginal = pressing
                    rerenderPreview()
                }, perform: {})

                // 底部胶片卷切换 + 机械拨盘
                VStack(spacing: 12) {
                    // 底部胶片卷切换 + 自定义 LUT + 机械拨盘
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FilmStock.allCases) { stock in
                                let isSel = (recipe.stock == stock && recipe.customLUTFilename == nil)
                                Button {
                                    var next = stock.defaultRecipe
                                    if stock == .sola400 { next.exposure = photo.autoEV }
                                    recipe = next
                                    Taptic.tick()
                                    rerenderPreview()
                                    saveCurrentRecipe()
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(LinearGradient(colors: stock.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                            .frame(width: 10, height: 10)
                                        Text(stock.displayName)
                                            .font(.system(size: 12, weight: .bold))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(isSel ? SolaTheme.kodakYellow : Color.white.opacity(0.08))
                                    .foregroundColor(isSel ? SolaTheme.inkDark : .white.opacity(0.85))
                                    .clipShape(Capsule())
                                }
                            }

                            ForEach(store.customLUTs) { lut in
                                let isSel = (recipe.customLUTFilename == lut.filename)
                                Button {
                                    if isSel {
                                        recipe.customLUTFilename = nil
                                    } else {
                                        recipe.customLUTFilename = lut.filename
                                        recipe.customLUTStackWithFilm = false
                                    }
                                    Taptic.tick()
                                    rerenderPreview()
                                    saveCurrentRecipe()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "cube.fill")
                                            .font(.system(size: 10))
                                        Text(lut.name)
                                            .font(.system(size: 12, weight: .bold))
                                        if isSel {
                                            Text(recipe.customLUTStackWithFilm ? "叠加" : "独立")
                                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                                .opacity(0.75)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(isSel ? SolaTheme.kodakYellow : Color.white.opacity(0.12))
                                    .foregroundColor(isSel ? SolaTheme.inkDark : .white)
                                    .clipShape(Capsule())
                                }
                                .contextMenu {
                                    Button(role: .destructive) {
                                        deleteCustomLUTInDetail(lut)
                                    } label: {
                                        Label("删除此 LUT", systemImage: "trash")
                                    }
                                }
                            }

                            Button {
                                Taptic.tap()
                                showLUTImporter = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "cube.transparent")
                                        .font(.system(size: 11))
                                    Text("+ 导入 LUT")
                                        .font(.system(size: 12, weight: .bold))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(SolaTheme.kodakYellow.opacity(0.22))
                                .foregroundColor(SolaTheme.kodakYellow)
                                .overlay(Capsule().stroke(SolaTheme.kodakYellow, lineWidth: 1))
                                .clipShape(Capsule())
                            }
                        }
                    }

                    if let fn = recipe.customLUTFilename,
                       let curLUT = store.customLUTs.first(where: { $0.filename == fn }) {
                        HStack(spacing: 8) {
                            Button {
                                recipe.customLUTStackWithFilm.toggle()
                                Taptic.tick()
                                rerenderPreview()
                                saveCurrentRecipe()
                            } label: {
                                Text(recipe.customLUTStackWithFilm ? "叠加胶片" : "独立 LUT")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(recipe.customLUTStackWithFilm ? Color.white.opacity(0.14) : SolaTheme.kodakYellow.opacity(0.24))
                                    .foregroundColor(recipe.customLUTStackWithFilm ? .white : SolaTheme.kodakYellow)
                                    .overlay(
                                        Capsule().stroke(recipe.customLUTStackWithFilm ? Color.white.opacity(0.22) : SolaTheme.kodakYellow, lineWidth: 1)
                                    )
                                    .clipShape(Capsule())
                            }

                            Slider(value: $recipe.customLUTIntensity, in: 0.0...1.0, onEditingChanged: { editing in
                                if !editing { saveCurrentRecipe() }
                            })
                            .tint(SolaTheme.kodakYellow)
                            .onChange(of: recipe.customLUTIntensity) { _ in
                                rerenderPreview()
                            }

                            Text("\(Int(round(recipe.customLUTIntensity * 100)))%")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(SolaTheme.kodakYellow)
                                .frame(width: 36, alignment: .trailing)

                            Button {
                                deleteCustomLUTInDetail(curLUT)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.38))
                                    .padding(6)
                                    .background(Color.white.opacity(0.08))
                                    .clipShape(Circle())
                            }
                        }
                    }

                    // 基础拨盘 / HSL 分色 双标签切换
                    HStack(spacing: 6) {
                        detailTabPill(title: "基础拨盘", idx: 0, showDot: false)
                        detailTabPill(title: "HSL 分色", idx: 1, showDot: !recipe.hsl.isNeutral)
                        Spacer()
                    }

                    if editTab == 0 {
                        MechanicalDialView(
                            recipe: $recipe,
                            selectedParam: $selectedParam,
                            onChanged: { rerenderPreview() },
                            onDragEnded: { saveCurrentRecipe() }
                        )
                    } else {
                        HSLEditorView(
                            hsl: $recipe.hsl,
                            onChanged: { rerenderPreview() },
                            onDragEnded: { saveCurrentRecipe() }
                        )
                    }

                    HStack {
                        Text("长按画面可随时对比原图")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.45))
                        Spacer()
                        Button(role: .destructive) {
                            store.deletePhoto(photo)
                            dismiss()
                        } label: {
                            Label("删除底片", systemImage: "trash")
                                .font(.system(size: 12))
                                .foregroundColor(.red.opacity(0.85))
                        }
                    }
                }
                .padding(16)
                .background(SolaTheme.gripSlate)
            }

            if let msg = toastMsg {
                VStack {
                    Text(msg)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(SolaTheme.inkDark)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(SolaTheme.kodakYellow)
                        .clipShape(Capsule())
                        .padding(.top, 56)
                    Spacer()
                }
            }
        }
        .fileImporter(
            isPresented: $showLUTImporter,
            allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .plainText],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                do {
                    let imported = try store.importCubeLUT(from: url)
                    recipe.customLUTFilename = imported.filename
                    recipe.customLUTIntensity = 0.85
                    recipe.customLUTStackWithFilm = false
                    Taptic.success()
                    rerenderPreview()
                    saveCurrentRecipe()
                    toastMsg = "已导入独立 LUT：\(imported.name)"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { toastMsg = nil }
                } catch {
                    toastMsg = "导入失败：\(error.localizedDescription)"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { toastMsg = nil }
                }
            }
        }
        .onAppear {
            previewImage = store.loadDevelopedImage(for: photo)
            DispatchQueue.global(qos: .userInitiated).async {
                guard let cg = store.loadOriginalCGImage(for: photo) else { return }
                let fastPreviewCG = MetalFilmEngine.shared.downsampleCGImage(cg, maxDimension: 1080)
                let faces = MetalFilmEngine.shared.detectFaceEllipses(in: fastPreviewCG)
                DispatchQueue.main.async {
                    self.originalCG = cg
                    self.previewCG = fastPreviewCG
                    self.cachedFaces = faces
                }
            }
        }
    }

    private func detailTabPill(title: String, idx: Int, showDot: Bool) -> some View {
        let isSel = (editTab == idx)
        return Button {
            editTab = idx
            Taptic.tick()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                if showDot {
                    Circle()
                        .fill(isSel ? SolaTheme.inkDark : SolaTheme.kodakYellow)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(isSel ? SolaTheme.kodakYellow : Color.white.opacity(0.08))
            .foregroundColor(isSel ? SolaTheme.inkDark : .white.opacity(0.75))
            .clipShape(Capsule())
        }
    }

    private func deleteCustomLUTInDetail(_ lut: CustomLUT) {
        if recipe.customLUTFilename == lut.filename {
            recipe.customLUTFilename = nil
        }
        store.deleteCustomLUT(lut)
        Taptic.tap()
        rerenderPreview()
        saveCurrentRecipe()
        toastMsg = "已删除 LUT：\(lut.name)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { toastMsg = nil }
    }

    private func rerenderPreview() {
        guard let cg = previewCG ?? originalCG else { return }
        let curRecipe = recipe
        let cmp = comparingOriginal
        let faces = cachedFaces
        renderCoordinator.schedule(
            previewCG: cg,
            recipe: curRecipe,
            compareOriginal: cmp,
            cachedFaces: faces
        ) { img in
            self.previewImage = img
        }
    }

    private func saveCurrentRecipe() {
        guard let cg = originalCG else { return }
        let curRecipe = recipe
        let faces = cachedFaces
        DispatchQueue.global(qos: .userInitiated).async {
            if let full = MetalFilmEngine.shared.renderStill(cgImage: cg, recipe: curRecipe, maxDimension: 3600, cachedFaces: faces) {
                DispatchQueue.main.async {
                    store.updateRedeveloped(photoID: photo.id, newRecipe: curRecipe, renderedImage: full)
                }
            }
        }
    }

    private func exportFullRes() {
        guard let cg = originalCG else { return }
        let curRecipe = recipe
        let faces = cachedFaces
        DispatchQueue.global(qos: .userInitiated).async {
            guard let full = MetalFilmEngine.shared.renderStill(cgImage: cg, recipe: curRecipe, maxDimension: 4096, cachedFaces: faces) else { return }
            store.saveToSystemPhotoLibrary(image: full) { ok in
                Taptic.success()
                toastMsg = ok ? "高清成片已保存到系统相册" : "请在设置中允许写入相册"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { toastMsg = nil }
            }
        }
    }
}
