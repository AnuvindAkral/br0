import Foundation
import Testing
@testable import VoiceForge

@Suite @MainActor struct ProfileStoreTests {
    private func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("br0.Profile.\(UUID().uuidString)", isDirectory: true)
    }

    @Test func roundTripTrimsAndDerivesFullName() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProfileStore(root: root)
        var fields = ProfileFields()
        fields.givenName = "  Anuvind "
        fields.familyName = " Akral "
        fields.email = " anuvind@example.com "
        fields.phone = " +91 98765 43210 "
        fields.addressLine = " 12 Example Road "
        fields.city = " Bengaluru "
        fields.region = " Karnataka "
        fields.postalCode = " 560001 "
        fields.country = " India "
        fields.organisation = " br0 "
        try store.save(fields)
        let loaded = try store.load()
        #expect(loaded.givenName == "Anuvind")
        #expect(loaded.familyName == "Akral")
        #expect(loaded.fullName == "Anuvind Akral")
        #expect(loaded.email == "anuvind@example.com")
        #expect(loaded.phone == "+91 98765 43210")
        #expect(loaded.addressLine == "12 Example Road")
        #expect(loaded.city == "Bengaluru")
        #expect(loaded.region == "Karnataka")
        #expect(loaded.postalCode == "560001")
        #expect(loaded.country == "India")
        #expect(loaded.organisation == "br0")
    }

    @Test func rejectsNewlinesOverlongValuesAndMalformedEmailOrPhone() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProfileStore(root: root)
        var fields = ProfileFields()
        fields.givenName = "Anuvind\nAkral"
        #expect(throws: ProfileStore.StoreError.self) { try store.save(fields) }
        fields = ProfileFields()
        fields.givenName = String(repeating: "a", count: ProfileStore.nameLimit + 1)
        #expect(throws: ProfileStore.StoreError.self) { try store.save(fields) }
        fields = ProfileFields()
        fields.email = "not an email"
        #expect(throws: ProfileStore.StoreError.self) { try store.save(fields) }
        fields = ProfileFields()
        fields.phone = "call me"
        #expect(throws: ProfileStore.StoreError.self) { try store.save(fields) }
    }

    @Test func deleteFieldAndDeleteAllRemoveStoredData() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProfileStore(root: root)
        var fields = ProfileFields()
        fields.givenName = "Anuvind"
        fields.city = "Bengaluru"
        try store.save(fields)
        try store.delete(.givenName)
        #expect(try store.load().givenName.isEmpty)
        #expect(try store.load().city == "Bengaluru")
        try store.deleteAll()
        #expect(try store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test func filesAreOwnerOnlyAndCorruptOrNewerDocumentsAreRefused() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProfileStore(root: root)
        var fields = ProfileFields()
        fields.email = "anuvind@example.com"
        try store.save(fields)
        let directory = try FileManager.default.attributesOfItem(atPath: store.directory.path)
        let file = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        #expect((directory[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        #expect((file[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        try Data("not json".utf8).write(to: store.fileURL)
        #expect(throws: ProfileStore.StoreError.self) { try store.load() }

        try Data(#"{"version":2,"fields":{}}"#.utf8).write(to: store.fileURL)
        #expect(throws: ProfileStore.StoreError.self) { try store.load() }
    }
}
