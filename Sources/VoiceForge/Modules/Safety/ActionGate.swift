import Foundation

/// Safety floor for any future acted-on operation, adopted from Freefall's
/// gate rules and adapted to BR0's principles: credential fields are never
/// acted on, and irreversible actions always need explicit confirmation.
/// A model statement can never satisfy this gate by itself.
enum ActionGate {
    enum Decision: Equatable {
        case allow
        case confirmRequired(reason: String)
        case deny(reason: String)
    }

    private static let confirmWords: Set<String> = [
        "send", "delete", "pay", "purchase", "buy", "publish", "post", "upload", "wipe", "format",
    ]

    static func decide(actionName: String, targetsCredentialField: Bool = false) -> Decision {
        if targetsCredentialField {
            return .deny(reason: "Credential fields are never acted on.")
        }
        let words = Set(
            actionName.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        )
        if let hit = confirmWords.first(where: { words.contains($0) }) {
            return .confirmRequired(reason: "“\(hit)” actions always need your confirmation first.")
        }
        return .allow
    }
}
