import AppKit
import SwiftUI
import TalklessCore

@MainActor
final class TalklessAppDelegate: NSObject, NSApplicationDelegate {
    var openMainWindowAction: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindowAction?()
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async {
                if let win = NSApp.windows.first(where: { !($0 is NSPanel) && $0.canBecomeKey }) {
                    win.makeKeyAndOrderFront(nil)
                }
            }
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Mantener Talkless activa en segundo plano para el atajo global y la barra de menú
        false
    }
}

@main
struct TalklessApp: App {
    @NSApplicationDelegateAdaptor(TalklessAppDelegate.self) private var appDelegate
    @StateObject private var controller = AppController()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Talkless", id: "main") {
            MainWindowView(controller: controller)
                .onAppear {
                    appDelegate.openMainWindowAction = {
                        openWindow(id: "main")
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 1040, height: 700)

        MenuBarExtra {
            Text("\(AppInfo.name) • \(controller.state.statusLabel)")
                .font(.headline)

            Divider()

            Button(
                controller.state == .recording
                    ? "Detener dictado (\(controller.settings.hotkey.displayLabel))"
                    : "Iniciar dictado (\(controller.settings.hotkey.displayLabel))"
            ) {
                controller.toggleDictation()
            }

            Button("Abrir Talkless") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            if !controller.lastTranscript.isEmpty {
                Divider()
                Button("Copiar última transcripción") {
                    if let first = controller.history.first {
                        controller.copyRecord(first)
                    }
                }
            }

            Divider()

            Text(AppInfo.fullCredit)
                .font(.caption)

            Button("Salir de Talkless") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        } label: {
            Image(systemName: controller.state == .recording ? "waveform.circle.fill" : "waveform")
        }
    }
}
