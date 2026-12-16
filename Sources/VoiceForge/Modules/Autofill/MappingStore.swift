import Foundation

/// Kept mappings from user-accepted fills. Keyed by (bundle id, normalised label
/// evidence, field type) first, then (normalised label, field type) generically.
/// Saved only on explicit Keep after a user-accepted fill. Accepting alone never
/// writes it. Structured types only (name, email, phone, address parts, URL);
/// amounts excluded in slice 1.
@MainActor
final class MappingStore {
    private static let limit = 50

    let root: URL
    private var directory: URL { root.appendingPathComponent("Library", isDirectory: true) }
    private var fileURL: URL { directory.appendingPathComponent("Mapping.json") }

    // Flat array of entries: each has bundleID, normalizedLabel, fieldType rawString, value
    private var entries: [(bundleID: String, normalizedLabel: String, fieldTypeRaw: String, value: String)] = []

    init(root: URL = LocalStore.shared.root) { self.root = root }

    private func ensureDirectory() throws {
        let manager = FileManager.default
        if let attrs = try? manager.attributesOfItem(atPath: directory.path),
           attrs[.type] as? FileAttributeType != .typeDirectory { return }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
    }

    private func loadFromDisk() {
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else { return }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded: [[String: String]] = try? JSONDecoder().decode([[String: String]].self, from: data) else { return }
        for dict in decoded {
            if let bid = dict["bundleID"], let nl = dict["normalizedLabel"],
               let ft = dict["fieldType"], let val = dict["value"] {
                entries.append((bundleID: bid, normalizedLabel: nl, fieldTypeRaw: ft, value: val))
            }
        }
    }

    private func saveToDisk() throws {
        try ensureDirectory()
        let data = try JSONEncoder().encode(entries.map { ["bundleID": $0.bundleID, "normalizedLabel": $0.normalizedLabel, "fieldType": $0.fieldTypeRaw, "value": $0.value] })
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    /// Get the normalized label using FieldUnderstanding's normalization.
    private func normalizedLabel(_ label: String) -> String {
        label.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    func value(for bundleID: String, label: String, fieldType: AutofillFieldType) -> String? {
        let normLabel = normalizedLabel(label)

        // Try exact (bundle, label, type) first
        if let idx = entries.firstIndex(where: { $0.bundleID == bundleID
                                               && $0.normalizedLabel == normLabel
                                               && $0.fieldTypeRaw == fieldType.rawValue }) {
            return entries[idx].value
        }

        // Try generic (label, type) across all bundles
        if let idx = entries.firstIndex(where: { $0.normalizedLabel == normLabel
                                               && $0.fieldTypeRaw == fieldType.rawValue }) {
            return entries[idx].value
        }

        return nil
    }

    func recordKeep(bundleID: String, label: String, fieldType: AutofillFieldType, value: String) throws {
        let normLabel = normalizedLabel(label)

        // Remove any existing entry with same (bundle, label, type)
        entries.removeAll { $0.bundleID == bundleID
                           && $0.normalizedLabel == normLabel
                           && $0.fieldTypeRaw == fieldType.rawValue }

        // Insert at front
        entries.insert((bundleID: bundleID, normalizedLabel: normLabel, fieldTypeRaw: fieldType.rawValue, value: value), at: 0)

        // Enforce limit: drop oldest beyond limit
        if entries.count > MappingStore.limit {
            entries.removeLast(entries.count - MappingStore.limit)
        }

        try saveToDisk()
    }

    func deleteMapping(bundleID: String, label: String, fieldType: AutofillFieldType) throws {
        let normLabel = normalizedLabel(label)
        entries.removeAll { $0.bundleID == bundleID
                           && $0.normalizedLabel == normLabel
                           && $0.fieldTypeRaw == fieldType.rawValue }
        try saveToDisk()
    }

    func deleteAll() throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: fileURL.path) {
            try manager.removeItem(at: fileURL)
        }
        try? manager.removeItem(at: directory)
    }

    var count: Int { entries.count }
}
