import Foundation

struct LocalStore {
    let root: URL
    private var recovery: URL { root.appendingPathComponent("Recovery", isDirectory: true) }
    private var assistant: URL { root.appendingPathComponent("Assistant", isDirectory: true) }
    private var ownedDirectories: [URL] {
        ["Recovery", "Recordings", "CaptureReceipts", "Assistant", "Library", "MeetingAssist", "MeetingCheckpoints", "Projects", "Clipboard", "RunTimings", "AmbientWatch"].map { root.appendingPathComponent($0, isDirectory: true) }
    }
    static let shared = LocalStore(root: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SpeakEZ", isDirectory: true))

    func save(name: String, content: String) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let url = root.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func entries() -> [URL] { list(root).filter { $0.pathExtension.lowercased() == "md" } }
    func recoveryEntries() -> [URL] { list(recovery) }

    func recordingsFolder() throws -> URL {
        let folder = root.appendingPathComponent("Recordings", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for url in [root, folder] {
            guard try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory else {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        return folder
    }

    func prepareRecoveryDirectory() throws -> URL {
        try FileManager.default.createDirectory(at: recovery, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return recovery
    }

    func keepRecording(_ url: URL, prefix: String) throws -> URL {
        _ = try prepareRecoveryDirectory()
        let parent = try url.deletingLastPathComponent().resourceValues(forKeys: [.fileResourceIdentifierKey])
        let recoveryValues = try recovery.resourceValues(forKeys: [.fileResourceIdentifierKey])
        if let identifier = parent.fileResourceIdentifier as? NSObject,
           let recoveryIdentifier = recoveryValues.fileResourceIdentifier,
           identifier.isEqual(recoveryIdentifier) { return url }
        let destination = recovery.appendingPathComponent("\(prefix)-\(UUID().uuidString)").appendingPathExtension(url.pathExtension)
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }

    func deleteAll() throws {
        for url in entries() { try FileManager.default.removeItem(at: url) }
        for directory in ownedDirectories where FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    @MainActor
    func export(to directory: URL, preferences: [String: String] = [:], database: SQLiteStore? = nil) throws -> URL {
        let fm = FileManager.default
        let destination = directory.appendingPathComponent("br0 Export \(UUID().uuidString.prefix(8))", isDirectory: true)
        try fm.createDirectory(at: destination, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            for url in entries() { try fm.copyItem(at: url, to: destination.appendingPathComponent(url.lastPathComponent)) }
            for folder in ownedDirectories where fm.fileExists(atPath: folder.path) {
                let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else { throw CocoaError(.fileReadCorruptFile) }
                try fm.copyItem(at: folder, to: destination.appendingPathComponent(folder.lastPathComponent))
            }
            if !preferences.isEmpty {
                try JSONEncoder().encode(preferences).write(to: destination.appendingPathComponent("preferences.json"), options: .atomic)
            }
            try (database ?? SQLiteStore.shared).backupIfPresent(to: destination.appendingPathComponent("speakez.db"))
            return destination
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
    }

    private func list(_ directory: URL) -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return urls.compactMap { url -> (URL, Date)? in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return (url, values.creationDate ?? .distantPast)
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }
}
