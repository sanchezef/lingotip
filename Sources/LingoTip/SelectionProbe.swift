import AppKit
import ApplicationServices

func runSelectionProbe() -> Int32 {
    let reader = SelectionReader()
    return runControlTHotKey(
        activationPolicy: .prohibited,
        actionDescription: "read the selection"
    ) {
        Task { @MainActor in
            reader.request { appName, result in
                let prefix = appName.map { "[\($0)] " } ?? ""
                switch result {
                case .text(let text, via: .accessibility, replace: _):
                    writeProbeLine("\(prefix)Selection: \(String(reflecting: text))")
                case .text(let text, via: .clipboard, replace: _):
                    writeProbeLine("\(prefix)Selection via ⌘C: \(String(reflecting: text))")
                case .unavailable(let message):
                    writeProbeLine(prefix + message)
                }
            }
        }
    }
}

enum SelectionResult {
    typealias Replace = @MainActor (String) async -> Bool

    enum Source {
        case accessibility
        case clipboard
    }

    case text(String, via: Source, replace: Replace? = nil)
    case unavailable(String)
}

final class SelectionReader {
    private let systemAccessibility = AXUIElementCreateSystemWide()
    private var pending: (application: NSRunningApplication?, complete: (String?, SelectionResult) -> Void)?
    private var reading = false
    private var pendingReplacement: Task<Bool, Never>?

    init() {
        AXUIElementSetMessagingTimeout(systemAccessibility, 0.5)
    }

    @MainActor
    func request(_ complete: @escaping (String?, SelectionResult) -> Void) {
        pending = (NSWorkspace.shared.frontmostApplication, complete)
        guard !reading else { return }
        reading = true
        Task { @MainActor in
            // Let any copy already in progress finish and restore the clipboard before starting another read.
            while let next = pending {
                pending = nil
                // A fallback copy must wait until an earlier paste restores the clipboard.
                _ = await pendingReplacement?.value
                guard pending == nil else { continue }
                let result = await read(from: next.application)
                if pending == nil {
                    next.complete(next.application?.localizedName ?? next.application?.bundleIdentifier, result)
                }
            }
            reading = false
        }
    }

    @MainActor
    private func read(from application: NSRunningApplication?) async -> SelectionResult {
        guard AXIsProcessTrusted() else {
            return .unavailable("Grant LingoTip Accessibility permission to read the selection.")
        }
        guard let application else {
            return .unavailable("macOS did not report an active app.")
        }

        let pid = application.processIdentifier
        let applicationElement = AXUIElementCreateApplication(pid)
        for attempt in 0...1 {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                return .unavailable("The active app changed. Press Control+T to try again.")
            }
            let appFocus = focusedElement(in: applicationElement, pid: pid)
            if let element = appFocus.element {
                return await readSelection(from: element, in: application)
            }
            let systemFocus = focusedElement(in: systemAccessibility, pid: pid)
            if let element = systemFocus.element {
                return await readSelection(from: element, in: application)
            }
            if attempt == 0 && (appFocus.status == .noValue || systemFocus.status == .noValue) {
                prepareAccessibility(in: applicationElement, bundleID: application.bundleIdentifier)
                // A web renderer can publish its accessibility tree after the request returns.
                try? await Task.sleep(nanoseconds: 400_000_000)
                if pending != nil { return .unavailable("A newer request replaced this one.") }
                continue
            }
            if let clipboard = ClipboardSelection(bundleID: application.bundleIdentifier) {
                return await clipboard.read(from: pid)
            }
            return .unavailable("The focused element is unavailable (app AX \(appFocus.status.rawValue), system AX \(systemFocus.status.rawValue)).")
        }
        return .unavailable("Could not read the selection.")
    }

    @MainActor
    private func readSelection(from element: AXUIElement, in application: NSRunningApplication) async -> SelectionResult {
        var selectedValue: CFTypeRef?
        let selectionStatus = AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedValue)
        let pid = application.processIdentifier
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            return .unavailable("The active app changed. Press Control+T to try again.")
        }

        if selectionStatus == .success, let text = selectedValue as? String, !text.isEmpty {
            return .text(text, via: .accessibility, replace: replacement(for: text, in: element, application: application))
        }
        if let clipboard = ClipboardSelection(bundleID: application.bundleIdentifier) {
            if clipboard == .telegram, let text = EditableSelection.textFromFieldRange(in: element), !text.isEmpty {
                return .text(text, via: .accessibility, replace: replacement(for: text, in: element, application: application))
            }
            return await clipboard.read(from: pid)
        }
        switch selectionStatus {
        case .success where !(selectedValue is String):
            return .unavailable("Accessibility returned the selection in an unexpected format.")
        case .success, .noValue:
            return .unavailable("No text selected.")
        case .attributeUnsupported, .notImplemented:
            return .unavailable("The focused element does not expose selected text through Accessibility.")
        default:
            return .unavailable("Could not read the selection (AX \(selectionStatus.rawValue)).")
        }
    }

    @MainActor
    private func replacement(for text: String, in element: AXUIElement, application: NSRunningApplication) -> SelectionResult.Replace? {
        guard let selection = EditableSelection(text: text, element: element, application: application) else { return nil }
        return { [weak self] translation in
            guard let self, let task = selection.replace(with: translation) else { return false }
            self.pendingReplacement = task
            return await task.value
        }
    }
}

func focusedElement(in root: AXUIElement, pid: pid_t) -> (element: AXUIElement?, status: AXError) {
    var value: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &value)
    guard status == .success else { return (nil, status) }
    guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return (nil, .invalidUIElement) }

    let element = value as! AXUIElement
    var owner: pid_t = 0
    guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return (nil, .invalidUIElement) }
    return (element, .success)
}

private func prepareAccessibility(in root: AXUIElement, bundleID: String?) {
    if ClipboardSelection(bundleID: bundleID) == .vsCode || bundleID == "com.tinyspeck.slackmacgap" {
        // Electron exposes its renderer tree to assistive clients through this attribute.
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    } else {
        // Chromium can activate its on-demand accessibility support when the app role is read.
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(root, kAXRoleAttribute as CFString, &role)
    }
}
