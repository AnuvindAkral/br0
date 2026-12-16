import AppKit
import CoreGraphics

let expectedPath = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL.path
let bundleIdentifier = "com.speakez.app"
func packagedProcess() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        .first { $0.bundleURL?.standardizedFileURL.path == expectedPath }
}

let operation = CommandLine.arguments.dropFirst(2).first
if operation == "--check-launch" {
    if NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).contains(where: {
        $0.bundleURL?.standardizedFileURL.path != expectedPath
    }) {
        FileHandle.standardError.write(Data("Finish any active recording and quit the other copy of br0 or Saytuck before launching this build.\n".utf8))
        exit(1)
    }
    exit(0)
}

if operation == "--quit" {
    if let app = packagedProcess() {
        guard app.terminate() else {
            FileHandle.standardError.write(Data("Quit the running br0 build before replacing it.\n".utf8))
            exit(1)
        }
        let deadline = Date().addingTimeInterval(8)
        while !app.isTerminated && Date() < deadline {
            // Workspace termination notifications arrive on this run loop.
            // Sleeping the main thread can leave isTerminated stale after exit.
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        if !app.isTerminated { exit(1) }
    }
    exit(0)
}

let deadline = Date().addingTimeInterval(12)
repeat {
    if let app = packagedProcess(),
       let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
       windows.contains(where: { window in
           guard window[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
                 window[kCGWindowLayer as String] as? Int == 0,
                 let bounds = window[kCGWindowBounds as String] as? [String: Any],
                 let width = bounds["Width"] as? Double,
                 let height = bounds["Height"] as? Double else { return false }
           return width >= 390 && height >= 400
       }) {
        print("Verified on-screen br0 workspace (PID \(app.processIdentifier))")
        exit(0)
    }
    Thread.sleep(forTimeInterval: 0.2)
} while Date() < deadline
FileHandle.standardError.write(Data("br0 did not show its workspace within 12 seconds.\n".utf8))
exit(1)
