import AppKit
import Carbon.HIToolbox
import CoreGraphics

enum ClipboardSelection {
    case vsCode
    case telegram
    case keynote

    init?(bundleID: String?) {
        switch bundleID {
        case "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders":
            self = .vsCode
        case "ru.keepcoder.Telegram", "org.telegram.desktop", "com.tdesktop.Telegram":
            self = .telegram
        case "com.apple.iWork.Keynote", "com.apple.Keynote":
            self = .keynote
        default:
            return nil
        }
    }

    @MainActor
    func read(from pid: pid_t) async -> SelectionResult {
        guard CGPreflightPostEventAccess() else {
            return .unavailable("macOS blocked LingoTip from sending ⌘C. Check Accessibility permission.")
        }
        guard let source = CGEventSource(stateID: .privateState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false) else {
            return .unavailable("Could not create the ⌘C keyboard event.")
        }

        let pasteboard = NSPasteboard.general
        guard let previous = ClipboardSnapshot(pasteboard) else {
            return .unavailable("Could not save the clipboard contents.")
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            return .unavailable("The active app changed. Press Control+T to try again.")
        }
        guard pasteboard.changeCount == previous.changeCount else {
            return .unavailable("The clipboard changed. Press Control+T to try again.")
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)

        // The target may write to the pasteboard asynchronously.
        let deadline = DispatchTime.now() + .milliseconds(500)
        let maximumUpdates = self == .vsCode ? 1 : 2
        repeat {
            try? await Task.sleep(nanoseconds: 20_000_000)
            let currentCount = pasteboard.changeCount
            let updates = currentCount - previous.changeCount
            guard updates <= maximumUpdates else {
                return .unavailable("The clipboard changed again. Press Control+T to try again.")
            }
            if self != .vsCode, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
                return .unavailable("The active app changed. Press Control+T to try again.")
            }
            if let result = copiedSelection(on: pasteboard, clipboardUpdates: updates) {
                guard previous.restore(on: pasteboard, ifUnchangedSince: currentCount) else {
                    return .unavailable("Could not restore the clipboard. The copied text was discarded.")
                }
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                    return .unavailable("The active app changed. Press Control+T to try again.")
                }
                return result
            }
        } while DispatchTime.now() < deadline

        if pasteboard.changeCount == previous.changeCount {
            return .unavailable("⌘C did not copy any new text.")
        }
        switch self {
        case .vsCode:
            return .unavailable("Could not verify the selection using VS Code clipboard metadata.")
        case .telegram:
            return .unavailable("Telegram did not copy a text selection.")
        case .keynote:
            return .unavailable("Select text inside a Keynote text box.")
        }
    }

    @MainActor
    func copiedSelection(on pasteboard: NSPasteboard, clipboardUpdates: Int) -> SelectionResult? {
        switch self {
        case .telegram:
            // Telegram's formatted copy clears and then declares the clipboard types.
            guard clipboardUpdates == 1 || (clipboardUpdates == 2
                && pasteboard.data(forType: .init("TelegramTextPboardType")) != nil) else { return nil }
            guard let text = pasteboard.string(forType: .string) else { return nil }
            return text.isEmpty ? .unavailable("No text selected.") : .text(text, via: .clipboard)
        case .keynote:
            let types = pasteboard.types ?? []
            guard clipboardUpdates == 1 || (clipboardUpdates == 2
                && types.contains(.init("com.apple.iWork.TSPNativeMetadata"))) else { return nil }

            if types.contains(.init("com.apple.iWork.pasteboardState.hasNativeDrawables")) {
                return .unavailable("Select text inside a Keynote text box.")
            }
            let text = pasteboard.string(forType: .string)
                ?? pasteboard.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil)?.string }
            guard let text else { return nil }
            return text.isEmpty ? .unavailable("No text selected.") : .text(text, via: .clipboard)
        case .vsCode:
            guard clipboardUpdates == 1,
                  let data = pasteboard.data(forType: .init("org.chromium.web-custom-data")),
                  let metadata = VSCodeCopyMetadata(chromiumData: data) else { return nil }
            switch metadata.selection(from: pasteboard.string(forType: .string) ?? "") {
            case .text(let text):
                return .text(text, via: .clipboard)
            case .empty:
                return .unavailable("No text selected.")
            case .ambiguous:
                return .unavailable("⌘C returned an ambiguous selection. Try selecting one fragment without a trailing line break.")
            }
        }
    }
}

struct ClipboardSnapshot {
    let changeCount: Int
    private let items: [NSPasteboardItem]

    @MainActor
    init?(_ pasteboard: NSPasteboard) {
        changeCount = pasteboard.changeCount
        let currentItems = pasteboard.pasteboardItems ?? []
        if currentItems.isEmpty, pasteboard.types?.isEmpty == false { return nil }

        var savedItems: [NSPasteboardItem] = []
        for item in currentItems {
            let saved = NSPasteboardItem()
            guard !item.types.isEmpty else { return nil }
            for type in item.types {
                guard let data = item.data(forType: type), saved.setData(data, forType: type) else { return nil }
            }
            savedItems.append(saved)
        }
        guard pasteboard.changeCount == changeCount else { return nil }
        items = savedItems
    }

    @MainActor
    func restore(on pasteboard: NSPasteboard, ifUnchangedSince expectedCount: Int) -> Bool {
        guard pasteboard.changeCount == expectedCount else { return false }
        let clearedCount = pasteboard.clearContents()
        guard clearedCount == expectedCount + 1, pasteboard.changeCount == clearedCount else { return false }
        return items.isEmpty || pasteboard.writeObjects(items)
    }
}

struct VSCodeCopyMetadata: Decodable {
    enum Selection: Equatable {
        case text(String)
        case empty
        case ambiguous
    }

    let version: Int
    let isFromEmptySelection: Bool
    let multicursorText: [String]?

    init?(chromiumData: Data) {
        var reader = ChromiumClipboardData(data: chromiumData)
        guard let payloadSize = reader.readUInt32(),
              payloadSize == chromiumData.count - 4,
              let pairCount = reader.readUInt32() else { return nil }

        for _ in 0..<pairCount {
            guard let key = reader.readString(), let value = reader.readString() else { return nil }
            if key == "vscode-editor-data",
               let metadata = try? JSONDecoder().decode(Self.self, from: Data(value.utf8)),
               metadata.version == 1 {
                self = metadata
                return
            }
        }
        return nil
    }

    func selection(from text: String) -> Selection {
        if isFromEmptySelection || text.isEmpty { return .empty }

        // VS Code can serialize several empty cursors on the same line as one string with an appended EOL.
        let couldBeCopiedLine = text.last?.isNewline == true && !text.dropLast().contains(where: \.isNewline)
        if multicursorText != nil || couldBeCopiedLine { return .ambiguous }
        return .text(text)
    }
}

// Chromium's pasteboard format is a Pickle with a byte count and a map of UTF-16 strings.
private struct ChromiumClipboardData {
    let data: Data
    private var offset = 0

    init(data: Data) {
        self.data = data
    }

    mutating func readUInt32() -> Int? {
        guard data.count - offset >= MemoryLayout<UInt32>.size else { return nil }
        let value = data.withUnsafeBytes { bytes in
            bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
        offset += MemoryLayout<UInt32>.size
        return Int(UInt32(littleEndian: value))
    }

    mutating func readString() -> String? {
        guard let length = readUInt32(), length <= (data.count - offset) / 2 else { return nil }
        let byteCount = length * 2
        let paddedCount = byteCount + byteCount % 4
        guard paddedCount <= data.count - offset else { return nil }
        let start = data.startIndex + offset
        offset += paddedCount
        return String(data: data[start..<(start + byteCount)], encoding: .utf16LittleEndian)
    }
}
