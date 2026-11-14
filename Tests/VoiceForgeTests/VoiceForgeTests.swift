import XCTest
@testable import VoiceForge

final class IntegrityGuardTests: XCTestCase {
    func testNumbersPreserved() {
        XCTAssertFalse(IntegrityGuard.changedEntities(original: "I can join at 3, make that 4.", rewritten: "I can join at 4."))
        // numbers changed -> true
        XCTAssertTrue(IntegrityGuard.changedEntities(original: "I can join at 3.", rewritten: "I can join at 5."))
    }
    func testCleanRemovesFiller() {
        let out = VoiceDNAEngine.clean("um so I think this works")
        XCTAssertTrue(out.hasPrefix("So") || out.hasPrefix("I"))
    }
}
EOF