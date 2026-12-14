import Foundation

#if compiler(>=6.0) && canImport(Translation)
import AppKit
import SwiftUI
import Translation
#endif

func runLingoTip() -> Int32 {
    guard #available(macOS 15.0, *) else {
        writeProbeLine("LingoTip requires macOS 15 or later to translate.", to: .standardError)
        return EXIT_FAILURE
    }
    #if compiler(>=6.0) && canImport(Translation)
    return MainActor.assumeIsolated { runTranslationWorkflow() }
    #else
    writeProbeLine("Build LingoTip with Swift 6 and the macOS 15 SDK or later.", to: .standardError)
    return EXIT_FAILURE
    #endif
}

#if compiler(>=6.0) && canImport(Translation)
@available(macOS 15.0, *)
extension TranslationSource {
    var localeLanguage: Locale.Language { Locale.Language(identifier: rawValue) }
    static let targetLanguage = Locale.Language(identifier: "ru")
}

@available(macOS 15.0, *)
@MainActor
private func runTranslationWorkflow() -> Int32 {
    let reader = SelectionReader()
    let tooltip = CursorTooltip()
    let workflow = TranslationWorkflow(
        readSelection: { complete in
            reader.request { _, result in complete(result) }
        },
        translate: { text, cursor, complete, onCursorMoved in
            guard let source = TranslationSource.detect(in: text) else {
                complete(.failure(TranslationUnavailable.sourceLanguage))
                return
            }
            // macOS 15 vends a session for the lifetime of a mounted SwiftUI view.
            let host = NSHostingView(rootView: AppleTranslationTask(text: text, source: source, complete: complete))
            tooltip.show("Translating…", near: cursor, hosting: host, onCursorMoved: onCursorMoved)
        },
        hideTooltip: tooltip.hide,
        showTooltip: { text, cursor in tooltip.show(text, near: cursor) }
    )
    return runControlTHotKey(activationPolicy: .accessory, actionDescription: "translate English or French into Russian") {
        MainActor.assumeIsolated { workflow.request(near: NSEvent.mouseLocation) }
    }
}

@available(macOS 15.0, *)
private struct AppleTranslationTask: View {
    let text: String
    let source: TranslationSource
    let complete: @MainActor (Result<String, Error>) -> Void

    var body: some View {
        Color.clear.translationTask(source: source.localeLanguage, target: TranslationSource.targetLanguage) { session in
            let result = await translate(using: session)
            if !Task.isCancelled {
                complete(result)
            }
        }
    }

    private func translate(using session: TranslationSession) async -> Result<String, Error> {
        let availability = await LanguageAvailability().status(from: source.localeLanguage, to: TranslationSource.targetLanguage)
        switch availability {
        case .installed: break
        case .supported: return .failure(TranslationUnavailable.languagePackages(source))
        case .unsupported: return .failure(TranslationUnavailable.languagePair(source))
        @unknown default: return .failure(TranslationUnavailable.languagePair(source))
        }
        do {
            try Task.checkCancellation()
            let response = try await session.translate(text)
            guard !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(TranslationUnavailable.emptyResult)
            }
            return .success(response.targetText)
        } catch {
            return .failure(error)
        }
    }
}

private enum TranslationUnavailable: LocalizedError {
    case sourceLanguage
    case languagePackages(TranslationSource)
    case languagePair(TranslationSource)
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .sourceLanguage:
            return "Select a phrase in English or French."
        case .languagePackages(let source):
            return "Run lingotip --translation-probe \(source.rawValue) to download the language packs."
        case .languagePair(let source):
            return "Apple Translation does not support \(source.displayName) to Russian on this Mac."
        case .emptyResult:
            return "Apple Translation returned empty text."
        }
    }
}
#endif
