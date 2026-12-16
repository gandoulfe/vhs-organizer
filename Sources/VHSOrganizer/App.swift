import AppKit
import SwiftUI

@main
struct VHSOrganizerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var library = Library()

    var body: some Scene {
        WindowGroup("VHS Organizer") {
            ContentView()
                .environmentObject(library)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Ajouter des vidéos ou un dossier…") { library.addWithPanel() }
                    .keyboardShortcut("o")
            }
            AideCommands()
        }

        Window("Aide — VHS Organizer", id: "aide") {
            AboutView()
        }
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
