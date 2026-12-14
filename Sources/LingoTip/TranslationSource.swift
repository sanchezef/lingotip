import Foundation
import NaturalLanguage

enum TranslationSource: String, CaseIterable {
    case english = "en"
    case french = "fr"

    var displayName: String {
        switch self {
        case .english: return "English"
        case .french: return "French"
        }
    }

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
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first else { return nil }
        if let source = Self(rawValue: best.key.rawValue) { return source }

        // Short chat fragments can rank an unrelated language first with low confidence.
        guard best.value < 0.8 else { return nil }
        recognizer.reset()
        recognizer.languageConstraints = allCases.map { NLLanguage(rawValue: $0.rawValue) }
        recognizer.processString(sample)
        return recognizer.dominantLanguage.flatMap { Self(rawValue: $0.rawValue) }
    }
}
