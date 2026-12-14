import Foundation

@MainActor
final class TranslationWorkflow {
    typealias ReadSelection = (@escaping (SelectionResult) -> Void) -> Void
    typealias Translate = (
        String, CGPoint,
        @escaping @MainActor (Result<String, Error>) -> Void,
        @escaping () -> Void
    ) -> Void

    private let readSelection: ReadSelection
    private let translate: Translate
    private let hideTooltip: () -> Void
    private let showTooltip: (String, CGPoint) -> Void
    private var currentRequest: UUID?
    private var deadline: Task<Void, Never>?

    init(
        readSelection: @escaping ReadSelection,
        translate: @escaping Translate,
        hideTooltip: @escaping () -> Void,
        showTooltip: @escaping (String, CGPoint) -> Void
    ) {
        self.readSelection = readSelection
        self.translate = translate
        self.hideTooltip = hideTooltip
        self.showTooltip = showTooltip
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
            case .text(let text, via: _):
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.finish("No text selected.", requestID: requestID, near: cursor)
                    return
                }
                self.beginTranslation(text, requestID: requestID, near: cursor)
            }
        }
    }

    private func beginTranslation(_ text: String, requestID: UUID, near cursor: CGPoint) {
        deadline = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 20_000_000_000)
                self?.finish("Apple Translation did not respond. Press Control+T to try again.", requestID: requestID, near: cursor)
            } catch {
                return
            }
        }
        translate(text, cursor, { [weak self] result in
            let message: String
            switch result {
            case .success(let translation):
                message = translation
            case .failure(let error):
                message = "Translation failed. \(error.localizedDescription)"
            }
            self?.finish(message, requestID: requestID, near: cursor)
        }, { [weak self] in
            self?.clearRequest(requestID)
        })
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
