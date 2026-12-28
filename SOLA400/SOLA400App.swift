import SwiftUI

@main
struct SOLA400App: App {
    @StateObject private var store = DarkroomStore()

    var body: some Scene {
        WindowGroup {
            CameraView()
                .environmentObject(store)
                .preferredColorScheme(.light)
        }
    }
}
