import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let dashboard = CreditDashboardModel()
    private var popoverController: PopoverController!
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        popoverController = PopoverController(model: dashboard)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            self?.dashboard.refreshAll()
        }
        timer = Timer.scheduledTimer(withTimeInterval: AppConfiguration.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dashboard.refreshAll()
            }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    /// An `.accessory` app has no visible menu bar, but AppKit still routes
    /// ⌘X / ⌘C / ⌘V / ⌘A / ⌘Z through `NSApp.mainMenu`. Without these items
    /// the shortcuts never reach the text fields in the Add/Edit window and
    /// paste only works from the right-click menu.
    private func installMainMenu() {
        let mainMenu = NSMenu()

        // AppKit treats the first top-level item as the application menu.
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = NSMenu(title: AppConfiguration.appName)
        mainMenu.addItem(appMenuItem)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let editMenuItem = NSMenuItem()
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}

let app = NSApplication.shared
MainActor.assumeIsolated {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
