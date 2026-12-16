import Foundation

#if LINGOTIP_DISTRIBUTION && (!compiler(>=6.0) || !canImport(Translation))
#error("Building LingoTip.app requires Swift 6 and the macOS 15 SDK or later.")
#endif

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
}

@available(macOS 15.0, *)
@MainActor
private func runTranslationWorkflow() -> Int32 {
    let reader = SelectionReader()
    let tooltip = CursorTooltip()
    var standaloneTask: Task<Void, Never>?
    let workflow = TranslationWorkflow(
        readSelection: { complete in
            reader.request { _, result in complete(result) }
        },
        translate: { text, source, cursor, complete, onCursorMoved in
            let request = AppleTranslationRequest(text: text, source: source)
            #if compiler(>=6.2)
            if #available(macOS 26.0, *), source == .russian {
                tooltip.show("Translating…", near: cursor)
                standaloneTask = Task {
                    let session = TranslationSession(installedSource: source.localeLanguage, target: source.target.localeLanguage)
                    let result = await request.translate(using: session)
                    if !Task.isCancelled {
                        await complete(result)
                    }
                }
                return
            }
            #endif
            // macOS 15 vends a session for the lifetime of a mounted SwiftUI view.
            let host = NSHostingView(rootView: AppleTranslationTask(request: request, complete: complete))
            tooltip.show("Translating…", near: cursor, hosting: host, onCursorMoved: onCursorMoved)
        },
        hideTooltip: {
            standaloneTask?.cancel()
            standaloneTask = nil
            tooltip.hide()
        },
        showTooltip: { text, cursor in tooltip.show(text, near: cursor) },
        cursorPosition: { NSEvent.mouseLocation },
        report: { writeProbeLine($0, to: .standardError) }
    )
    return runControlTHotKey(
        activationPolicy: .accessory,
        actionDescription: "translate English or French into Russian, or Russian into English",
        showMenu: Bundle.main.bundleURL.pathExtension == "app"
    ) {
        MainActor.assumeIsolated { workflow.request(near: NSEvent.mouseLocation) }
    }
}

@available(macOS 15.0, *)
private struct AppleTranslationTask: View {
    let request: AppleTranslationRequest
    let complete: @MainActor (Result<String, Error>) async -> Void

    var body: some View {
        Color.clear.translationTask(source: request.source.localeLanguage, target: request.source.target.localeLanguage) { session in
            let result = await request.translate(using: session)
            if !Task.isCancelled {
                await complete(result)
            }
        }
    }
}

@available(macOS 15.0, *)
private struct AppleTranslationRequest {
    let text: String
    let source: TranslationSource

    func translate(using session: TranslationSession) async -> Result<String, Error> {
        let availability = await LanguageAvailability().status(from: source.localeLanguage, to: source.target.localeLanguage)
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
    case languagePackages(TranslationSource)
    case languagePair(TranslationSource)
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .languagePackages(let source):
            if Bundle.main.bundleURL.pathExtension == "app" {
                return "Open the LingoTip menu and download the \(source == .french ? "French and Russian" : "English and Russian") language packs."
            }
            return "Run lingotip --translation-probe \(source.rawValue) to download the language packs."
        case .languagePair(let source):
            return "Apple Translation does not support \(source.displayName) to \(source.target.displayName) on this Mac."
        case .emptyResult:
            return "Apple Translation returned empty text."
        }
    }
}
#endif
