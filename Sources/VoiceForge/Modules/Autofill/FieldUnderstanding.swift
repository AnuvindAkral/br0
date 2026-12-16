import Foundation

/// One piece of label evidence read from the focused text field. The source tag
/// travels with the evidence so the suggestion chip can show exactly which label
/// BR0 read. Screen text is untrusted data: it may name a type, never a value.
struct FieldEvidence: Equatable, Sendable {
    let text: String
    let source: FieldEvidenceSource

    init(text: String, source: FieldEvidenceSource) {
        self.text = text
        self.source = source
    }
}

enum FieldEvidenceSource: String, Codable, Equatable, Sendable {
    case title
    case description
    case help
    case placeholder
    case ancestor
    case sibling
}

enum AutofillFieldRole: String, Codable, Equatable, Sendable {
    case textField
    case textArea
    case comboBox
    case other

    var isFillable: Bool {
        self == .textField || self == .textArea
    }
}

enum AutofillFieldType: String, Codable, Equatable, Sendable {
    case givenName = "given_name"
    case familyName = "family_name"
    case fullName = "full_name"
    case email
    case phone
    case addressLine = "address_line"
    case city
    case region
    case postalCode = "postal_code"
    case country
    case organisation
    case url
    case dateOfBirth = "date_of_birth"
    case amount
    case message
    case freeText = "free_text"
    case password
    case oneTimeCode = "one_time_code"
    case paymentCard = "payment_card"
    case pin
    case bankAccount = "bank_account"
    case securityQuestion = "security_question"
    case unknown

    /// Deny types are never sourced, suggested or filled. They exist so audit
    /// events and refusals can name the reason without storing the label.
    var isDenied: Bool {
        switch self {
        case .password, .oneTimeCode, .paymentCard, .pin, .bankAccount, .securityQuestion:
            true
        default:
            false
        }
    }
}

/// Deterministic field classification over extracted label strings. No
/// AppKit, no screen reads, no values: pure rules that can be tested directly.
/// Deny classification runs before every fill rule and wins over all of them.
enum FieldUnderstanding {
    private struct Rule: Sendable {
        let type: AutofillFieldType
        let phrases: [String]
    }

    private static let denyRules: [Rule] = [
        Rule(type: .oneTimeCode, phrases: [
            "one-time code", "one time code", "one-time password", "one time password",
            "verification code", "verification pin", "otp", "2fa", "two-factor", "two factor",
            "authenticator code", "authentication code",
        ]),
        Rule(type: .password, phrases: ["password", "passphrase", "pass word", "passcode"]),
        Rule(type: .paymentCard, phrases: [
            "cvv", "cvv2", "cvc", "card number", "credit card", "debit card",
            "card security code", "security code", "expiry", "expiry date", "expiration",
            "expiration date", "valid thru", "valid through",
        ]),
        Rule(type: .bankAccount, phrases: [
            "iban", "account number", "account no", "routing number", "sort code",
            "bank account", "swift code",
        ]),
        Rule(type: .securityQuestion, phrases: ["security question", "secret question", "recovery question"]),
    ]

    private static let fillRules: [Rule] = [
        Rule(type: .givenName, phrases: ["first name", "given name", "forename", "firstname"]),
        Rule(type: .familyName, phrases: ["last name", "family name", "surname", "lastname"]),
        Rule(type: .dateOfBirth, phrases: ["date of birth", "birth date", "birthday", "dob"]),
        Rule(type: .email, phrases: ["email address", "e-mail address", "email", "e-mail"]),
        Rule(type: .phone, phrases: [
            "phone number", "mobile number", "contact number", "telephone", "phone", "mobile", "cell",
        ]),
        Rule(type: .addressLine, phrases: [
            "street address", "address line 1", "address line", "address", "street",
        ]),
        Rule(type: .city, phrases: ["town or city", "city", "town", "suburb"]),
        Rule(type: .region, phrases: ["state or province", "province", "region", "state", "county"]),
        Rule(type: .postalCode, phrases: [
            "postal pin code", "postal code", "postcode", "pin code", "zip code", "zip",
        ]),
        Rule(type: .country, phrases: ["country", "nation"]),
        Rule(type: .organisation, phrases: [
            "company name", "company", "organisation", "organization", "employer", "business name",
        ]),
        Rule(type: .url, phrases: ["website", "web site", "homepage", "home page", "url"]),
        Rule(type: .amount, phrases: ["total amount", "amount", "total", "price", "cost", "currency"]),
        Rule(type: .message, phrases: [
            "tell us more", "additional information", "anything else", "message", "comment",
            "body", "notes", "feedback", "description",
        ]),
        Rule(type: .fullName, phrases: ["full name", "your name", "legal name", "display name", "name"]),
        Rule(type: .freeText, phrases: ["free text", "freeform", "free-form"]),
    ]

    /// Labels that look like real labels but carry no fillable identity meaning.
    private static let neutralPhrases = [
        "user name", "username", "screen name", "nickname", "search field", "search", "query",
    ]

    static func classify(evidence: [FieldEvidence], role: AutofillFieldRole) -> FieldClassification {
        let cleaned = evidence.compactMap { item -> (FieldEvidence, String)? in
            let text = normalize(item.text)
            guard !text.isEmpty else { return nil }
            return (item, text)
        }

        // A deny label anywhere in the evidence wins over every fill label and
        // over the structural role. It authorises nothing and only refuses.
        for (item, text) in cleaned {
            if let type = denyType(for: text) {
                return FieldClassification(type: type, label: label(for: item), labelSource: item.source)
            }
        }

        guard role.isFillable else {
            return FieldClassification(type: .unknown, label: nil, labelSource: nil)
        }

        for (item, text) in cleaned {
            if let type = fillType(for: text) {
                return FieldClassification(type: type, label: label(for: item), labelSource: item.source)
            }
        }

        if role == .textArea {
            let first = cleaned.first
            return FieldClassification(type: .freeText,
                                       label: first.map { label(for: $0.0) },
                                       labelSource: first?.0.source)
        }
        return FieldClassification(type: .unknown, label: nil, labelSource: nil)
    }

    /// Trimmed, lowercased, case-, width- and diacritic-folded, whitespace collapsed.
    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func label(for evidence: FieldEvidence) -> String {
        evidence.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func denyType(for text: String) -> AutofillFieldType? {
        if containsPinDenial(text) { return .pin }
        for rule in denyRules {
            if rule.phrases.contains(where: { contains(text, $0) }) { return rule.type }
        }
        return nil
    }

    private static func fillType(for text: String) -> AutofillFieldType? {
        if neutralPhrases.contains(where: { contains(text, $0) }) { return nil }
        for rule in fillRules {
            if rule.phrases.contains(where: { contains(text, $0) }) { return rule.type }
        }
        return nil
    }

    /// A naked PIN is a credential. "PIN code" is the postal code in Indian
    /// forms, so it stays fillable unless a card context precedes it.
    private static func containsPinDenial(_ text: String) -> Bool {
        guard contains(text, "pin") else { return false }
        guard contains(text, "pin code") else { return true }
        let cardContext = ["atm", "card", "debit", "credit", "bank", "sim", "login"]
        return cardContext.contains { contains(text, $0) }
    }

    private static func contains(_ text: String, _ phrase: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        let pattern = "(?<![a-z0-9])\(escaped)(?![a-z0-9])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}

struct FieldClassification: Equatable, Sendable {
    let type: AutofillFieldType
    let label: String?
    let labelSource: FieldEvidenceSource?

    var isDenied: Bool { type.isDenied }
}
