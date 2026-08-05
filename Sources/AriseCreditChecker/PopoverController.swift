import AppKit
import Combine
import SwiftUI

@MainActor
final class PopoverController: NSObject, NSPopoverDelegate {
    private let model: CreditDashboardModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var modelSubscription: AnyCancellable?
    private var keyMonitor: Any?

    init(model: CreditDashboardModel) {
        self.model = model
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()
        configurePopover()
        configureStatusItem()
        observeModel()
        installKeyboardShortcuts()
        updateStatusButton()
    }

    deinit {
        modelSubscription?.cancel()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 420, height: 720)
        popover.contentViewController = NSHostingController(
            rootView: CreditPopoverView(
                model: model,
                onAddAccount: { [weak self] in self?.presentAddAccount() },
                onEditAccount: { [weak self] account in self?.presentEditAccount(account) },
                onRemoveAccount: { [weak self] account in self?.confirmRemove(account) },
                onRefresh: { [weak self] in self?.model.refreshAll() },
                onSettings: { [weak self] in self?.showSettings() },
                onQuit: { NSApp.terminate(nil) }
            )
        )
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover)
        button.imagePosition = .imageLeading
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = AppConfiguration.appName
        button.setAccessibilityLabel(AppConfiguration.appName)
    }

    private func observeModel() {
        modelSubscription = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.updateStatusButton()
            }
        }
    }

    private func installKeyboardShortcuts() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  self.popover.isShown,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
                  let key = event.charactersIgnoringModifiers?.lowercased() else { return event }
            switch key {
            case "n":
                self.presentAddAccount()
                return nil
            case "r":
                self.model.refreshAll()
                return nil
            case "q":
                NSApp.terminate(nil)
                return nil
            default:
                return event
            }
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: AppConfiguration.appName)
        let totals = model.totals
        if let remaining = totals.remaining {
            button.title = "  \(fmtMoney(remaining))"
        } else if totals.isUncapped {
            button.title = totals.used > 0 ? "  \(fmtMoney(totals.used))" : "  Uncapped"
        } else if totals.errorCount > 0 {
            button.title = "  Error"
        } else {
            button.title = model.accounts.isEmpty ? "" : "  …"
        }
        button.setAccessibilityValue(statusAccessibilityValue())
    }

    private func statusAccessibilityValue() -> String {
        let totals = model.totals
        if model.accounts.isEmpty { return "No accounts configured" }
        if let remaining = totals.remaining {
            let percent = totals.percentage.map { String(format: "%.1f percent used", $0) } ?? ""
            return "\(fmtMoney(remaining)) remaining. \(percent)"
        }
        if totals.isUncapped {
            return totals.used > 0 ? "\(fmtMoney(totals.used)) spent. Credit is uncapped." : "Credit is uncapped"
        }
        return totals.errorCount > 0 ? "\(totals.errorCount) account errors" : "Loading credit data"
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func presentAddAccount() {
        let accountID = model.nextAccountID()
        AccountEditor.present(mode: .add) { [weak self] result in
            guard let self, let result else { return }
            self.model.addAccount(Account(id: accountID,
                                          name: result.name,
                                          baseURL: result.baseURL,
                                          apiKey: result.apiKey))
            Task { @MainActor [weak self] in self?.showPopover() }
        }
    }

    private func presentEditAccount(_ account: Account) {
        AccountEditor.present(mode: .edit(account)) { [weak self] result in
            guard let self, let result else { return }
            self.model.updateAccount(id: account.id,
                                    name: result.name,
                                    baseURL: result.baseURL,
                                    apiKey: result.apiKey)
            Task { @MainActor [weak self] in self?.showPopover() }
        }
    }

    private func confirmRemove(_ account: Account) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove “\(account.name)”?"
        alert.informativeText = "This cannot be undone."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.removeAccount(id: account.id)
    }

    private func showSettings() {
        let alert = NSAlert()
        alert.messageText = "Settings"
        alert.informativeText = "Refresh interval: 5 minutes\nQuota endpoint: \(AppConfiguration.endpoint)\nAccounts: \(model.accounts.count)"
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
