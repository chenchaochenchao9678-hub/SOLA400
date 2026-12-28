import SwiftUI
import UIKit

enum SolaTheme {
    // 复古年轻米白机身 + 磨砂深灰握把 + 柯达暖黄高亮
    static let creamBg      = Color(red: 0.933, green: 0.906, blue: 0.843) // #EEE7D7
    static let creamSurface = Color(red: 0.890, green: 0.859, blue: 0.788) // #E3DBC9
    static let inkDark      = Color(red: 0.212, green: 0.200, blue: 0.235) // #36333C
    static let inkMuted     = Color(red: 0.455, green: 0.435, blue: 0.415)
    static let gripSlate    = Color(red: 0.247, green: 0.243, blue: 0.286) // #3F3E49
    static let gripDarker   = Color(red: 0.184, green: 0.180, blue: 0.216)
    static let kodakYellow  = Color(red: 0.976, green: 0.729, blue: 0.118) // #F9BA1E
    static let filmAmber    = Color(red: 0.878, green: 0.494, blue: 0.224)
    static let redNeedle    = Color(red: 0.910, green: 0.365, blue: 0.247)
}

enum Taptic {
    private static let selection = UISelectionFeedbackGenerator()
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notify = UINotificationFeedbackGenerator()

    static func tick() {
        selection.selectionChanged()
        selection.prepare()
    }

    static func tap() {
        light.impactOccurred(intensity: 0.75)
    }

    static func shutter() {
        rigid.impactOccurred(intensity: 0.95)
    }

    static func success() {
        notify.notificationOccurred(.success)
    }
}
