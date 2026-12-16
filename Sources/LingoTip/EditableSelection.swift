import AppKit
import ApplicationServices
import Carbon.HIToolbox

@MainActor
struct EditableSelection {
    private let text: String
    private let element: AXUIElement
    private let pid: pid_t
    private let range: CFRange
    private let originalValue: String?
    private let canPaste: Bool
    private let useDirectReplacement: Bool
    private let pasteFlags: CGEventFlags

    init?(text: String, element: AXUIElement, application: NSRunningApplication) {
        guard isTextField(element),
              let range = selectedRange(of: element), range.location >= 0, range.length > 0 else { return nil }
        let canReplace = isSettable(kAXSelectedTextAttribute, on: element)
        let canPaste = isSettable(kAXSelectedTextRangeAttribute, on: element) || isSettable(kAXValueAttribute, on: element)
        guard canReplace || canPaste else { return nil }

        self.text = text
        self.element = element
        pid = application.processIdentifier
        self.range = range
        self.canPaste = canPaste
        originalValue = attribute(kAXValueAttribute, of: element) as? String
        // Paste goes through the editor's normal input handlers.
        let clipboardApp = ClipboardSelection(bundleID: application.bundleIdentifier)
        let prefersPaste = application.bundleIdentifier == "com.tinyspeck.slackmacgap"
            || application.bundleIdentifier == "com.google.Chrome"
            || clipboardApp == .telegram || clipboardApp == .keynote
        useDirectReplacement = canReplace && !(prefersPaste && canPaste)
        // Keynote's Paste and Match Style adopts the destination text style.
        pasteFlags = clipboardApp == .keynote ? [.maskCommand, .maskAlternate, .maskShift] : .maskCommand
    }

    static func textFromFieldRange(in element: AXUIElement) -> String? {
        guard isTextField(element), let range = selectedRange(of: element),
              range.location >= 0, range.length > 0 else { return nil }
        let value = attribute(kAXValueAttribute, of: element) as? String
        return textInRange(range, of: element, value: value)
    }

    func replace(with translation: String) -> Task<Bool, Never>? {
        guard isCurrent() else { return nil }
        if useDirectReplacement {
            let status = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, translation as CFString)
            switch status {
            case .success:
                return Task { await confirmReplacement(with: translation) }
            case .attributeUnsupported, .notImplemented:
                break
            default:
                return nil
            }
        }
        return canPaste ? paste(translation) : nil
    }

    private func isCurrent() -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let focused = focusedElement(in: app, pid: pid).element
                ?? focusedElement(in: AXUIElementCreateSystemWide(), pid: pid).element,
              CFEqual(element, focused),
              let current = selectedRange(of: focused),
              current.location == range.location, current.length == range.length else { return false }
        let value = attribute(kAXValueAttribute, of: focused) as? String
        if let originalValue, value != originalValue { return false }

        let directText = attribute(kAXSelectedTextAttribute, of: focused) as? String
        let selectedText = directText.flatMap { $0.isEmpty ? nil : $0 }
            ?? textInRange(current, of: focused, value: value)
        guard let selectedText, selectedText.utf16.elementsEqual(text.utf16) else { return false }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    private func paste(_ text: String) -> Task<Bool, Never>? {
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .privateState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return nil }

        let pasteboard = NSPasteboard.general
        guard let previous = ClipboardSnapshot(pasteboard),
              isCurrent(), pasteboard.changeCount == previous.changeCount else { return nil }

        let claimedCount = pasteboard.clearContents()
        guard claimedCount == previous.changeCount + 1,
              pasteboard.changeCount == claimedCount else { return nil }
        guard pasteboard.setString(text, forType: .string), isCurrent(),
              pasteboard.changeCount == claimedCount else {
            _ = previous.restore(on: pasteboard, ifUnchangedSince: claimedCount)
            return nil
        }

        keyDown.flags = pasteFlags
        keyUp.flags = pasteFlags
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)
        return Task { @MainActor in
            defer { _ = previous.restore(on: pasteboard, ifUnchangedSince: claimedCount) }
            return await confirmReplacement(with: text)
        }
    }

    private func confirmReplacement(with translation: String) async -> Bool {
        let originalRange = NSRange(location: range.location, length: range.length)
        let expected = originalValue.flatMap { value -> String? in
            let value = value as NSString
            guard originalRange.location <= value.length, originalRange.length <= value.length - originalRange.location,
                  value.substring(with: originalRange) == text else { return nil }
            return value.replacingCharacters(in: originalRange, with: translation)
        }
        let translatedRange = CFRange(location: range.location, length: translation.utf16.count)
        let deadline = DispatchTime.now() + .milliseconds(750)
        repeat {
            try? await Task.sleep(nanoseconds: 40_000_000)
            if let expected, attribute(kAXValueAttribute, of: element) as? String == expected { return true }
            if textInRange(translatedRange, of: element, value: nil) == translation,
               let selection = selectedRange(of: element),
               selection.location == translatedRange.location + translatedRange.length,
               selection.length == 0 { return true }
        } while DispatchTime.now() < deadline
        return false
    }
}

private func isTextField(_ element: AXUIElement) -> Bool {
    guard let role = attribute(kAXRoleAttribute, of: element) as? String,
          role == kAXTextFieldRole || role == kAXTextAreaRole || role == kAXComboBoxRole else { return false }
    return attribute(kAXSubroleAttribute, of: element) as? String != kAXSecureTextFieldSubrole
        && attribute(kAXEnabledAttribute, of: element) as? Bool != false
}

private func textInRange(_ range: CFRange, of element: AXUIElement, value: String?) -> String? {
    if let value, range.location <= value.utf16.count, range.length <= value.utf16.count - range.location,
       let bounds = Range(NSRange(location: range.location, length: range.length), in: value) {
        return String(value[bounds])
    }

    var range = range
    guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
    var result: CFTypeRef?
    let status = AXUIElementCopyParameterizedAttributeValue(
        element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &result
    )
    guard status == .success else { return nil }
    return result as? String
}

private func selectedRange(of element: AXUIElement) -> CFRange? {
    if let ranges = attribute(kAXSelectedTextRangesAttribute, of: element) as? [Any], ranges.count > 1 {
        return nil
    }
    guard let value = attribute(kAXSelectedTextRangeAttribute, of: element),
          CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    var range = CFRange()
    guard AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
    return range
}

private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

private func isSettable(_ name: String, on element: AXUIElement) -> Bool {
    var settable = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success && settable.boolValue
}
