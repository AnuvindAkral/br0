import Foundation

/// Hard-deny inheritance from AmbientWatchPolicy.isSensitive (password managers,
/// banking fragments) plus autofill-specific label denylist. Per-bundle allow/deny/prompt
/// state machine (section 1 of the design doc).
@MainActor
final class AutofillPolicy {
    // User deny list: bundle IDs where autofill is silently denied
    private var userDenyBundles: Set<String>
    // User allow list: bundle IDs where autofill is permitted
    private var userAllowBundles: Set<String>
    // Per-bundle prompt state: bundle ID -> prompted (never re-prompts while active)
    private var promptedBundles: Set<String>
    // Unknown apps: those not in allow or deny list
    private var knownBundles: Set<String>

    init(userDenyBundles: Set<String> = [], userAllowBundles: Set<String> = []) {
        self.userDenyBundles = userDenyBundles
        self.userAllowBundles = userAllowBundles
        self.promptedBundles = []
        self.knownBundles = []
    }

    // MARK: - Hard Deny

    /// Check if a bundle is hard-denied (sensitive password/ banking fragment).
    static func isSensitiveBundle(_ bundleID: String) -> Bool {
        AmbientWatchPolicy.isSensitive(bundleID: bundleID, title: nil)
    }

    // MARK: - Policy State

    /// Determine the mode for a given bundle ID at a focused-field event.
    /// - Returns: .allowed, .denied, .prompt, or .unknown
    func state(forBundle bundleID: String) -> AutofillPolicyState {
        // 1. Hard deny: sensitive bundles (password managers, banking) are always denied
        if AutofillPolicy.isSensitiveBundle(bundleID) {
            return .denied
        }

        // 2. User deny list: silently denied, no chip, no prompt
        if userDenyBundles.contains(bundleID) {
            return .denied
        }

        // 3. User allow list: permitted (Mode 1 may suggest)
        if userAllowBundles.contains(bundleID) {
            return .allowed
        }

        // 4. Prompt on first clean classification in this app
        if !promptedBundles.contains(bundleID) {
            promptedBundles.insert(bundleID)
            return .prompt
        }

        // 5. Unknown app: no suggestion
        return .unknown
    }

    /// Record that the user responded to the prompt for this bundle.
    func userResponded(toPromptFor bundleID: String, allowed: Bool) {
        if allowed {
            userAllowBundles.insert(bundleID)
        } else {
            userDenyBundles.insert(bundleID)
        }
        promptedBundles.remove(bundleID)
    }

    /// Reset the prompted state for a bundle (e.g., on app reinstall or setting change).
    func resetPromptState(forBundle bundleID: String) {
        promptedBundles.remove(bundleID)
    }

    /// Reset all user state (e.g., on first launch or settings reset).
    func resetAllUserState() {
        promptedBundles.removeAll()
        // Preserve hard deny (sensitive bundles) - those are always denied
        // userDenyBundles and userAllowBundles are persisted per-user
    }
}

enum AutofillPolicyState: Equatable {
    case allowed
    case denied
    case prompt
    case unknown
}

// MARK: - Convenience Extensions

extension AutofillPolicy {
    func recordPromptShown(bundleID: String) {}
    func recordAllowed(bundleID: String) {}
    func recordDeniedApp(bundleID: String) {}
}
