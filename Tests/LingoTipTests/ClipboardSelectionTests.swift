import AppKit
import XCTest
@testable import LingoTip

final class ClipboardSelectionTests: XCTestCase {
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
