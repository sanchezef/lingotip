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

private func translationFailure(_ message: String) -> Int32 {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    return EXIT_FAILURE
}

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

    print("Testing Apple Translation (\(source.displayName) to Russian)")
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
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            Text("\(source.displayName)-to-Russian translation probe")
            Text(verbatim: sample)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .translationTask(source: source.localeLanguage, target: TranslationSource.targetLanguage) { session in
            let availability = LanguageAvailability()
            switch await availability.status(from: source.localeLanguage, to: TranslationSource.targetLanguage) {
            case .installed:
                print("The language packs are installed.")
            case .supported:
                print("Download the language packs when macOS prompts you.")
            case .unsupported:
                exit(translationFailure("Apple Translation does not support \(source.displayName) to Russian on this Mac."))
            @unknown default:
                exit(translationFailure("Apple Translation returned an unknown status for \(source.displayName) to Russian."))
            }
            print("\(source.rawValue.uppercased()): \(sample)")
            fflush(stdout)

            do {
                let response = try await session.translate(sample)
                print("RU: \(response.targetText)")
                exit(EXIT_SUCCESS)
            } catch {
                let details = error as NSError
                exit(translationFailure("Apple Translation failed. \(details.localizedDescription) (\(details.domain) \(details.code))."))
            }
        }
    }
}
#endif
