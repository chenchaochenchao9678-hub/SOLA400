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
