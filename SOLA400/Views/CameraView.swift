import SwiftUI
import UniformTypeIdentifiers

struct CameraView: View {
    @StateObject private var camera = CameraManager()
    @EnvironmentObject var store: DarkroomStore

    @StateObject private var bridge = LiveMetalBridge()
    @State private var recipe: FilmRecipe = FilmStock.sola400.defaultRecipe
    @State private var selectedParam: DialParameter = .exposure
    @State private var drawerTab: Int = 0 // 0 = 基础拨盘, 1 = HSL 分色
    @State private var showDialDrawer: Bool = false
    @State private var showLightTable: Bool = false
    @State private var showSettings: Bool = false
    @State private var showLUTImporter: Bool = false
    @State private var lutToast: String?
    @State private var showGrid: Bool = false
    @State private var autoMeteringOnCapture: Bool = true

    // Focus reticle state
    @State private var focusPoint: CGPoint?
    @State private var showFocusBox: Bool = false

    // C-41 Developing animation state
    @State private var devNegative: UIImage?
    @State private var devFinished: UIImage?
    @State private var devFrameCode: String = "01A"
    @State private var showDeveloping: Bool = false
    @State private var lightTablePulse: Bool = false
    @State private var shutterFlash: Bool = false

    var body: some View {
        ZStack {
            // 顶部米白机身底色 + 底部深灰握把底色（无缝覆盖安全区）
            VStack(spacing: 0) {
                SolaTheme.creamBg
                SolaTheme.gripSlate
                    .frame(height: 220)
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // 1. 顶部米白机身栏
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                // 2. 大圆角 4:3 实时 Metal 胶片取景框
                viewfinderSection
                    .padding(.horizontal, 14)

                // 3. 焦段胶囊栏 (13 / 26 / 35 / 52 + 前后摄翻转)
                focalLengthBar
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .padding(.bottom, 14)

                // 4. 底部磨砂深灰握把区 (状态条 + 观片台 / 快门 / 白平衡与闪光灯)
                bottomGripDeck
            }

            // 点击右上角三色环按钮展开：悬浮式机械拨盘 + 胶片卷切换抽屉
            if showDialDrawer {
                VStack {
                    Spacer()
                    dialDrawerOverlay
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .ignoresSafeArea(edges: .bottom)
            }

            // 按下快门后的 C-41 胶片冲印显影动画浮层
            if showDeveloping, let neg = devNegative {
                DevelopingFilmCard(
                    negativeImage: neg,
                    developedImage: devFinished,
                    frameCode: devFrameCode,
                    stockName: activeDisplayTitle,
                    speed: store.developSpeed
                ) {
                    showDeveloping = false
                    devNegative = nil
                    devFinished = nil
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) {
                        lightTablePulse = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        lightTablePulse = false
                    }
                }
                .zIndex(20)
            }
            // LUT 导入轻提示
            if let msg = lutToast {
                VStack {
                    Text(msg)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(SolaTheme.inkDark)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(SolaTheme.kodakYellow)
                        .clipShape(Capsule())
                        .shadow(radius: 8)
                        .padding(.top, 54)
                    Spacer()
                }
                .zIndex(30)
            }
        }
        .fileImporter(
            isPresented: $showLUTImporter,
            allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let imported = try store.importCubeLUT(from: url)
                    recipe.customLUTFilename = imported.filename
                    recipe.customLUTIntensity = 0.85
                    recipe.customLUTStackWithFilm = false
                    Taptic.success()
                    flashLUTToast("已导入独立 LUT：\(imported.name)")
                } catch {
                    flashLUTToast("导入失败：\(error.localizedDescription)")
                }
            case .failure(let err):
                flashLUTToast("导入取消：\(err.localizedDescription)")
            }
        }
        .onAppear {
            camera.onLiveFrame = { pb, isFront in
                bridge.updateFrame(pb, isFront: isFront)
            }
            camera.onPhotoCaptured = { shot in
                handleCapturedShot(shot)
            }
            camera.checkPermissionsAndStart()
        }
        .onDisappear {
            camera.stop()
        }
        .fullScreenCover(isPresented: $showLightTable) {
            LightTableView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            settingsSheet
        }
    }

    private var activeCustomLUT: CustomLUT? {
        guard let fn = recipe.customLUTFilename else { return nil }
        return store.customLUTs.first { $0.filename == fn }
    }

    private var activeDisplayTitle: String {
        if let lut = activeCustomLUT, !recipe.customLUTStackWithFilm {
            return lut.name
        }
        return recipe.stock.displayName
    }

    // MARK: - 顶部米白机身栏
    private var topBar: some View {
        HStack {
            HStack(spacing: 8) {
                Text(activeDisplayTitle)
                    .font(.system(size: 25, weight: .medium, design: .rounded))
                    .tracking(0.8)
                    .lineLimit(1)
                    .foregroundColor(SolaTheme.inkDark)
            }
            .onTapGesture {
                Taptic.tap()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                    showDialDrawer.toggle()
                }
            }

            Spacer()

            HStack(spacing: 18) {
                // RGB 三色圆环按钮（呼应胶片彩色暗房，点击拉出机械拨盘与胶片卷）
                Button {
                    Taptic.tap()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                        showDialDrawer.toggle()
                    }
                } label: {
                    RGBRingsIcon(active: showDialDrawer)
                        .frame(width: 28, height: 28)
                }

                // 设置按钮
                Button {
                    Taptic.tap()
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(SolaTheme.inkDark)
                }
            }
        }
    }

    // MARK: - 大圆角实时取景框
    private var viewfinderSection: some View {
        GeometryReader { geo in
            ZStack {
                if camera.isAuthorized {
                    MetalPreviewView(bridge: bridge, recipe: recipe) { normPt in
                        camera.focus(at: normPt)
                        focusPoint = CGPoint(x: normPt.x * geo.size.width, y: normPt.y * geo.size.height)
                        Taptic.tap()
                        withAnimation(.easeOut(duration: 0.15)) { showFocusBox = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                            withAnimation(.easeOut(duration: 0.25)) { showFocusBox = false }
                        }
                    }
                } else {
                    ZStack {
                        Color.black.opacity(0.85)
                        VStack(spacing: 10) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 32))
                                .foregroundColor(SolaTheme.kodakYellow)
                            Text("请在系统设置中允许相机权限")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                        }
                    }
                }

                // 可选九宫格构图辅助线
                if showGrid {
                    GridOverlay()
                        .stroke(Color.white.opacity(0.28), lineWidth: 0.6)
                        .allowsHitTesting(false)
                }

                // 点击对焦黄色小框
                if showFocusBox, let pt = focusPoint {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(SolaTheme.kodakYellow, lineWidth: 1.5)
                        .frame(width: 58, height: 58)
                        .position(pt)
                        .allowsHitTesting(false)
                }

                // 快门瞬间白闪反馈
                if shutterFlash {
                    Color.black.opacity(0.65)
                        .allowsHitTesting(false)
                }

                // 取景框底部悬浮状态胶囊（如「⚡ 闪光灯已开」）
                VStack {
                    Spacer()
                    if let banner = camera.flashSetting.bannerText {
                        HStack(spacing: 5) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(banner)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(SolaTheme.inkDark)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(SolaTheme.kodakYellow)
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                        .padding(.bottom, 14)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: Color.black.opacity(0.10), radius: 10, y: 4)
        }
        .aspectRatio(3.0 / 3.85, contentMode: .fit)
        .frame(maxHeight: .infinity)
    }

    // MARK: - 焦段胶囊条 (13 / 26 / 35 / 52 + 23mm 翻转)
    private var focalLengthBar: some View {
        HStack(spacing: 8) {
            ForEach(camera.availableFocalsMM, id: \.self) { mm in
                let isSelected = (!camera.isFrontCamera && camera.selectedFocalMM == mm)
                Button {
                    Taptic.tick()
                    if camera.isFrontCamera { camera.toggleCamera() }
                    camera.selectFocalLength(mm)
                } label: {
                    Text("\(mm)")
                        .font(.system(size: 16, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundColor(SolaTheme.inkDark)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(isSelected ? SolaTheme.kodakYellow : SolaTheme.creamSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            // 前后摄切换胶囊
            Button {
                Taptic.tap()
                camera.toggleCamera()
            } label: {
                VStack(spacing: 1) {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 13, weight: .medium))
                    Text("23 mm")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                }
                .foregroundColor(SolaTheme.inkDark)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(camera.isFrontCamera ? SolaTheme.kodakYellow : SolaTheme.creamSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    // MARK: - 底部深灰磨砂握把操控区
    private var bottomGripDeck: some View {
        VStack(spacing: 18) {
            // 第一行：镜头与格式状态 + 自动保存 + 定位 + RAW/12MP
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text(camera.lensSummary)
                        .foregroundColor(Color.white.opacity(0.82))
                    Text("·")
                        .foregroundColor(Color.white.opacity(0.4))
                    Text(camera.proRAWSupported && camera.preferProRAW ? "SOLA RAW" : "HEIF")
                        .foregroundColor(SolaTheme.kodakYellow)
                }
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

                Spacer()

                // 自动保存开关胶囊
                Button {
                    Taptic.tap()
                    store.autoSaveToPhotos.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.autoSaveToPhotos ? "camera.fill" : "camera")
                            .font(.system(size: 11))
                        Text("自动保存")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(store.autoSaveToPhotos ? SolaTheme.kodakYellow : Color.white.opacity(0.10))
                    .foregroundColor(store.autoSaveToPhotos ? SolaTheme.inkDark : Color.white.opacity(0.75))
                    .clipShape(Capsule())
                }

                // GPS 定位开关圆钮
                Button {
                    Taptic.tap()
                    camera.toggleLocation()
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 30, height: 30)
                        .background(camera.locationEnabled ? SolaTheme.kodakYellow : Color.white.opacity(0.10))
                        .foregroundColor(camera.locationEnabled ? SolaTheme.inkDark : Color.white.opacity(0.75))
                        .clipShape(Circle())
                }

                // ProRAW / 12MP 切换胶囊
                Button {
                    Taptic.tap()
                    camera.preferProRAW.toggle()
                } label: {
                    Text(camera.proRAWSupported && camera.preferProRAW ? "RAW" : "12MP")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.08))
                        .foregroundColor(Color.white.opacity(0.65))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            // 第二行：观片台入口 + 柯达黄机械快门 + 白平衡/闪光灯
            HStack(alignment: .center) {
                // 左下角：观片台缩略图
                Button {
                    Taptic.tap()
                    showLightTable = true
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            if let thumb = store.latestThumbnail {
                                Image(uiImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            } else {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.white.opacity(0.10))
                                    .frame(width: 56, height: 56)
                                    .overlay(
                                        Image(systemName: "photo.on.rectangle.angled")
                                            .font(.system(size: 20))
                                            .foregroundColor(Color.white.opacity(0.45))
                                    )
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(lightTablePulse ? SolaTheme.kodakYellow : Color.white.opacity(0.18), lineWidth: lightTablePulse ? 2.5 : 1)
                        )
                        .scaleEffect(lightTablePulse ? 1.12 : 1.0)

                        Text("观片台")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.80))
                    }
                }
                .frame(width: 82)

                Spacer()

                // 中央：经典大圆环柯达黄快门
                Button {
                    triggerShutter()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.92), lineWidth: 3)
                            .frame(width: 76, height: 76)

                        Circle()
                            .fill(SolaTheme.kodakYellow)
                            .frame(width: 64, height: 64)
                            .scaleEffect(camera.isCapturing ? 0.90 : 1.0)

                        if camera.flashSetting != .off {
                            Image(systemName: "bolt")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundColor(SolaTheme.inkDark)
                        }
                    }
                }
                .disabled(camera.isCapturing)

                Spacer()

                // 右侧：自动白平衡 + 闪光灯开关
                VStack(alignment: .leading, spacing: 14) {
                    Button {
                        Taptic.tap()
                        camera.toggleWhiteBalance()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "thermometer.medium")
                                .font(.system(size: 14))
                            Text(camera.isAutoWhiteBalance ? "自动白平衡" : "白平衡锁定")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(camera.isAutoWhiteBalance ? Color.white.opacity(0.88) : SolaTheme.kodakYellow)
                    }

                    Button {
                        Taptic.tap()
                        camera.flashSetting = camera.flashSetting.next()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: camera.flashSetting == .off ? "bolt.slash" : "bolt.fill")
                                .font(.system(size: 14))
                            Text(camera.flashSetting.label)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(camera.flashSetting == .off ? Color.white.opacity(0.70) : SolaTheme.kodakYellow)
                    }
                }
                .frame(width: 96, alignment: .leading)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .background(SolaTheme.gripSlate)
    }

    // MARK: - 悬浮单手机械拨盘抽屉（点击右上角三色环展开）
    private var dialDrawerOverlay: some View {
        VStack(spacing: 12) {
            // 顶部拖动手柄 + 导入 LUT + 关闭
            HStack {
                Text("暗房显影拨盘")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                Spacer()
                Button {
                    Taptic.tap()
                    showLUTImporter = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "cube.transparent")
                            .font(.system(size: 11, weight: .semibold))
                        Text("+ 导入 LUT")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(SolaTheme.kodakYellow)
                    .foregroundColor(SolaTheme.inkDark)
                    .clipShape(Capsule())
                }
                .padding(.trailing, 6)

                Button("重置") {
                    recipe = recipe.stock.defaultRecipe
                    Taptic.tap()
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color.white.opacity(0.65))
                .padding(.trailing, 8)

                Button {
                    Taptic.tap()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        showDialDrawer = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.white.opacity(0.6))
                }
            }

            // 5 套内置胶片卷 + 用户自定义 .cube LUT 列表
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FilmStock.allCases) { stock in
                        let isSel = (recipe.stock == stock && recipe.customLUTFilename == nil)
                        Button {
                            recipe = stock.defaultRecipe
                            Taptic.tick()
                        } label: {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(LinearGradient(colors: stock.swatchColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 12, height: 12)
                                Text(stock.displayName)
                                    .font(.system(size: 12, weight: .bold))
                                Text(stock.subtitle)
                                    .font(.system(size: 10))
                                    .opacity(0.75)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(isSel ? SolaTheme.kodakYellow.opacity(0.22) : Color.white.opacity(0.07))
                            .foregroundColor(isSel ? SolaTheme.kodakYellow : .white.opacity(0.85))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isSel ? SolaTheme.kodakYellow : Color.white.opacity(0.08), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    // 已导入的自定义 .cube LUT（默认独立纯 LUT 模式，长按可删除）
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
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "cube.fill")
                                    .font(.system(size: 10))
                                Text(lut.name)
                                    .font(.system(size: 12, weight: .bold))
                                    .lineLimit(1)
                                Text(isSel ? (recipe.customLUTStackWithFilm ? "叠加" : "独立") : "LUT")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .opacity(0.75)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(isSel ? SolaTheme.kodakYellow : Color.white.opacity(0.10))
                            .foregroundColor(isSel ? SolaTheme.inkDark : .white.opacity(0.9))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                deleteCustomLUTFromCamera(lut)
                            } label: {
                                Label("删除此 LUT", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            // 若当前启用了自定义 LUT，显示：独立/叠加切换 + 强度滑块 + 一键删除按钮
            if let curLUT = activeCustomLUT {
                HStack(spacing: 8) {
                    Button {
                        recipe.customLUTStackWithFilm.toggle()
                        Taptic.tick()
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

                    Slider(value: $recipe.customLUTIntensity, in: 0.0...1.0)
                        .tint(SolaTheme.kodakYellow)

                    Text("\(Int(round(recipe.customLUTIntensity * 100)))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(SolaTheme.kodakYellow)
                        .frame(width: 36, alignment: .trailing)

                    Button {
                        deleteCustomLUTFromCamera(curLUT)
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
                drawerTabPill(title: "基础拨盘", idx: 0, showDot: false)
                drawerTabPill(title: "HSL 分色", idx: 1, showDot: !recipe.hsl.isNeutral)
                Spacer()
            }

            if drawerTab == 0 {
                MechanicalDialView(recipe: $recipe, selectedParam: $selectedParam)
            } else {
                HSLEditorView(hsl: $recipe.hsl)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 34)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(SolaTheme.gripSlate.opacity(0.97))
                .shadow(color: .black.opacity(0.4), radius: 18, y: -4)
        )
    }

    // MARK: - 设置弹窗
    private var settingsSheet: some View {
        NavigationStack {
            List {
                Section("暗房显影引擎") {
                    Picker("冲印动画节奏", selection: $store.developSpeed) {
                        ForEach(DevelopRitualSpeed.allCases) { speed in
                            Text(speed.title).tag(speed)
                        }
                    }
                    Toggle("拍摄时启用暗房自动测光", isOn: $autoMeteringOnCapture)
                    Toggle("优先使用 Apple ProRAW 捕捉", isOn: $camera.preferProRAW)
                        .disabled(!camera.proRAWSupported)
                    Toggle("自动保存成片到系统相册", isOn: $store.autoSaveToPhotos)
                }
                Section("自定义 .cube 3D LUT") {
                    Button {
                        showSettings = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            showLUTImporter = true
                        }
                    } label: {
                        Label("从「文件」导入 .cube LUT", systemImage: "cube.transparent")
                    }
                    ForEach(store.customLUTs) { lut in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lut.name).font(.system(size: 14, weight: .medium))
                                Text("\(lut.gridSize)×\(lut.gridSize)×\(lut.gridSize) 3D LUT")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                if recipe.customLUTFilename == lut.filename {
                                    recipe.customLUTFilename = nil
                                }
                                store.deleteCustomLUT(lut)
                            } label: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                }
                Section("取景辅助") {
                    Toggle("九宫格构图辅助线", isOn: $showGrid)
                }
                Section("色彩引擎状态") {
                    HStack {
                        Text("33×33×33 实测 3D LUT")
                        Spacer()
                        Text(MetalFilmEngine.shared.hasLumiLut ? "已加载" : "未找到")
                            .foregroundColor(MetalFilmEngine.shared.hasLumiLut ? .green : .orange)
                    }
                    HStack {
                        Text("隐私模式")
                        Spacer()
                        Text("100% 本地离线")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("SOLA 400 设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showSettings = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - 快门拍摄与显影流程
    private func drawerTabPill(title: String, idx: Int, showDot: Bool) -> some View {
        let isSel = (drawerTab == idx)
        return Button {
            drawerTab = idx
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

    private func deleteCustomLUTFromCamera(_ lut: CustomLUT) {
        if recipe.customLUTFilename == lut.filename {
            recipe.customLUTFilename = nil
        }
        store.deleteCustomLUT(lut)
        Taptic.tap()
        flashLUTToast("已删除 LUT：\(lut.name)")
    }

    private func flashLUTToast(_ msg: String) {
        withAnimation { lutToast = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { lutToast = nil }
        }
    }

    private func triggerShutter() {
        Taptic.shutter()
        withAnimation(.easeIn(duration: 0.06)) { shutterFlash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeOut(duration: 0.14)) { shutterFlash = false }
        }
        camera.capturePhoto()
    }

    private func handleCapturedShot(_ shot: CapturedShot) {
        devFinished = nil
        store.developAndStore(
            originalCG: shot.originalCGImage,
            rawData: shot.rawData,
            isRAW: shot.isRAW,
            focalLengthMM: shot.focalLengthMM,
            baseRecipe: recipe,
            applyAutoMetering: autoMeteringOnCapture,
            location: shot.location,
            onNegativeReady: { negImg, code in
                self.devFrameCode = code
                self.devNegative = negImg
                self.showDeveloping = true
            },
            onFinished: { _, developed in
                self.devFinished = developed
            }
        )
    }
}

/// 顶部三色交叠圆环图标（复刻胶片彩色三原色标志）
struct RGBRingsIcon: View {
    var active: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color(red: 0.24, green: 0.56, blue: 0.42), lineWidth: 1.8)
                .frame(width: 13, height: 13)
                .offset(x: -4, y: 3)
            Circle()
                .stroke(Color(red: 0.25, green: 0.45, blue: 0.85), lineWidth: 1.8)
                .frame(width: 13, height: 13)
                .offset(x: 4, y: 3)
            Circle()
                .stroke(SolaTheme.inkDark, lineWidth: 1.8)
                .frame(width: 13, height: 13)
                .offset(x: 0, y: -4)
        }
        .padding(4)
        .background(active ? SolaTheme.kodakYellow.opacity(0.35) : Color.clear)
        .clipShape(Circle())
    }
}

struct GridOverlay: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for i in 1...2 {
            let x = rect.width * CGFloat(i) / 3.0
            p.move(to: CGPoint(x: x, y: 0))
            p.addLine(to: CGPoint(x: x, y: rect.height))
            let y = rect.height * CGFloat(i) / 3.0
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: rect.width, y: y))
        }
        return p
    }
}
