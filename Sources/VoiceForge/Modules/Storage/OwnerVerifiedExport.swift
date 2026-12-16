import Combine
import Foundation
import LocalAuthentication

/// Each export gets a new system-owned prompt. br0 never collects a Mac password.
@MainActor enum ExportOwnerAuthentication {
    static func verify() async throws {
        let prompt = Prompt()
        defer { prompt.invalidate() }
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await prompt.verify()
            try Task.checkCancellation()
        } onCancel: {
            Task { @MainActor in prompt.invalidate() }
        }
    }

    @MainActor private final class Prompt {
        private let context = LAContext()

        func verify() async throws {
            context.localizedCancelTitle = "Cancel export"
            context.touchIDAuthenticationAllowableReuseDuration = 0
            var error: NSError?
            guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
                throw ExportVerificationError.unavailable
            }
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                context.evaluatePolicy(.deviceOwnerAuthentication,
                    localizedReason: "Verify before copying all local conversations, notes and recordings.") { success, error in
                    if success { continuation.resume() }
                    else if let code = (error as? LAError)?.code,
                            [.userCancel, .systemCancel, .appCancel].contains(code) {
                        continuation.resume(throwing: ExportVerificationError.canceled)
                    } else {
                        continuation.resume(throwing: ExportVerificationError.notVerified)
                    }
                }
            }
        }

        func invalidate() { context.invalidate() }
    }
}

enum ExportVerificationError: LocalizedError {
    case canceled, unavailable, notVerified, changed, invalidDestination, insideLocalData

    var errorDescription: String? {
        switch self {
        case .canceled: "Export canceled. No files were copied."
        case .unavailable: "macOS verification is unavailable. Unlock your Mac, check its login password in System Settings, then try again. No files were copied."
        case .notVerified: "macOS couldn’t verify you. Try Export Local Data again and complete the system prompt. No files were copied."
        case .changed: "br0’s data changed while export was open. Start Export Local Data again. No files were copied."
        case .invalidDestination: "Choose an existing folder for the export. No files were copied."
        case .insideLocalData: "Choose a folder outside br0’s local data directory, such as Downloads. No files were copied."
        }
    }
}

/// Verify for one selected destination, immediately before copying.
/// Dependencies permit cancellation/race tests without showing any real system prompt.
@MainActor final class OwnerVerifiedExport: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var message = ""
    private let verify: @MainActor () async throws -> Void
    private var task: Task<Void, Never>?

    init(verify: @escaping @MainActor () async throws -> Void = { try await ExportOwnerAuthentication.verify() }) {
        self.verify = verify
    }

    @discardableResult
    func start(readiness: @escaping @MainActor () -> String?,
               revision: @escaping @MainActor () -> UUID,
               chooseDirectory: @escaping @MainActor () -> URL?,
               writeExport: @escaping @MainActor (URL) throws -> URL) -> Task<Void, Never>? {
        guard !isBusy else { return nil }
        if let reason = readiness() { message = reason; return nil }
        let expectedRevision = revision()
        isBusy = true
        message = "Choose where to save the export."
        task = Task { [weak self] in
            guard let self else { return }
            defer { isBusy = false; task = nil }
            do {
                try Task.checkCancellation()
                guard let directory = chooseDirectory() else { throw ExportVerificationError.canceled }
                try Task.checkCancellation()
                guard revision() == expectedRevision else { throw ExportVerificationError.changed }
                if let reason = readiness() { message = reason; return }
                message = "Verify with macOS to export your local data."
                try await verify()
                try Task.checkCancellation()
                guard revision() == expectedRevision else { throw ExportVerificationError.changed }
                if let reason = readiness() { message = reason; return }
                let destination = try writeExport(directory)
                message = "Exported to \(destination.path)"
            } catch is CancellationError {
                message = ExportVerificationError.canceled.localizedDescription
            } catch {
                message = error.localizedDescription
            }
        }
        return task
    }

    func cancel() {
        guard isBusy else { return }
        message = "Canceling export…"
        task?.cancel()
        // Keep the busy guard until the system's authentication callback settles.
    }

    static func validateDestination(_ directory: URL, localRoot: URL) throws {
        guard directory.isFileURL else { throw ExportVerificationError.invalidDestination }
        let values: URLResourceValues
        let resolved = directory.resolvingSymlinksInPath().standardizedFileURL
        do { values = try resolved.resourceValues(forKeys: [.isDirectoryKey]) }
        catch { throw ExportVerificationError.invalidDestination }
        guard values.isDirectory == true else {
            throw ExportVerificationError.invalidDestination
        }
        let destination = resolved.path
        let root = localRoot.resolvingSymlinksInPath().standardizedFileURL.path
        guard destination != root, !destination.hasPrefix(root + "/") else {
            throw ExportVerificationError.insideLocalData
        }
    }
}
