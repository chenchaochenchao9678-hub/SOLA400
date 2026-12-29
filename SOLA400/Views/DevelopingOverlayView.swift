import SwiftUI

/// C-41 胶片冲印显影动画：橙棕反色负片浸润 -> 暖金化学显影波缓缓扫过转成彩色成片 -> 成片停留欣赏 -> 轻盈落入观片台
struct DevelopingFilmCard: View {
    let negativeImage: UIImage
    let developedImage: UIImage?
    let frameCode: String
    let stockName: String
    let speed: DevelopRitualSpeed
    let onComplete: () -> Void

    @State private var revealProgress: CGFloat = 0.0
    @State private var dropToLightTable: Bool = false
    @State private var appeared: Bool = false
    @State private var hasTriggeredWave: Bool = false
    @State private var hasCompleted: Bool = false
    @State private var safelightPulse: Bool = false
    @State private var stageText: String = "显影液浸润中"

    var body: some View {
        VStack(spacing: 10) {
            // 35mm 带齿孔底片框
            VStack(spacing: 0) {
                sprocketRow(top: true)

                GeometryReader { geo in
                    ZStack {
                        // 底层：橙棕 C-41 反色负片 + 轻微暗房安全灯呼吸感
                        Image(uiImage: negativeImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .overlay(
                                Color(red: 0.95, green: 0.45, blue: 0.10)
                                    .opacity(safelightPulse ? 0.14 : 0.04)
                                    .blendMode(.screen)
                            )

                        // 上层：显影完成的彩色正片，随暖金光波自上而下显现
                        if let dev = developedImage {
                            Image(uiImage: dev)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .mask(
                                    VStack(spacing: 0) {
                                        Rectangle()
                                            .frame(height: max(0, geo.size.height * revealProgress))
                                        Spacer(minLength: 0)
                                    }
                                )
                        }

                        // 化学显影暖金光波扫过线
                        if revealProgress > 0.01 && revealProgress < 0.99 {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            SolaTheme.kodakYellow.opacity(0.65),
                                            .white.opacity(0.95),
                                            SolaTheme.kodakYellow.opacity(0.95),
                                            .clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: 24)
                                .blur(radius: 3.5)
                                .offset(y: (revealProgress - 0.5) * geo.size.height)
                        }
                    }
                }
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(.horizontal, 8)

                sprocketRow(top: false)
            }
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(red: 0.45, green: 0.22, blue: 0.09))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(SolaTheme.kodakYellow.opacity(0.55), lineWidth: 1.2)
                    )
            )
            .shadow(color: Color.black.opacity(0.48), radius: 24, y: 12)
            .frame(maxWidth: 282)

            if !dropToLightTable {
                HStack(spacing: 6) {
                    Circle()
                        .fill(SolaTheme.kodakYellow)
                        .frame(width: 6, height: 6)
                        .opacity(safelightPulse ? 1.0 : 0.4)
                    Text("\(stageText) · \(frameCode)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                    Text("· 轻点跳过")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundColor(.white.opacity(0.55))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.75))
                .clipShape(Capsule())
                .transition(.opacity)
            }
        }
        .scaleEffect(dropToLightTable ? 0.16 : (appeared ? 1.0 : 0.84))
        .offset(x: dropToLightTable ? -135 : 0, y: dropToLightTable ? 290 : 0)
        .opacity(dropToLightTable ? 0.0 : (appeared ? 1.0 : 0.0))
        .contentShape(Rectangle())
        .onTapGesture {
            skipImmediately()
        }
        .onAppear {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                appeared = true
            }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                safelightPulse = true
            }
            if developedImage != nil {
                scheduleDevelopRitual()
            }
        }
        .onChange(of: developedImage != nil) { ready in
            if ready {
                scheduleDevelopRitual()
            }
        }
    }

    private func scheduleDevelopRitual() {
        guard !hasTriggeredWave else { return }
        hasTriggeredWave = true

        let holdNeg = speed.negativeHoldSeconds
        let waveDur = speed.waveDurationSeconds
        let holdDone = speed.finishHoldSeconds

        // 阶段 1：停留欣赏 C-41 橙棕反色负片
        stageText = "显影液浸润中"

        // 阶段 2：暖金显影波缓缓自上而下扫过，显出彩色正片
        DispatchQueue.main.asyncAfter(deadline: .now() + holdNeg) {
            guard !hasCompleted && !dropToLightTable else { return }
            stageText = "C-41 显影中"
            Taptic.tick()
            withAnimation(.easeInOut(duration: waveDur)) {
                revealProgress = 1.0
            }
        }

        // 阶段 3：显影完成短暂停留欣赏
        DispatchQueue.main.asyncAfter(deadline: .now() + holdNeg + waveDur) {
            guard !hasCompleted && !dropToLightTable else { return }
            stageText = "定影完成"
            Taptic.tap()
        }

        // 阶段 4：轻盈滑入左下角观片台
        DispatchQueue.main.asyncAfter(deadline: .now() + holdNeg + waveDur + holdDone) {
            glideToLightTable()
        }
    }

    private func skipImmediately() {
        guard !hasCompleted else { return }
        if developedImage != nil {
            revealProgress = 1.0
        }
        glideToLightTable()
    }

    private func glideToLightTable() {
        guard !hasCompleted && !dropToLightTable else { return }
        withAnimation(.spring(response: 0.50, dampingFraction: 0.82)) {
            dropToLightTable = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.50) {
            guard !hasCompleted else { return }
            hasCompleted = true
            onComplete()
        }
    }

    private func sprocketRow(top: Bool) -> some View {
        HStack {
            if top {
                Text("\(stockName)  ▶ \(frameCode)")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(SolaTheme.kodakYellow.opacity(0.92))
                    .padding(.leading, 10)
            }
            Spacer()
            HStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.black.opacity(0.72))
                        .frame(width: 14, height: 9)
                }
            }
            Spacer()
        }
        .padding(.vertical, 5)
    }
}
