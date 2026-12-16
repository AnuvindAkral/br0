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

    // MARK: - Freefall Deny-Text Regex Set (gate.py:129-133)
    /// Patterns that always deny — never attempt these actions programmatically
    private static let denyTextPatterns: [String] = [
        // Destructive system operations
        "rm -rf", "sudo", "mkfs", "dd if=", "fork bomb ":(){",
        // Disk/partition operations
        "diskutil erase", "csrutil disable", "bcdedit /w/Remove-Item/…",
        "format-volume", "sc delete", "reg delete|import|restore",
        "vssadmin delete", "encoded-command",
        // Cloud/execution via curl/wget
        "(curl|wget) … | (env|xargs|nohup|…)?(ba|z|…sh|fish|$SHELL)",
        "sh -c \"$(curl …)\"",
        // Windows variants
        "del/rd/diskpart/shutdown/taskkill/",
        "bcdedit/cipher /w/Remove-Item/…",
        "format-volume", "sc delete|reg delete|reg import|restore",
        "vssadmin delete",
        // General dangerous patterns
        "diskutil erase",
        // Encoded commands
        "base64",
    ]

    // MARK: - Freefall Confirm/Send/Close/Safe Combo Sets (gate.py:160-196,261-289)
    /// Combinations that always need explicit confirmation
    private static let confirmCombos: Set<Set<String>> = [
        ["cmd", "delete"],          // Cmd+delete
        ["cmd", "shift", "delete"], // Cmd+Shift+delete
        ["cmd", "option", "delete"],// Cmd+Option+delete
        ["cmd", "return"],          // Cmd+return
        ["cmd", "shift", "d"],      // Cmd+shift+d
        ["ctrl", "return"],         // Ctrl+return (Windows)
        ["cmd", "q"],               // Cmd+q (quit)
        ["cmd", "w"],               // Cmd+w (close)
        ["alt", "F4"],              // Alt+F4 (Windows)
        ["ctrl", "F4"],             // Ctrl+F4 (Windows)
        ["ctrl", "W"],              // Ctrl+W (close)
        ["shift", "forwarddelete"],// Shift+forwarddelete
    ]

    // MARK: - Freefall Risk Verbs (gate.py:290)
    /// Verbs that trigger risk checking
    private static let riskVerbs: Set<String> = [
        "click", "double", "drag", "type", "press", "el_press", "el_type", "open",
    ]

    // MARK: - Floor Targeting (gate.py:579-594)
    /// Elements that trigger floor when matched with risky names
    private static let backsOutPatterns: Set<String> = [
        "Cancel", "No", "Back", "Close",
    ]

    // MARK: - Fast Path Exclusion Set (fast_name_ok:382-403)
    /// Patterns that always bypass fast path
    private static let fastPathExclusions: Set<String> = [
        "password", "passcode", "pin", "otp", "2fa", "two-factor",
        "credit", "card", "cvv", "ssn", "tax", "iban",
    ]

    // MARK: - Decision Thresholds
    private static let riskThreshold: Double = 0.6
    private static let confirmTimeoutS: TimeInterval = 2.5

    // MARK: - Decision Logic

    static func decide(actionName: String, targetsCredentialField: Bool = false,
                      containsCombo: Set<String>? = nil) -> Decision {
        // 1. Always deny credential fields first
        if targetsCredentialField {
            return .deny(reason: "Credential fields are never acted on.")
        }

        // 2. Check for confirm combos (cmd+delete, cmd+return, etc.)
        if let combo = containConfirmCombo(containsCombo ?? Set<String>()) {
            return .confirmRequired(reason: confirmComboReason(combo))
        }

        // 3. Check deny-text patterns (rm -rf, sudo, mkfs, etc.)
        if containsDenyPattern(actionName) {
            return .deny(reason: "This action is blocked for safety.")
        }

        // 4. Check risk verbs and apply risk scoring
        let words = Set(
            actionName.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        )
        let riskHits = words.intersection(riskVerbs)
        
        if !riskHits.isEmpty {
            // Risky action — may need confirmation based on content
            let riskLevel = riskLevel(for: words)
            if riskLevel >= 3 {
                return .confirmRequired(reason: "This action carries risk. Confirm to proceed?")
            }
            return .allow
        }

        // 5. Check for sensitive field stems (password, banking, etc.)
        if containsSensitiveStem(actionName) {
            return .deny(reason: "Sensitive fields are never read or acted on.")
        }

        // 6. Default allow
        return .allow
    }

    // MARK: - Helper Methods

    /// Check if action contains a confirmed combo
    private static func containConfirmCombo(_ combo: Set<String>) -> Set<String>? {
        for confirmed in confirmCombos {
            if confirmed.isSubset(of: combo) || combo.isSubset(of: confirmed) {
                return confirmed
            }
        }
        return nil
    }

    /// Generate reason string for confirm combo
    private static func confirmComboReason(_ combo: Set<String>) -> String {
        let names: [Set<String>: String] = [
            ["cmd", "delete"]: "Cmd+delete always needs confirmation",
            ["cmd", "shift", "delete"]: "Cmd+Shift+delete always needs confirmation",
            ["cmd", "option", "delete"]: "Cmd+Option+delete always needs confirmation",
            ["cmd", "return"]: "Cmd+return always needs confirmation",
            ["cmd", "shift", "d"]: "Cmd+Shift+d always needs confirmation",
            ["ctrl", "return"]: "Ctrl+return always needs confirmation (Windows)",
            ["cmd", "q"]: "Cmd+q always needs confirmation (quit)",
            ["cmd", "w"]: "Cmd+w always needs confirmation (close)",
            ["alt", "F4"]: "Alt+F4 always needs confirmation (Windows)",
            ["ctrl", "F4"]: "Ctrl+F4 always needs confirmation (close)",
            ["ctrl", "W"]: "Ctrl+W always needs confirmation (close)",
            ["shift", "forwarddelete"]: "Shift+forwarddelete always needs confirmation",
        ]
        return names[combo, default: "Action requires confirmation"]
    }

    /// Check if action matches deny-text patterns (gate.py:129-133)
    private static func containsDenyPattern(_ actionName: String) -> Bool {
        let lower = actionName.lowercased()
        for pattern in denyTextPatterns {
            if lower.contains(pattern.lowercased()) {
                return true
            }
        }
        return false
    }

    /// Check if action contains sensitive field stems
    private static func containsSensitiveStem(_ actionName: String) -> Bool {
        let lower = actionName.lowercased()
        return fastPathExclusions.contains { lower.contains($0.lowercased()) }
    }

    /// Compute risk level based on word overlap with RISKY list
    /// (gate.py:196-210, readings():184-189 NFKC-folded, etc.)
    private static func riskLevel(_ words: Set<String>) -> Int {
        let riskyList: Set<String> = [
            "send", "submit", "reply", "forward", "publish", "post", "tweet", "delete",
            "remove", "erase", "trash", "uninstall", "format", "rm -rf", "drop table",
            "buy", "payments", "checkout", "order", "transfer", "payments", "checkout",
            "order", "pay", "paynow", "payment", "payment", "checkout", "spend",
        ]
        let overlap = words.intersection(riskyList)
        return riskyList.count > 0 ? min(overlap.count, 4) : 0
    }
}

// MARK: - Convenience Extensions

extension Set where Element: StringProtocol {
    /// Returns `true` if every element of `self` is contained in `other`.
    func isSubset(of other: Set) -> Bool {
        return self.allSatisfy { other.contains($0) }
    }
}
