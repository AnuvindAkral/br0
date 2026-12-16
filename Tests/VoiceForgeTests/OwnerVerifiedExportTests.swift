import Foundation
import Testing
@testable import VoiceForge

@Suite @MainActor struct OwnerVerifiedExportTests {
    private let folder = URL(fileURLWithPath: "/example/br0-backups")

    @Test func everyExportNeedsFreshVerificationImmediatelyBeforeWriting() async {
        var steps: [String] = []
        let revision = UUID()
        let flow = OwnerVerifiedExport { steps.append("verify") }
        for _ in 0..<2 {
            let run = flow.start(readiness: { nil }, revision: { revision }, chooseDirectory: {
                steps.append("choose")
                return folder
            }, writeExport: { target in steps.append("write"); return target })
            #expect(flow.isBusy)
            await run?.value
            #expect(!flow.isBusy)
        }
        #expect(steps == ["choose", "verify", "write", "choose", "verify", "write"])
    }

    @Test func cancellationOrFailedVerificationNeverWrites() async {
        for failure in [ExportVerificationError.canceled, .unavailable, .notVerified] {
            let flow = OwnerVerifiedExport { throw failure }
            let revision = UUID()
            var wrote = false
            await flow.start(readiness: { nil }, revision: { revision }, chooseDirectory: { folder },
                             writeExport: { url in wrote = true; return url })?.value
            #expect(!wrote)
            #expect(flow.message == failure.localizedDescription)
        }
    }

    @Test func dismissingPickerOrCancelingPendingRequestDoesNotAuthenticate() async {
        var checks = 0
        var writes = 0
        let flow = OwnerVerifiedExport { checks += 1 }
        let revision = UUID()
        await flow.start(readiness: { nil }, revision: { revision }, chooseDirectory: { nil },
                         writeExport: { url in writes += 1; return url })?.value
        func request() -> Task<Void, Never>? {
            flow.start(readiness: { nil }, revision: { revision }, chooseDirectory: { folder },
                       writeExport: { url in writes += 1; return url })
        }
        let pending = request()
        #expect(request() == nil)
        flow.cancel()
        await pending?.value
        #expect(checks == 0 && writes == 0 && !flow.isBusy)
    }

    @Test func captureOrDeletionDuringVerificationInvalidatesExport() async {
        for reset in [false, true] {
            var revision = UUID()
            var busy = false
            var writes = 0
            let flow = OwnerVerifiedExport {
                if reset { revision = UUID() } else { busy = true }
            }
            await flow.start(readiness: { busy ? "Recording started" : nil },
                             revision: { revision }, chooseDirectory: { folder },
                             writeExport: { url in writes += 1; return url })?.value
            #expect(writes == 0)
            #expect(flow.message == (reset ? ExportVerificationError.changed.localizedDescription : "Recording started"))
        }
    }

    @Test func bulkExportCannotCopyItsDestinationBackIntoItself() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let owned = directory.appendingPathComponent("data")
        let descendant = owned.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: descendant, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let alias = directory.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: descendant)
        for target in [owned, descendant, alias] {
            #expect(throws: ExportVerificationError.self) {
                try OwnerVerifiedExport.validateDestination(target, localRoot: owned)
            }
        }
        try OwnerVerifiedExport.validateDestination(directory, localRoot: owned)
    }
}
