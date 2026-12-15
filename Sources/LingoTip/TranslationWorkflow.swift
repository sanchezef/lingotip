import Foundation

@MainActor
final class TranslationWorkflow {
    typealias ReadSelection = (@escaping (SelectionResult) -> Void) -> Void
    typealias Translate = (
        String, TranslationSource, CGPoint,
        @escaping @MainActor (Result<String, Error>) async -> Void,
        (() -> Void)?
    ) -> Void

    private let readSelection: ReadSelection
    private let translate: Translate
    private let hideTooltip: () -> Void
    private let showTooltip: (String, CGPoint) -> Void
    private let cursorPosition: () -> CGPoint
    private let report: (String) -> Void
    private var currentRequest: UUID?
    private var deadline: Task<Void, Never>?

    init(
        readSelection: @escaping ReadSelection,
        translate: @escaping Translate,
        hideTooltip: @escaping () -> Void,
        showTooltip: @escaping (String, CGPoint) -> Void,
        cursorPosition: @escaping () -> CGPoint,
        report: @escaping (String) -> Void = { _ in }
    ) {
        self.readSelection = readSelection
        self.translate = translate
        self.hideTooltip = hideTooltip
        self.showTooltip = showTooltip
        self.cursorPosition = cursorPosition
        self.report = report
    }

    func request(near cursor: CGPoint) {
        let requestID = UUID()
        currentRequest = requestID
        deadline?.cancel()
        deadline = nil
        hideTooltip()

        readSelection { [weak self] selection in
            guard let self, self.currentRequest == requestID else { return }
            switch selection {
            case .unavailable(let message):
                self.finish(message, requestID: requestID, near: cursor)
            case .text(let text, via: _, replace: let replace):
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.finish("No text selected.", requestID: requestID, near: cursor)
                    return
                }
                guard let source = TranslationSource.detect(in: text) else {
                    self.finish("Select a phrase in English, French, or Russian.", requestID: requestID, near: cursor)
                    return
                }
                self.beginTranslation(
                    text, from: source, replace: source == .russian ? replace : nil,
                    requestID: requestID, near: cursor
                )
            }
        }
    }

    private func beginTranslation(
        _ text: String, from source: TranslationSource, replace: SelectionResult.Replace?,
        requestID: UUID, near cursor: CGPoint
    ) {
        let resultPosition = source == .russian ? cursorPosition : { cursor }
        let onCursorMoved: (() -> Void)? = source == .russian ? nil : { [weak self] in
            self?.clearRequest(requestID)
        }
        deadline = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 20_000_000_000)
                self?.finish("Apple Translation did not respond. Press Control+T to try again.", requestID: requestID, near: resultPosition())
            } catch {
                return
            }
        }
        translate(text, source, cursor, { [weak self] result in
            guard let self, self.currentRequest == requestID else { return }
            let message: String
            switch result {
            case .success(let translation):
                if let replace, !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.deadline?.cancel()
                    let prefix = text.prefix(while: \.isWhitespace)
                    let suffix = text.reversed().prefix(while: \.isWhitespace).reversed()
                    let replacement = String(prefix) + translation.trimmingCharacters(in: .whitespacesAndNewlines) + String(suffix)
                    if await replace(replacement) {
                        if self.clearRequest(requestID) {
                            self.hideTooltip()
                        }
                        return
                    }
                }
                if source == .russian, self.currentRequest == requestID {
                    self.report(replace == nil
                        ? "The selection does not expose an editable text range. Showing the English translation."
                        : "Could not confirm replacement in the original selection. Showing the English translation.")
                }
                message = translation
            case .failure(let error):
                message = "Translation failed. \(error.localizedDescription)"
                self.report(message)
            }
            self.finish(message, requestID: requestID, near: resultPosition())
        }, onCursorMoved)
    }

    @discardableResult
    private func clearRequest(_ requestID: UUID) -> Bool {
        guard currentRequest == requestID else { return false }
        currentRequest = nil
        deadline?.cancel()
        deadline = nil
        return true
    }

    private func finish(_ message: String, requestID: UUID, near cursor: CGPoint) {
        if clearRequest(requestID) {
            showTooltip(message, cursor)
        }
    }
}
