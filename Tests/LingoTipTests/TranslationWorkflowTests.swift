import XCTest
@testable import LingoTip

final class TranslationWorkflowTests: XCTestCase {
    @MainActor
    func testLatestResultWinsWhenEarlierTranslationFinishesLast() async {
        let fixture = WorkflowFixture()
        let first = CGPoint(x: 10, y: 20)
        let latest = CGPoint(x: 90, y: 100)

        fixture.workflow.request(near: first)
        fixture.selections[0](.text("first", via: .accessibility))
        fixture.workflow.request(near: latest)
        fixture.selections[1](.text("latest", via: .clipboard))

        XCTAssertEqual(fixture.translations.map(\.text), ["first", "latest"])
        fixture.translations[1].complete(.success("latest translation"))
        fixture.translations[0].complete(.success("first translation"))
        XCTAssertEqual(fixture.visibleMessages, ["latest translation"])
        XCTAssertEqual(fixture.visiblePositions, [latest])
        XCTAssertEqual(fixture.hiddenCount, 2)
    }

    @MainActor
    func testIgnoresEarlierSelectionAfterSecondHotkey() async {
        let fixture = WorkflowFixture()
        fixture.workflow.request(near: .zero)
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("obsolete", via: .accessibility))
        fixture.selections[1](.unavailable("No text selected."))

        XCTAssertTrue(fixture.translations.isEmpty)
        XCTAssertEqual(fixture.visibleMessages, ["No text selected."])
    }

    @MainActor
    func testWhitespaceIsNotSentToTranslator() async {
        let fixture = WorkflowFixture()
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text(" \n\t ", via: .accessibility))

        XCTAssertTrue(fixture.translations.isEmpty)
        XCTAssertEqual(fixture.visibleMessages, ["No text selected."])
    }

    @MainActor
    func testCanTranslateAgainAfterEngineError() async {
        let fixture = WorkflowFixture()
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("first", via: .accessibility))
        fixture.translations[0].complete(.failure(TestTranslationError()))

        fixture.workflow.request(near: .zero)
        fixture.selections[1](.text("next", via: .accessibility))
        fixture.translations[1].complete(.success("next translation"))

        XCTAssertEqual(fixture.visibleMessages, ["Translation failed. Unavailable.", "next translation"])
    }

    @MainActor
    func testMovingTheCursorSuppressesThePendingTranslation() async {
        let fixture = WorkflowFixture()
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("first", via: .accessibility))
        fixture.translations[0].onCursorMoved()
        fixture.translations[0].complete(.success("dismissed translation"))
        XCTAssertTrue(fixture.visibleMessages.isEmpty)

        fixture.workflow.request(near: .zero)
        fixture.selections[1](.text("second", via: .accessibility))
        fixture.translations[1].complete(.success("next translation"))
        XCTAssertEqual(fixture.visibleMessages, ["next translation"])
    }
}

@MainActor
private final class WorkflowFixture {
    var selections: [(SelectionResult) -> Void] = []
    var translations: [(
        text: String,
        complete: @MainActor (Result<String, Error>) -> Void,
        onCursorMoved: () -> Void
    )] = []
    var visibleMessages: [String] = []
    var visiblePositions: [CGPoint] = []
    var hiddenCount = 0

    lazy var workflow = TranslationWorkflow(
        readSelection: { [unowned self] in selections.append($0) },
        translate: { [unowned self] text, _, complete, onCursorMoved in
            translations.append((text, complete, onCursorMoved))
        },
        hideTooltip: { [unowned self] in hiddenCount += 1 },
        showTooltip: { [unowned self] text, position in
            visibleMessages.append(text)
            visiblePositions.append(position)
        }
    )
}

private struct TestTranslationError: LocalizedError {
    var errorDescription: String? { "Unavailable." }
}
