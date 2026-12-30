import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct MP4MergerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var viewModel = MergerViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
        .defaultSize(width: 820, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Tambah Video...") {
                    viewModel.openFilePicker()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(viewModel.isMerging)

                Divider()

                Button("Gabungkan Video...") {
                    viewModel.startMerge()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!viewModel.canMerge)
            }
        }
    }
}
