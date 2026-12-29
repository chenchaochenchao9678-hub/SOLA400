import SwiftUI

struct MechanicalDialView: View {
    @Binding var recipe: FilmRecipe
    @Binding var selectedParam: DialParameter
    var onChanged: (() -> Void)?
    var onDragEnded: (() -> Void)?

    @State private var dragStartValue: Float?
    @State private var lastStepIndex: Int = Int.min

    private let tickSpacing: CGFloat = 10
    private let totalTicks = 81 // -40 .. +40

    var body: some View {
        VStack(spacing: 10) {
            // 参数切换胶囊栏
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(DialParameter.allCases) { param in
                        let isSel = (param == selectedParam)
                        Button {
                            selectedParam = param
                            Taptic.tap()
                        } label: {
                            HStack(spacing: 4) {
                                Text(param.title)
                                    .font(.system(size: 12, weight: isSel ? .semibold : .medium))
                                Text(param.shortFormatted(recipe.value(for: param)))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundColor(isSel ? SolaTheme.inkDark : SolaTheme.kodakYellow)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isSel ? SolaTheme.kodakYellow : Color.white.opacity(0.08))
                            .foregroundColor(isSel ? SolaTheme.inkDark : Color.white.opacity(0.85))
                            .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 2)
            }

            // 数值读数 + 复位
            HStack {
                Text("\(selectedParam.title) · \(selectedParam.englishTitle)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.55))
                Spacer()
                Text(selectedParam.formatted(recipe.value(for: selectedParam)))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(SolaTheme.kodakYellow)
                Button("归零") {
                    let def = recipe.stock.defaultRecipe.value(for: selectedParam)
                    recipe.setValue(def, for: selectedParam)
                    Taptic.tick()
                    onChanged?()
                    onDragEnded?()
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Color.white.opacity(0.6))
                .padding(.leading, 8)
            }

            // 机械横向滚轮刻度轨道
            GeometryReader { geo in
                let val = recipe.value(for: selectedParam)
                let ratio = CGFloat((val - selectedParam.minValue) / max(0.001, selectedParam.maxValue - selectedParam.minValue))
                let trackWidth = CGFloat(totalTicks - 1) * tickSpacing
                let offsetX = (geo.size.width * 0.5) - (ratio * trackWidth)

                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(SolaTheme.gripDarker)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.09), lineWidth: 1)
                        )

                    // 刻度线组
                    HStack(spacing: 0) {
                        ForEach(0..<totalTicks, id: \.self) { i in
                            let isZero = (i == totalTicks / 2)
                            let isMajor = (i % 5 == 0)
                            Rectangle()
                                .fill(isZero ? SolaTheme.kodakYellow : Color.white.opacity(isMajor ? 0.65 : 0.25))
                                .frame(width: isZero ? 2 : (isMajor ? 1.5 : 1), height: isZero ? 26 : (isMajor ? 20 : 12))
                                .frame(width: tickSpacing)
                        }
                    }
                    .offset(x: offsetX - (geo.size.width - trackWidth) * 0.5)

                    // 左右渐隐遮罩
                    HStack {
                        LinearGradient(colors: [SolaTheme.gripDarker, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 36)
                        Spacer()
                        LinearGradient(colors: [.clear, SolaTheme.gripDarker], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 36)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .allowsHitTesting(false)

                    // 中心红色/琥珀指示针
                    Capsule()
                        .fill(SolaTheme.kodakYellow)
                        .frame(width: 2.5, height: 32)
                        .shadow(color: SolaTheme.kodakYellow.opacity(0.65), radius: 4)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if dragStartValue == nil {
                                dragStartValue = recipe.value(for: selectedParam)
                                lastStepIndex = Int(round((dragStartValue ?? 0) / selectedParam.step))
                            }
                            let span = selectedParam.maxValue - selectedParam.minValue
                            let delta = Float(-value.translation.width / (trackWidth * 0.55)) * span
                            let raw = (dragStartValue ?? 0) + delta
                            let snapped = round(raw / selectedParam.step) * selectedParam.step
                            recipe.setValue(snapped, for: selectedParam)

                            let stepIdx = Int(round(recipe.value(for: selectedParam) / selectedParam.step))
                            if stepIdx != lastStepIndex {
                                lastStepIndex = stepIdx
                                Taptic.tick()
                                onChanged?()
                            }
                        }
                        .onEnded { _ in
                            dragStartValue = nil
                            onDragEnded?()
                        }
                )
                .onTapGesture(count: 2) {
                    let def = recipe.stock.defaultRecipe.value(for: selectedParam)
                    recipe.setValue(def, for: selectedParam)
                    Taptic.tick()
                    onChanged?()
                    onDragEnded?()
                }
            }
            .frame(height: 44)
        }
    }
}

/// 专业 8 通道 HSL 分色调节面板（红 / 橙 / 黄 / 绿 / 青 / 蓝 / 紫 / 粉 × 色相 / 饱和度 / 明度）
struct HSLEditorView: View {
    @Binding var hsl: HSLSettings
    var onChanged: (() -> Void)?
    var onDragEnded: (() -> Void)?

    @State private var selectedChannel: HSLChannel = .orange

    private var currentAdj: HSLAdjustment {
        hsl[selectedChannel]
    }

    private func binding(for keyPath: WritableKeyPath<HSLAdjustment, Float>) -> Binding<Float> {
        Binding<Float>(
            get: { hsl[selectedChannel][keyPath: keyPath] },
            set: { newVal in
                let rounded = round(newVal)
                var adj = hsl[selectedChannel]
                if adj[keyPath: keyPath] == rounded { return }
                adj[keyPath: keyPath] = rounded
                hsl[selectedChannel] = adj
                onChanged?()
            }
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            // 8 色通道圆点选择栏 + 重置按钮
            HStack(spacing: 6) {
                ForEach(HSLChannel.allCases) { ch in
                    let isSel = (ch == selectedChannel)
                    let isActive = !hsl[ch].isNeutral
                    Button {
                        selectedChannel = ch
                        Taptic.tick()
                    } label: {
                        VStack(spacing: 3) {
                            ZStack {
                                Circle()
                                    .fill(ch.swatchColor)
                                    .frame(width: 22, height: 22)
                                if isSel {
                                    Circle()
                                        .stroke(Color.white, lineWidth: 2)
                                        .frame(width: 28, height: 28)
                                }
                            }
                            .frame(width: 28, height: 28)

                            Circle()
                                .fill(isActive ? SolaTheme.kodakYellow : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            // 当前通道名称 + 复位
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(selectedChannel.swatchColor)
                        .frame(width: 8, height: 8)
                    Text("\(selectedChannel.title)色通道 · HSL")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.82))
                }
                Spacer()
                Button("重置该色") {
                    hsl.reset(channel: selectedChannel)
                    Taptic.tick()
                    onChanged?()
                    onDragEnded?()
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(0.65))

                if !hsl.isNeutral {
                    Button("全清") {
                        hsl.resetAll()
                        Taptic.tick()
                        onChanged?()
                        onDragEnded?()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(SolaTheme.kodakYellow)
                    .padding(.leading, 8)
                }
            }

            // 三条独立滑块：色相 H / 饱和度 S / 明度 L
            VStack(spacing: 6) {
                hslSliderRow(title: "色相 H", value: binding(for: \.hue), tint: selectedChannel.swatchColor)
                hslSliderRow(title: "饱和 S", value: binding(for: \.saturation), tint: selectedChannel.swatchColor)
                hslSliderRow(title: "明度 L", value: binding(for: \.luminance), tint: SolaTheme.kodakYellow)
            }
        }
    }

    private func hslSliderRow(title: String, value: Binding<Float>, tint: Color) -> some View {
        let iv = Int(round(value.wrappedValue))
        return HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white.opacity(0.72))
                .frame(width: 46, alignment: .leading)

            Slider(value: value, in: -100.0...100.0, step: 1.0, onEditingChanged: { editing in
                if !editing {
                    onDragEnded?()
                }
            })
            .tint(tint)

            Text(iv > 0 ? "+\(iv)" : "\(iv)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(iv == 0 ? .white.opacity(0.45) : SolaTheme.kodakYellow)
                .frame(width: 36, alignment: .trailing)
        }
    }
}
