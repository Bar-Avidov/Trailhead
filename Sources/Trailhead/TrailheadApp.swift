import SwiftUI
import AppKit

@main
struct TrailheadApp: App {
    @StateObject private var store = Store()

    init() {
        // Keep map tiles on disk so areas you've looked at load fast (and offline).
        URLCache.shared = URLCache(memoryCapacity: 64 << 20, diskCapacity: 1 << 30)
        // Built without Xcode, so tell macOS this is a normal windowed app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Trailhead") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1000, minHeight: 640)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .defaultSize(width: 1300, height: 820)
    }
}
