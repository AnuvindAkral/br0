import Foundation
import NaturalLanguage

enum ChatLanguageTag: String, Codable, CaseIterable, Sendable {
    case english
    case hinglishRoman = "hinglish-roman"
    case hindiScript = "hindi-script"
    case kannadaScript = "kannada-script"
    case kannadaRoman = "kannada-roman"
    case mixed
    case unknown

    var label: String {
        switch self {
        case .english: "English"
        case .hinglishRoman: "Hinglish (roman)"
        case .hindiScript: "Hindi"
        case .kannadaScript: "Kannada"
        case .kannadaRoman: "Kannada (roman)"
        case .mixed: "Mixed language"
        case .unknown: "Unknown"
        }
    }
}

struct ChatLanguageDetection: Equatable, Sendable {
    let tag: ChatLanguageTag
    let confidence: Double
}

/// Deterministic script-first language tag for one chat excerpt.
/// Script decides Hindi and Kannada; Latin text uses small roman wordlists and
/// NLLanguageRecognizer only as an English cross-check.
enum ChatLanguageClassifier {
    private static let inputLimit = 4_000
    private static let romanShareThreshold = 0.25

    private static let hinglishWords: Set<String> = [
        "kal", "aaj", "abhi", "ab", "shaam", "sham", "subah", "raat", "din",
        "ko", "se", "mein", "ka", "ki", "ke", "kya", "kaise", "kaisa", "kyun", "kyon",
        "hai", "hain", "ho", "hoon", "tha", "thi", "nahi", "nahin", "haan",
        "theek", "thik", "chalo", "chal", "milte", "milna", "mile", "chai", "peete", "peena",
        "yaar", "bhai", "didi", "bhaiya", "achha", "accha", "matlab", "kuch", "bahut", "thoda",
        "waqt", "samay", "ghar", "kaam", "paisa", "batao", "suno", "dost", "khana", "paani", "pani",
        "mera", "meri", "mere", "tera", "teri", "tere", "tum", "tumhara", "aap", "aapka",
        "hum", "humara", "woh", "yeh", "ye", "jo", "bhi", "toh", "phir", "fir",
        "kab", "kahan", "idhar", "udhar", "upar", "neeche", "andar", "bahar", "jaldi",
        "aana", "jaana", "karna", "karo", "kar", "raha", "rahi", "rahe", "gaya", "gayi", "gaye",
        "liya", "diya", "mila", "bhejo", "bhej", "dekho", "dekh", "baat", "baad", "pehle",
        "liye", "saath", "alag", "sahi", "galat", "pyaar", "khush", "mast", "mazaa", "maza",
        "bilkul", "zaroor", "shayad", "pakka", "rukho", "ruko", "samajh", "samjha", "bolo", "bol",
        "kholo", "khol", "band", "chalu", "zyada", "kam", "bada", "chhota", "naya", "purana",
        "saal", "mahina", "hafta", "somvar", "mangalvar", "budhvar", "guruvar", "shukravar",
        "shanivar", "ravivar", "haanji", "nahinji", "ji", "arre", "arey", "oye",
    ]

    private static let romanKannadaWords: Set<String> = [
        "naale", "nale", "sanje", "beligge", "madhyahna", "ratri",
        "aagona", "agona", "aagide", "agide", "aayta", "ayta", "aaytu", "aytu", "aagbeku", "agbeku",
        "madona", "maadona", "madta", "maadta", "madti", "maadti", "maadu", "madu", "madi", "maadi",
        "kudiyona", "kudi", "kudidvi", "yaake", "yake", "enu", "yen", "yaaru", "yaru",
        "hegidya", "hegiddiya", "hegidira", "chennagide", "chennag", "illa", "ide", "iddini", "idini",
        "beku", "beda", "banni", "hogona", "hogi", "bartha", "bartini", "bartira",
        "sigona", "sigon", "siga", "tumba", "thumba", "swalpa", "svalpa", "sari", "sare", "saru",
        "kane", "kano", "magu", "mane", "ooru", "oorige", "keli", "helu", "helona", "heli",
        "hegidu", "nodona", "nodi", "nodu", "naanu", "nanu", "neenu", "ninu", "avanu", "ivanu",
        "avaru", "ivaru", "namma", "nimma", "yella", "ella", "ellige", "alli", "illi",
        "aaga", "iga", "aamele", "aamela", "kelsa", "kelasa", "oota", "ootakke", "tindi",
        "sneha", "preeti", "kusala", "kushala", "baha", "baa", "bale", "kare", "kari",
        "saaku", "saku", "sakath", "guru", "hegidare", "maadidvi", "aaythu",
    ]

    static func classify(_ text: String) -> ChatLanguageDetection {
        let clipped = String(text.prefix(inputLimit))
        var devanagari = 0
        var kannada = 0
        var latin = 0
        var otherLetters = 0
        for scalar in clipped.unicodeScalars {
            let value = scalar.value
            if (0x0900...0x097F).contains(value) || (0xA8E0...0xA8FF).contains(value) {
                devanagari += 1
            } else if (0x0C80...0x0CFF).contains(value) {
                kannada += 1
            } else if isLatinLetter(scalar) {
                latin += 1
            } else if scalar.properties.isAlphabetic {
                otherLetters += 1
            }
        }
        let total = devanagari + kannada + latin + otherLetters
        guard total > 0 else { return ChatLanguageDetection(tag: .unknown, confidence: 0) }

        if devanagari > 0 && kannada > 0 {
            let share = Double(devanagari + kannada) / Double(total)
            return ChatLanguageDetection(tag: .mixed, confidence: max(0.5, share))
        }
        if devanagari > 0 {
            let nonDeva = total - devanagari
            if latin >= 3 && Double(latin) / Double(total) >= 0.15 {
                return ChatLanguageDetection(tag: .mixed, confidence: Double(latin) / Double(total))
            }
            return ChatLanguageDetection(tag: .hindiScript,
                                         confidence: nonDeva == 0 ? 1 : Double(devanagari) / Double(total))
        }
        if kannada > 0 {
            let nonKannada = total - kannada
            if latin >= 3 && Double(latin) / Double(total) >= 0.15 {
                return ChatLanguageDetection(tag: .mixed, confidence: Double(latin) / Double(total))
            }
            return ChatLanguageDetection(tag: .kannadaScript,
                                         confidence: nonKannada == 0 ? 1 : Double(kannada) / Double(total))
        }
        if otherLetters > latin {
            return ChatLanguageDetection(tag: .mixed, confidence: Double(otherLetters) / Double(total))
        }

        let tokens = latinTokens(clipped)
        guard !tokens.isEmpty else { return ChatLanguageDetection(tag: .unknown, confidence: 0) }
        let hiHits = tokens.filter { hinglishWords.contains($0) }.count
        let knHits = tokens.filter { romanKannadaWords.contains($0) }.count
        let tokenCount = Double(tokens.count)
        let hiRatio = Double(hiHits) / tokenCount
        let knRatio = Double(knHits) / tokenCount

        if hiHits >= 2 && knHits >= 2 && hiRatio >= romanShareThreshold && knRatio >= romanShareThreshold {
            return ChatLanguageDetection(tag: .mixed, confidence: max(hiRatio, knRatio))
        }
        if knHits >= 2 && knRatio >= romanShareThreshold && knHits >= hiHits {
            return ChatLanguageDetection(tag: .kannadaRoman, confidence: min(1, 0.5 + 0.5 * knRatio))
        }
        if hiHits >= 2 && hiRatio >= romanShareThreshold {
            return ChatLanguageDetection(tag: .hinglishRoman, confidence: min(1, 0.5 + 0.5 * hiRatio))
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(clipped)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        if recognizer.dominantLanguage == .english {
            let share = hypotheses[.english] ?? 0.6
            return ChatLanguageDetection(tag: .english, confidence: max(0.55, min(1, share)))
        }
        if let dominant = recognizer.dominantLanguage, let share = hypotheses[dominant], share >= 0.4 {
            return ChatLanguageDetection(tag: .unknown, confidence: share)
        }
        return ChatLanguageDetection(tag: .unknown, confidence: 0)
    }

    static func tag(_ text: String) -> ChatLanguageTag {
        classify(text).tag
    }

    private static func isLatinLetter(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x0041...0x005A).contains(value) || (0x0061...0x007A).contains(value)
            || (0x00C0...0x024F).contains(value) || (0x1E00...0x1EFF).contains(value)
    }

    private static func latinTokens(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var tokens: [String] = []
        var current = ""
        for ch in folded {
            if ch.isLetter {
                current.append(ch)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}
