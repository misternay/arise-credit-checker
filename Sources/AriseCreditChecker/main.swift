import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let dashboard = CreditDashboardModel()
    private var popoverController: PopoverController!
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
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
}

let app = NSApplication.shared
MainActor.assumeIsolated {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
