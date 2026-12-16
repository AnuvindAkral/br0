import Foundation

struct EmailDraftHandoff: Equatable, Sendable {
    static let maximumURLBytes = 24 * 1024

    var recipient = ""
    var subject = ""
    var body: String

    init(reviewedText: String) {
        body = reviewedText
        let lineEnd = reviewedText.firstIndex(where: \.isNewline) ?? reviewedText.endIndex
        let firstLine = String(reviewedText[..<lineEnd])
        let prefixes = ["Subject:", "**Subject:**"]
        guard let prefix = prefixes.first(where: { firstLine.lowercased().hasPrefix($0.lowercased()) }) else { return }
        subject = String(firstLine.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        guard lineEnd != reviewedText.endIndex else { body = ""; return }
        body = String(reviewedText[reviewedText.index(after: lineEnd)...])
        if body.first?.isNewline == true { body.removeFirst() }
    }

    func composeURL() throws -> URL {
        guard recipient.rangeOfCharacter(from: .newlines) == nil,
              subject.rangeOfCharacter(from: .newlines) == nil else {
            throw HandoffError.headerNewline
        }
        guard recipient.utf8.count + subject.utf8.count + body.utf8.count <= Self.maximumURLBytes else {
            throw HandoffError.tooLong
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "mail.google.com"
        components.path = "/mail/"
        components.queryItems = [
            URLQueryItem(name: "view", value: "cm"),
            URLQueryItem(name: "fs", value: "1"),
            URLQueryItem(name: "to", value: recipient),
            URLQueryItem(name: "su", value: subject),
            URLQueryItem(name: "body", value: body),
        ]
        // Preserve literal plus signs when Gmail interprets query parameters as form data.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw HandoffError.invalidURL }
        guard url.absoluteString.utf8.count <= Self.maximumURLBytes else { throw HandoffError.tooLong }
        return url
    }

    var copyText: String {
        var headers: [String] = []
        if !recipient.isEmpty { headers.append("To: \(recipient)") }
        if !subject.isEmpty { headers.append("Subject: \(subject)") }
        return headers.isEmpty ? body : headers.joined(separator: "\n") + "\n\n" + body
    }

    enum HandoffError: LocalizedError {
        case headerNewline, tooLong, invalidURL

        var errorDescription: String? {
            switch self {
            case .headerNewline: "Keep To and Subject on one line. You can still copy the email."
            case .tooLong: "This email is too long for a Gmail link. Copy it and paste it into Gmail."
            case .invalidURL: "Couldn’t create a Gmail link. Copy the email and paste it into Gmail."
            }
        }
    }
}
