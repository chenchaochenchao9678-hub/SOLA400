import SwiftUI

/// C-41 胶片冲印显影动画：橙棕反色负片 -> 暖金化学显影波扫过转成彩色成片 -> 轻盈落入左下角观片台
struct DevelopingFilmCard: View {
    let negativeImage: UIImage
    let developedImage: UIImage?
    let frameCode: String
    let stockName: String
    let onComplete: () -> Void

    @State private var revealProgress: CGFloat = 0.0
    @State private var dropToLightTable: Bool = false
    @State private var appeared: Bool = false
    @State private var hasTriggeredDrop: Bool = false

    var body: some View {
        VStack(spacing: 10) {
            // 35mm 带齿孔底片框
            VStack(spacing: 0) {
                sprocketRow(top: true)

                GeometryReader { geo in
                    ZStack {
                        // 底层：橙棕 C-41 反色负片
                        Image(uiImage: negativeImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()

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
                                            .frame(height: geo.size.height * revealProgress)
                                        Spacer(minLength: 0)
                                    }
                                )
                        }

                        // 化学显影暖金光波扫过线
                        if revealProgress > 0.02 && revealProgress < 0.98 {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [.clear, SolaTheme.kodakYellow.opacity(0.95), .white, SolaTheme.kodakYellow.opacity(0.8), .clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: 18)
                                .blur(radius: 3)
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
                            .stroke(SolaTheme.kodakYellow.opacity(0.45), lineWidth: 1)
                    )
            )
            .shadow(color: Color.black.opacity(0.45), radius: 22, y: 12)
            .frame(maxWidth: 270)

            if !dropToLightTable {
                HStack(spacing: 6) {
                    Circle()
                        .fill(SolaTheme.kodakYellow)
                        .frame(width: 6, height: 6)
                    Text(developedImage == nil ? "负片显影中 · \(frameCode)" : "显影完成 · \(frameCode)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.72))
                .clipShape(Capsule())
                .transition(.opacity)
            }
        }
        .scaleEffect(dropToLightTable ? 0.16 : (appeared ? 1.0 : 0.86))
        .offset(x: dropToLightTable ? -135 : 0, y: dropToLightTable ? 290 : 0)
        .opacity(dropToLightTable ? 0.0 : (appeared ? 1.0 : 0.0))
        .onAppear {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                appeared = true
            }
            if developedImage != nil {
                runDevelopWave()
            }
        }
        .onChange(of: developedImage != nil) { ready in
            if ready {
                runDevelopWave()
            }
        }
    }

    private func runDevelopWave() {
        guard !hasTriggeredDrop else { return }
        hasTriggeredDrop = true
        withAnimation(.easeInOut(duration: 0.72)) {
            revealProgress = 1.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.88) {
            Taptic.tap()
            withAnimation(.spring(response: 0.46, dampingFraction: 0.82)) {
                dropToLightTable = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.46) {
                onComplete()
            }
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
