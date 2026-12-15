import Foundation
import NaturalLanguage

enum TranslationSource: String, CaseIterable {
    case english = "en"
    case french = "fr"
    case russian = "ru"

    var displayName: String {
        switch self {
        case .english: return "English"
        case .french: return "French"
        case .russian: return "Russian"
        }
    }

    var target: Self { self == .russian ? .english : .russian }

    static func detect(in text: String) -> Self? {
        // Link destinations do not provide useful language evidence for the surrounding message.
        let sample = text.replacingOccurrences(
            of: #"(?i)\b(?:https?://|www\.)[^\s<>()\[\]]+"#,
            with: " ",
            options: .regularExpression
        )
        guard sample.contains(where: \.isLetter) else { return nil }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        guard let best = hypotheses.max(by: { $0.value < $1.value }) else { return nil }
        if let source = Self(rawValue: best.key.rawValue) { return source }

        // Short chat fragments can rank an unrelated language first with low confidence.
        guard best.value < 0.8 else { return nil }
        if sample.range(of: #"\p{Cyrillic}"#, options: .regularExpression) != nil {
            return (hypotheses[.russian] ?? 0) >= 0.3 ? .russian : nil
        }
        recognizer.reset()
        recognizer.languageConstraints = [.english, .french]
        recognizer.processString(sample)
        return recognizer.dominantLanguage.flatMap { Self(rawValue: $0.rawValue) }
    }
}
