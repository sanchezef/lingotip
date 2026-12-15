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
        await fixture.completeTranslation(1, with: .success("latest translation"))
        await fixture.completeTranslation(0, with: .success("first translation"))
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
        await fixture.completeTranslation(0, with: .failure(TestTranslationError()))

        fixture.workflow.request(near: .zero)
        fixture.selections[1](.text("next", via: .accessibility))
        await fixture.completeTranslation(1, with: .success("next translation"))

        XCTAssertEqual(fixture.visibleMessages, ["Translation failed. Unavailable.", "next translation"])
    }

    @MainActor
    func testMovingTheCursorSuppressesThePendingTranslation() async {
        let fixture = WorkflowFixture()
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("first", via: .accessibility))
        fixture.translations[0].onCursorMoved?()
        await fixture.completeTranslation(0, with: .success("dismissed translation"))
        XCTAssertTrue(fixture.visibleMessages.isEmpty)

        fixture.workflow.request(near: .zero)
        fixture.selections[1](.text("second", via: .accessibility))
        await fixture.completeTranslation(1, with: .success("next translation"))
        XCTAssertEqual(fixture.visibleMessages, ["next translation"])
    }

    @MainActor
    func testReplacesRussianSelectionAfterTranslationAndKeepsBoundaryWhitespace() async {
        let fixture = WorkflowFixture()
        var replacements: [String] = []
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text(" Привет!\n", via: .accessibility, replace: {
            replacements.append($0)
            return true
        }))

        XCTAssertEqual(fixture.translations.first?.source, .russian)
        XCTAssertTrue(replacements.isEmpty)
        await fixture.completeTranslation(0, with: .success(" Hello! "))
        XCTAssertEqual(replacements, [" Hello!\n"])
        XCTAssertTrue(fixture.visibleMessages.isEmpty)
        XCTAssertEqual(fixture.hiddenCount, 2)
    }

    @MainActor
    func testShowsTranslationWhenOriginalSelectionCannotBeReplaced() async {
        let fixture = WorkflowFixture()
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("Спасибо!", via: .accessibility, replace: { _ in false }))

        let newCursor = CGPoint(x: 35, y: 70)
        fixture.cursor = newCursor
        await fixture.completeTranslation(0, with: .success("Thank you!"))
        XCTAssertEqual(fixture.visibleMessages, ["Thank you!"])
        XCTAssertEqual(fixture.visiblePositions, [newCursor])
    }

    @MainActor
    func testMovingThePointerDoesNotCancelRussianDraftTranslation() async {
        let fixture = WorkflowFixture()
        var replaced = false
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("Спасибо!", via: .accessibility, replace: { _ in
            replaced = true
            return true
        }))

        fixture.cursor = CGPoint(x: 30, y: 60)
        XCTAssertNil(fixture.translations[0].onCursorMoved)
        await fixture.completeTranslation(0, with: .success("Thank you!"))
        XCTAssertTrue(replaced)
        XCTAssertTrue(fixture.visibleMessages.isEmpty)
    }

    @MainActor
    func testNeverReplacesIncomingTranslationsOrAnObsoleteRussianSelection() async {
        let fixture = WorkflowFixture()
        let replace: SelectionResult.Replace = { _ in
            XCTFail("The original selection must be preserved.")
            return false
        }

        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("Спасибо!", via: .accessibility, replace: replace))
        fixture.workflow.request(near: .zero)
        fixture.selections[1](.text("Merci !", via: .accessibility, replace: replace))

        await fixture.completeTranslation(0, with: .success("Thank you!"))
        await fixture.completeTranslation(1, with: .success("Спасибо!"))
        XCTAssertEqual(fixture.visibleMessages, ["Спасибо!"])
    }

    @MainActor
    func testPreservesRussianSelectionOnTranslationFailure() async {
        let fixture = WorkflowFixture()
        fixture.workflow.request(near: .zero)
        fixture.selections[0](.text("Спасибо!", via: .accessibility, replace: { _ in
            XCTFail("A failed translation must not replace the original.")
            return false
        }))

        await fixture.completeTranslation(0, with: .failure(TestTranslationError()))
        XCTAssertEqual(fixture.visibleMessages, ["Translation failed. Unavailable."])
    }
}

@MainActor
private final class WorkflowFixture {
    var selections: [(SelectionResult) -> Void] = []
    var translations: [(
        text: String,
        source: TranslationSource,
        complete: @MainActor (Result<String, Error>) async -> Void,
        onCursorMoved: (() -> Void)?
    )] = []
    var visibleMessages: [String] = []
    var visiblePositions: [CGPoint] = []
    var hiddenCount = 0
    var cursor = CGPoint.zero

    func completeTranslation(_ index: Int, with result: Result<String, Error>) async {
        let complete = translations[index].complete
        await complete(result)
    }

    lazy var workflow = TranslationWorkflow(
        readSelection: { [unowned self] in selections.append($0) },
        translate: { [unowned self] text, source, _, complete, onCursorMoved in
            translations.append((text, source, complete, onCursorMoved))
        },
        hideTooltip: { [unowned self] in hiddenCount += 1 },
        showTooltip: { [unowned self] text, position in
            visibleMessages.append(text)
            visiblePositions.append(position)
        },
        cursorPosition: { [unowned self] in cursor }
    )
}

private struct TestTranslationError: LocalizedError {
    var errorDescription: String? { "Unavailable." }
}
