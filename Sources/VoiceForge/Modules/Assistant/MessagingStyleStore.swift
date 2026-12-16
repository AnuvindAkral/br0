import CryptoKit
import Foundation

/// Aggregate-only messaging style. Never stores names, raw draft text, or model output.
/// Per-person buckets are keyed by an irreversible hash; per-person guidance only
/// applies after three accepted samples, otherwise global style applies.
struct MessagingStyleStore: Codable, Equatable {
    enum WordBucket: String, Codable, Equatable {
        case short, medium, long
    }

    enum Opening: String, Codable, Equatable {
        case greeting, direct
    }

    enum SentenceBucket: String, Codable, Equatable {
        case short, medium, long
    }

    struct Sample: Codable, Equatable {
        var words: WordBucket
        var opening: Opening
        var list: Bool
        var emoji: Bool
        var sentence: SentenceBucket
        var language: ChatLanguageTag
    }

    static let sampleLimit = 8
    static let perPersonThreshold = 3
    static let perPersonLimit = 32
    private static let wordLimit = 400
    private static let characterLimit = 4_000

    private(set) var version: Int = 1
    private var samples: [Sample] = []
    private var people: [String: [Sample]] = [:]
    private var personOrder: [String] = []

    init() {}

    private enum CodingKeys: String, CodingKey {
        case version, samples, people, personOrder
    }

    private struct LegacySample: Decodable {
        let words: Int
        let greeting: Bool
        let list: Bool
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.version) {
            let decodedVersion = try container.decode(Int.self, forKey: .version)
            guard decodedVersion == 1 else {
                throw DecodingError.dataCorruptedError(forKey: .version, in: container,
                                                       debugDescription: "Unsupported messaging style version")
            }
            version = decodedVersion
            samples = Array((try container.decode([Sample].self, forKey: .samples)).suffix(Self.sampleLimit))
            let decodedPeople = try container.decodeIfPresent([String: [Sample]].self, forKey: .people) ?? [:]
            people = decodedPeople.mapValues { Array($0.suffix(Self.sampleLimit)) }
            personOrder = (try container.decodeIfPresent([String].self, forKey: .personOrder) ?? [])
                .filter { people[$0] != nil }
            for key in people.keys where !personOrder.contains(key) {
                personOrder.append(key)
            }
            while personOrder.count > Self.perPersonLimit {
                let evicted = personOrder.removeFirst()
                people[evicted] = nil
            }
        } else {
            let legacy = try container.decode([LegacySample].self, forKey: .samples)
            version = 1
            samples = Array(legacy.map(Self.migrate).suffix(Self.sampleLimit))
            people = [:]
            personOrder = []
        }
    }

    var personBucketCount: Int { people.count }

    func sampleCount(for person: String? = nil) -> Int {
        if let person {
            return people[Self.personKey(person)]?.count ?? 0
        }
        return samples.count
    }

    mutating func observe(text: String, language: ChatLanguageTag, confirmedPerson: String? = nil) {
        guard let sample = Self.makeSample(text: text, language: language) else { return }
        samples = Array((samples + [sample]).suffix(Self.sampleLimit))
        if let person = confirmedPerson?.trimmingCharacters(in: .whitespacesAndNewlines), !person.isEmpty {
            let key = Self.personKey(person)
            people[key] = Array(((people[key] ?? []) + [sample]).suffix(Self.sampleLimit))
            personOrder.removeAll { $0 == key }
            personOrder.append(key)
            while personOrder.count > Self.perPersonLimit {
                let evicted = personOrder.removeFirst()
                people[evicted] = nil
            }
        }
    }

    func guidance(for person: String? = nil) -> String {
        if let person, let bucket = people[Self.personKey(person)], bucket.count >= Self.perPersonThreshold {
            return Self.guidance(from: bucket)
        }
        return Self.guidance(from: samples)
    }

    mutating func reset(person: String) {
        let key = Self.personKey(person)
        people[key] = nil
        personOrder.removeAll { $0 == key }
    }

    mutating func resetAll() {
        samples = []
        people = [:]
        personOrder = []
    }

    private static func guidance(from list: [Sample]) -> String {
        guard list.count >= 2 else { return "" }
        let total = list.count
        let threshold = 2 * total
        var tips: [String] = []

        let wordCounts = counted(list.map(\.words))
        if let (bucket, _) = uniqueTop(wordCounts) {
            if bucket == .short { tips.append("Prefer short drafts.") }
            if bucket == .long { tips.append("Allow room for detail in drafts.") }
        }
        if list.filter({ $0.opening == .greeting }).count * 3 >= threshold {
            tips.append("Open with a greeting.")
        }
        if list.filter(\.list).count * 3 >= threshold {
            tips.append("Use bullets for multiple points.")
        }
        if list.filter(\.emoji).count * 3 >= threshold {
            tips.append("Emojis fit my usual chat style.")
        }
        let sentenceCounts = counted(list.map(\.sentence))
        if let (bucket, count) = uniqueTop(sentenceCounts), bucket == .short, count * 3 >= threshold {
            tips.append("Keep sentences short.")
        }

        let knownLanguages = list.map(\.language).filter { $0 != .unknown }
        if knownLanguages.count >= 2 {
            let languageCounts = counted(knownLanguages)
            if let (tag, count) = uniqueTop(languageCounts), count * 3 >= 2 * knownLanguages.count {
                switch tag {
                case .hinglishRoman:
                    tips.append("Match Hinglish roman when the chat is in Hinglish roman.")
                case .hindiScript:
                    tips.append("Match Hindi when the chat is in Hindi.")
                case .kannadaScript:
                    tips.append("Match Kannada when the chat is in Kannada.")
                case .kannadaRoman:
                    tips.append("Match Kannada roman when the chat is in Kannada roman.")
                case .mixed:
                    tips.append("Match my language mix.")
                case .english, .unknown:
                    break
                }
            }
        }
        return tips.joined(separator: " ")
    }

    private static func counted<T: Hashable>(_ values: [T]) -> [T: Int] {
        var counts: [T: Int] = [:]
        for value in values { counts[value, default: 0] += 1 }
        return counts
    }

    private static func uniqueTop<T: Hashable>(_ counts: [T: Int]) -> (T, Int)? {
        guard let maxValue = counts.values.max() else { return nil }
        let top = counts.filter { $0.value == maxValue }
        guard top.count == 1, let entry = top.first else { return nil }
        return (entry.key, entry.value)
    }

    private static func makeSample(text: String, language: ChatLanguageTag) -> Sample? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= characterLimit else { return nil }
        guard !value.contains(String(repeating: "\u{60}", count: 3)) else { return nil }
        let words = value.split(whereSeparator: \.isWhitespace).count
        guard (1...wordLimit).contains(words) else { return nil }
        let lines = value.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let first = lines.first { !$0.isEmpty } ?? ""
        let greeting = first.range(of: #"^(hey|hi|hello|hii|heyy|dear|namaste|namaskara|namaskaram)\b"#,
                                   options: [.regularExpression, .caseInsensitive]) != nil
        let listLines = lines.filter {
            $0.hasPrefix("- ") || $0.hasPrefix("• ") || $0.hasPrefix("* ")
        }
        let hasList = listLines.count >= 2
        let hasEmoji = value.unicodeScalars.contains { scalar in
            scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && scalar.value >= 0x1F000)
        }
        let sentenceParts = value.components(separatedBy: CharacterSet(charactersIn: ".!?।\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
        let sentenceCount = max(1, sentenceParts.count)
        let averageWords = Double(words) / Double(sentenceCount)
        let sentenceBucket: SentenceBucket = averageWords <= 8 ? .short : (averageWords <= 18 ? .medium : .long)
        let wordBucket: WordBucket = words <= 12 ? .short : (words <= 40 ? .medium : .long)
        return Sample(words: wordBucket, opening: greeting ? .greeting : .direct,
                      list: hasList, emoji: hasEmoji, sentence: sentenceBucket, language: language)
    }

    private static func migrate(_ legacy: LegacySample) -> Sample {
        let wordBucket: WordBucket = legacy.words <= 12 ? .short : (legacy.words <= 40 ? .medium : .long)
        return Sample(words: wordBucket, opening: legacy.greeting ? .greeting : .direct,
                      list: legacy.list, emoji: false, sentence: .medium, language: .unknown)
    }

    private static func personKey(_ person: String) -> String {
        let folded = person.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        let normalised = folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let digest = SHA256.hash(data: Data(("br0.messaging.person:" + normalised).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
