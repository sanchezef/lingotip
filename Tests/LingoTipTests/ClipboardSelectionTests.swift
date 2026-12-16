import AppKit
import XCTest
@testable import LingoTip

final class ClipboardSelectionTests: XCTestCase {
    func testClipboardFallbackRecognizesTelegramClients() {
        XCTAssertEqual(ClipboardSelection(bundleID: "ru.keepcoder.Telegram"), .telegram)
        XCTAssertEqual(ClipboardSelection(bundleID: "com.tdesktop.Telegram"), .telegram)
        XCTAssertEqual(ClipboardSelection(bundleID: "org.telegram.desktop"), .telegram)
        XCTAssertEqual(ClipboardSelection(bundleID: "com.microsoft.VSCode"), .vsCode)
        XCTAssertNil(ClipboardSelection(bundleID: "com.apple.TextEdit"))
    }

    func testClipboardFallbackRecognizesBothKeynoteBundleIdentifiers() {
        XCTAssertEqual(ClipboardSelection(bundleID: "com.apple.iWork.Keynote"), .keynote)
        XCTAssertEqual(ClipboardSelection(bundleID: "com.apple.Keynote"), .keynote)
    }

    @MainActor
    func testKeynoteCopyReadsRichTextWithoutEnablingReplacement() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let text = NSAttributedString(string: "Résultats de la semaine")
        let range = NSRange(location: 0, length: text.length)
        let rtf = try XCTUnwrap(text.rtf(from: range, documentAttributes: [:]))
        let metadata = NSPasteboard.PasteboardType("com.apple.iWork.TSPNativeMetadata")
        XCTAssertTrue(pasteboard.setData(rtf, forType: .rtf))
        XCTAssertNil(ClipboardSelection.keynote.copiedSelection(on: pasteboard, clipboardUpdates: 2))
        XCTAssertTrue(pasteboard.setData(Data([0]), forType: metadata))

        let selection = try XCTUnwrap(ClipboardSelection.keynote.copiedSelection(on: pasteboard, clipboardUpdates: 2))
        guard case .text(let copiedText, via: .clipboard, replace: let replace) = selection else {
            return XCTFail("Expected copied text.")
        }
        XCTAssertEqual(copiedText, text.string)
        XCTAssertNil(replace)
    }

    @MainActor
    func testKeynoteCopyRejectsSlideObjectsAndRestoresClipboard() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        XCTAssertTrue(pasteboard.setString("original clipboard", forType: .string))
        let previous = try XCTUnwrap(ClipboardSnapshot(pasteboard))
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString("Label of the selected object", forType: .string))
        XCTAssertTrue(pasteboard.setData(Data(), forType: .init("com.apple.iWork.pasteboardState.hasNativeDrawables")))
        let copiedCount = pasteboard.changeCount

        let selection = try XCTUnwrap(
            ClipboardSelection.keynote.copiedSelection(on: pasteboard, clipboardUpdates: copiedCount - previous.changeCount)
        )
        guard case .unavailable = selection else {
            return XCTFail("Expected the selected object to be rejected.")
        }
        XCTAssertTrue(previous.restore(on: pasteboard, ifUnchangedSince: copiedCount))
        XCTAssertEqual(pasteboard.string(forType: .string), "original clipboard")
    }

    @MainActor
    func testTelegramCopyProvidesTextWithoutAnEditableSelection() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        XCTAssertTrue(pasteboard.setString("Bonjour, merci !", forType: .string))
        let selection = try XCTUnwrap(ClipboardSelection.telegram.copiedSelection(on: pasteboard, clipboardUpdates: 1))
        guard case .text(let text, via: .clipboard, replace: let replace) = selection else {
            return XCTFail("Expected copied text.")
        }
        XCTAssertEqual(text, "Bonjour, merci !")
        XCTAssertNil(replace)
        XCTAssertNil(ClipboardSelection.vsCode.copiedSelection(on: pasteboard, clipboardUpdates: 1))
        XCTAssertNil(ClipboardSelection.telegram.copiedSelection(on: pasteboard, clipboardUpdates: 0))
        XCTAssertNil(ClipboardSelection.telegram.copiedSelection(on: pasteboard, clipboardUpdates: 2))
    }

    @MainActor
    func testRestoresClipboardAfterTelegramRichTextCopy() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        XCTAssertTrue(pasteboard.setString("original clipboard", forType: .string))
        let previous = try XCTUnwrap(ClipboardSnapshot(pasteboard))
        let telegramType = NSPasteboard.PasteboardType("TelegramTextPboardType")
        pasteboard.clearContents()
        pasteboard.declareTypes([telegramType, .string], owner: nil)
        XCTAssertTrue(pasteboard.setData(Data([0]), forType: telegramType))
        XCTAssertTrue(pasteboard.setString("The change is ready for review.", forType: .string))

        let updates = pasteboard.changeCount - previous.changeCount
        XCTAssertEqual(updates, 2)
        XCTAssertNotNil(ClipboardSelection.telegram.copiedSelection(on: pasteboard, clipboardUpdates: updates))
        XCTAssertTrue(previous.restore(on: pasteboard, ifUnchangedSince: pasteboard.changeCount))
        XCTAssertEqual(pasteboard.string(forType: .string), "original clipboard")
    }

    func testReadsVSCodeMetadataAfterAnotherChromiumEntry() throws {
        let data = chromiumData(version: 1, emptySelection: false)
        let metadata = try XCTUnwrap(VSCodeCopyMetadata(chromiumData: data))

        XCTAssertEqual(metadata.selection(from: "Selected text"), .text("Selected text"))
        XCTAssertEqual(metadata.selection(from: "first\nsecond\n"), .text("first\nsecond\n"))
        XCTAssertEqual(metadata.selection(from: ""), .empty)
        XCTAssertEqual(metadata.selection(from: "one line\r\n"), .ambiguous)
    }

    func testRejectsCopiedLineAndAmbiguousMulticursorText() throws {
        let empty = try XCTUnwrap(VSCodeCopyMetadata(chromiumData: chromiumData(version: 1, emptySelection: true)))
        XCTAssertEqual(empty.selection(from: "Entire current line\n"), .empty)

        let data = chromiumData(version: 1, emptySelection: false, multicursor: ["line one\n", "line two\n"])
        let multiple = try XCTUnwrap(VSCodeCopyMetadata(chromiumData: data))
        XCTAssertEqual(multiple.selection(from: "line one\n\nline two\n"), .ambiguous)
    }

    func testRejectsUnsupportedAndTruncatedMetadata() {
        let unknown = chromiumData(version: 2, emptySelection: false)
        XCTAssertNil(VSCodeCopyMetadata(chromiumData: unknown))

        let valid = chromiumData(version: 1, emptySelection: false)
        XCTAssertNil(VSCodeCopyMetadata(chromiumData: valid.dropLast()))

        var invalidLength = Data()
        append(UInt32(8), to: &invalidLength)
        append(UInt32(1), to: &invalidLength)
        append(UInt32.max, to: &invalidLength)
        XCTAssertNil(VSCodeCopyMetadata(chromiumData: invalidLength))
    }

    @MainActor
    func testRestoresEveryItemAndRepresentation() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let first = NSPasteboardItem()
        let html = Data("<b>previous</b>".utf8)
        first.setString("previous", forType: .string)
        first.setData(html, forType: .html)
        let second = NSPasteboardItem()
        second.setString("second item", forType: .string)
        XCTAssertTrue(pasteboard.writeObjects([first, second]))
        let previous = try XCTUnwrap(ClipboardSnapshot(pasteboard))

        pasteboard.prepareForNewContents(with: [])
        XCTAssertTrue(pasteboard.setString("synthetic copy", forType: .string))
        XCTAssertTrue(pasteboard.setData(
            chromiumData(version: 1, emptySelection: false),
            forType: .init("org.chromium.web-custom-data")
        ))
        XCTAssertEqual(pasteboard.changeCount, previous.changeCount + 1)
        XCTAssertTrue(previous.restore(on: pasteboard, ifUnchangedSince: previous.changeCount + 1))

        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first?.string(forType: .string), "previous")
        XCTAssertEqual(items.first?.data(forType: .html), html)
        XCTAssertEqual(items.last?.string(forType: .string), "second item")
    }

    @MainActor
    func testDoesNotReplaceNewerCopy() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString("previous", forType: .string))
        let previous = try XCTUnwrap(ClipboardSnapshot(pasteboard))

        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString("synthetic copy", forType: .string))
        let syntheticCount = pasteboard.changeCount

        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString("new user copy", forType: .string))
        XCTAssertFalse(previous.restore(on: pasteboard, ifUnchangedSince: syntheticCount))
        XCTAssertEqual(pasteboard.string(forType: .string), "new user copy")
    }

    private func chromiumData(version: Int, emptySelection: Bool, multicursor: [String]? = nil) -> Data {
        let metadata: [String: Any] = [
            "version": version,
            "isFromEmptySelection": emptySelection,
            "multicursorText": multicursor as Any? ?? NSNull(),
        ]
        let json = try! JSONSerialization.data(withJSONObject: metadata)
        let entries = [("other", "🎯"), ("vscode-editor-data", String(decoding: json, as: UTF8.self))]
        var payload = Data()
        append(UInt32(entries.count), to: &payload)
        for (key, value) in entries {
            append(key, to: &payload)
            append(value, to: &payload)
        }

        var result = Data()
        append(UInt32(payload.count), to: &result)
        result.append(payload)
        return result
    }

    private func append(_ value: UInt32, to data: inout Data) {
        var bytes = value.littleEndian
        withUnsafeBytes(of: &bytes) { data.append(contentsOf: $0) }
    }

    private func append(_ value: String, to data: inout Data) {
        append(UInt32(value.utf16.count), to: &data)
        data.append(value.data(using: .utf16LittleEndian)!)
        if data.count % 4 != 0 { data.append(contentsOf: [0, 0]) }
    }
}
