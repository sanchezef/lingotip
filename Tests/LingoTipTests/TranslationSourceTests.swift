import XCTest
@testable import LingoTip

final class TranslationSourceTests: XCTestCase {
    func testDetectsEnglishWithGitTerminology() {
        XCTAssertEqual(TranslationSource.detect(in: "Please squash the PR commits before merging."), .english)
    }

    func testDetectsFrenchWithEnglishTechnicalTerms() {
        XCTAssertEqual(TranslationSource.detect(in: "Tu peux merger la PR après le daily ?"), .french)
    }

    func testDetectsShortChatMessages() {
        XCTAssertEqual(TranslationSource.detect(in: "Merci !"), .french)
        XCTAssertEqual(TranslationSource.detect(in: "Ça marche."), .french)
        XCTAssertEqual(TranslationSource.detect(in: "Thanks!"), .english)
        XCTAssertEqual(TranslationSource.detect(in: "PR review"), .english)
    }

    func testIgnoresLinkDestinations() {
        let link = "https://example.test/engineering/docs/refactoring/source-language"
        XCTAssertEqual(TranslationSource.detect(in: "Merci ! \(link)"), .french)
        XCTAssertNil(TranslationSource.detect(in: link))
    }

    func testDetectsRussianDraftsAndRoutesThemToEnglish() {
        let source = TranslationSource.detect(in: "Посмотри этот PR перед встречей, пожалуйста.")
        XCTAssertEqual(source, .russian)
        XCTAssertEqual(source?.target, .english)
        XCTAssertEqual(TranslationSource.detect(in: "Привет!"), .russian)
        XCTAssertEqual(TranslationSource.detect(in: "Спасибо!"), .russian)
        XCTAssertEqual(TranslationSource.english.target, .russian)
        XCTAssertEqual(TranslationSource.french.target, .russian)
    }

    func testRejectsUnsupportedLanguagesAndNonText() {
        XCTAssertNil(TranslationSource.detect(in: "Hola, ¿puedes revisar el cambio antes de la reunión?"))
        XCTAssertNil(TranslationSource.detect(in: "Доброго ранку, чи можеш переглянути зміни?"))
        XCTAssertNil(TranslationSource.detect(in: "1234 !? ✅"))
    }
}
