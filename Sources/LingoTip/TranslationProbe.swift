import Foundation

#if compiler(>=6.0) && canImport(Translation)
import AppKit
import SwiftUI
import Translation
#endif

func runTranslationProbe(from source: TranslationSource) -> Int32 {
    guard #available(macOS 15.0, *) else {
        return translationFailure("The Apple Translation probe requires macOS 15 or later.")
    }

    #if compiler(>=6.0) && canImport(Translation)
    return MainActor.assumeIsolated { runAppleTranslationProbe(from: source) }
    #else
    return translationFailure("Build the Apple Translation probe with Swift 6 and the macOS 15 SDK or later.")
    #endif
}

func runTranslationComparison(from source: TranslationSource) -> Int32 {
    guard #available(macOS 26.4, *) else {
        return translationFailure("Comparing Apple Translation strategies requires macOS 26.4 or later.")
    }

    #if compiler(>=6.3) && canImport(Translation)
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard let text = String(data: data, encoding: .utf8),
          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return translationFailure("Pass UTF-8 text via stdin, for example: pbpaste | lingotip --translation-compare en")
    }
    Task { @MainActor in
        let result = await compareAppleTranslationStrategies(text, from: source)
        exit(result)
    }
    dispatchMain()
    #else
    return translationFailure("This build has no strategy comparison. Rebuild with Swift 6.3 and the macOS 26.4 SDK or later. Check your active tools with swift --version and xcrun --sdk macosx --show-sdk-version.")
    #endif
}

private func translationFailure(_ message: String) -> Int32 {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    return EXIT_FAILURE
}

#if compiler(>=6.3) && canImport(Translation)
@available(macOS 26.4, *)
private func compareAppleTranslationStrategies(_ text: String, from source: TranslationSource) async -> Int32 {
    let from = source.localeLanguage
    let target = source.target.localeLanguage
    let strategies: [(String, TranslationSession.Strategy)] = [("lowLatency", .lowLatency), ("highFidelity", .highFidelity)]
    var succeeded = true
    for (name, strategy) in strategies {
        let availability = LanguageAvailability(preferredStrategy: strategy)
        switch await availability.status(from: from, to: target) {
        case .installed:
            let session = TranslationSession(installedSource: from, target: target, preferredStrategy: strategy)
            let start = DispatchTime.now()
            do {
                let result = try await session.translate(text)
                let seconds = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000
                print("[\(name), \(String(format: "%.2f", seconds)) s]\n\(result.targetText)\n")
            } catch {
                _ = translationFailure("[\(name)] \(error.localizedDescription)")
                succeeded = false
            }
        case .supported:
            _ = translationFailure("[\(name)] A language pack is missing. Run lingotip --translation-probe \(source.rawValue).")
            succeeded = false
        case .unsupported:
            _ = translationFailure("[\(name)] \(source.displayName) to \(source.target.displayName) is unavailable.")
            succeeded = false
        @unknown default:
            _ = translationFailure("[\(name)] Apple Translation returned an unknown availability status.")
            succeeded = false
        }
    }
    return succeeded ? EXIT_SUCCESS : EXIT_FAILURE
}
#endif

#if compiler(>=6.0) && canImport(Translation)
@available(macOS 15.0, *)
@MainActor
private func runAppleTranslationProbe(from source: TranslationSource) -> Int32 {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 420, height: 110),
        styleMask: [.titled, .closable],
        backing: .buffered,
        defer: false
    )
    let windowDelegate = TranslationProbeWindowDelegate()
    window.title = "LingoTip · Apple Translation"
    window.isReleasedWhenClosed = false
    window.delegate = windowDelegate
    window.contentView = NSHostingView(rootView: TranslationProbeView(source: source))
    window.center()

    print("Testing Apple Translation (\(source.displayName) to \(source.target.displayName))")
    fflush(stdout)
    application.activate()
    window.makeKeyAndOrderFront(nil)
    withExtendedLifetime((window, windowDelegate)) { application.run() }
    return translationFailure("The probe ended before a translation was available.")
}

private final class TranslationProbeWindowDelegate: NSObject, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        exit(translationFailure("The Apple Translation probe was closed."))
    }
}

@available(macOS 15.0, *)
private struct TranslationProbeView: View {
    let source: TranslationSource

    private var sample: String {
        switch source {
        case .english: return "The meeting starts at nine tomorrow morning."
        case .french: return "La réunion commence demain matin à neuf heures."
        case .russian: return "Встреча начинается завтра в девять утра."
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            Text("\(source.displayName) to \(source.target.displayName) translation probe")
            Text(verbatim: sample)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .translationTask(source: source.localeLanguage, target: source.target.localeLanguage) { session in
            let availability = LanguageAvailability()
            switch await availability.status(from: source.localeLanguage, to: source.target.localeLanguage) {
            case .installed:
                print("The language packs are installed.")
            case .supported:
                print("Download the language packs when macOS prompts you.")
            case .unsupported:
                exit(translationFailure("Apple Translation does not support \(source.displayName) to \(source.target.displayName) on this Mac."))
            @unknown default:
                exit(translationFailure("Apple Translation returned an unknown status for \(source.displayName) to \(source.target.displayName)."))
            }
            print("\(source.rawValue.uppercased()): \(sample)")
            fflush(stdout)

            do {
                let response = try await session.translate(sample)
                print("\(source.target.rawValue.uppercased()): \(response.targetText)")
                exit(EXIT_SUCCESS)
            } catch {
                let details = error as NSError
                exit(translationFailure("Apple Translation failed. \(details.localizedDescription) (\(details.domain) \(details.code))."))
            }
        }
    }
}
#endif
