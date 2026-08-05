import AppKit
import Foundation

final class AccountEditor: NSObject, NSWindowDelegate {
    enum Mode {
        case add
        case edit(Account)
    }

    struct Result {
        let name: String
        let baseURL: String
        let apiKey: String
    }

    private let window: NSWindow
    private let nameField = NSTextField()
    private let urlField = NSTextField()
    private let keyField = NSSecureTextField()
    private let mode: Mode
    private let completion: (Result?) -> Void
    private static var associationKey: UInt8 = 0

    private init(mode: Mode, completion: @escaping (Result?) -> Void) {
        self.mode = mode
        self.completion = completion
        self.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 200),
                               styleMask: [.titled, .closable],
                               backing: .buffered,
                               defer: false)
        super.init()
        window.center()
        window.delegate = self
        build()
    }

    static func present(mode: Mode, completion: @escaping (Result?) -> Void) {
        let editor = AccountEditor(mode: mode, completion: completion)
        editor.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        objc_setAssociatedObject(editor.window,
                                 &associationKey,
                                 editor,
                                 .OBJC_ASSOCIATION_RETAIN)
    }

    private func build() {
        let content = NSView(frame: window.contentView!.bounds)
        content.autoresizingMask = [.width, .height]
        window.contentView = content

        let initialValues: (name: String, url: String, placeholder: String, title: String) = {
            switch mode {
            case .add:
                return ("", AppConfiguration.defaultBaseURL, "sk-bf-…", "Add account")
            case .edit(let account):
                return (account.name, account.baseURL, "leave blank to keep current", "Edit account")
            }
        }()

        window.title = initialValues.title
        nameField.stringValue = initialValues.name
        nameField.placeholderString = "Work, Personal, Staging…"
        urlField.stringValue = initialValues.url
        urlField.placeholderString = "https://…"
        keyField.placeholderString = initialValues.placeholder

        let stack = NSStackView(views: [
            labeledRow("Name", nameField),
            labeledRow("Gateway URL", urlField),
            labeledRow("Virtual key", keyField),
        ])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        let buttons = NSStackView(views: [saveButton(), cancelButton()])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(buttons)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            buttons.topAnchor.constraint(greaterThanOrEqualTo: stack.bottomAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
    }

    private func labeledRow(_ label: String, _ field: NSControl) -> NSView {
        let labelField = NSTextField(labelWithString: label)
        labelField.font = .systemFont(ofSize: 11, weight: .medium)
        labelField.textColor = .secondaryLabelColor
        field.translatesAutoresizingMaskIntoConstraints = false
        let row = NSStackView(views: [labelField, field])
        row.orientation = .horizontal
        row.spacing = 12
        field.widthAnchor.constraint(equalToConstant: 280).isActive = true
        return row
    }

    private func saveButton() -> NSButton {
        let button = NSButton(title: "Save", target: self, action: #selector(save))
        button.keyEquivalent = "\r"
        button.bezelStyle = .rounded
        return button
    }

    private func cancelButton() -> NSButton {
        let button = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        button.keyEquivalent = "\u{1b}"
        button.bezelStyle = .rounded
        return button
    }

    @objc private func save() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        let url = urlField.stringValue.trimmingCharacters(in: .whitespaces)
        let key = keyField.stringValue
        let finalName = name.isEmpty ? "Account" : name
        let finalURL = url.isEmpty ? AppConfiguration.defaultBaseURL : url
        if case .add = mode, key.trimmingCharacters(in: .whitespaces).isEmpty {
            flash(keyField)
            return
        }
        finish(Result(name: finalName, baseURL: finalURL, apiKey: key))
    }

    @objc private func cancel() {
        finish(nil)
    }

    private func finish(_ result: Result?) {
        completion(result)
        window.close()
        objc_setAssociatedObject(window, &AccountEditor.associationKey, nil, .OBJC_ASSOCIATION_RETAIN)
    }

    private func flash(_ field: NSTextField) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            field.animator().backgroundColor = NSColor(calibratedRed: 1, green: 0.4, blue: 0.4, alpha: 0.4)
        } completionHandler: {
            field.backgroundColor = NSColor.textBackgroundColor
        }
    }

    func windowWillClose(_ notification: Notification) {
        objc_setAssociatedObject(window, &AccountEditor.associationKey, nil, .OBJC_ASSOCIATION_RETAIN)
    }
}
