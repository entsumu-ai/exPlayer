import SwiftUI

@main
struct exPlayerApp: App {
    @StateObject private var library = LibraryManager()
    @StateObject private var player = AudioPlayerManager()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(player)
                .onAppear {
                    player.attachLibrary(library)
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        library.reloadAllTracks()
                    }
                }
        }
    }
}
