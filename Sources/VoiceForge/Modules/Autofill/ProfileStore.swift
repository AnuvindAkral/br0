import Foundation

/// Typed profile values the person entered by hand. Nothing here is inferred
/// from screens, accounts, contacts or free-text memories, and an empty field
/// means absent. Free-text personal memories are deliberately a separate store.
struct ProfileFields: Codable, Equatable, Sendable {
    var givenName = ""
    var familyName = ""
    var email = ""
    var phone = ""
    var addressLine = ""
    var city = ""
    var region = ""
    var postalCode = ""
    var country = ""
    var organisation = ""
    var dateOfBirth = ""

    var fullName: String {
        [givenName, familyName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var isEmpty: Bool {
        [givenName, familyName, email, phone, addressLine, city, region, postalCode, country, organisation, dateOfBirth]
            .allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case givenName, familyName, email, phone, addressLine, city, region, postalCode, country, organisation, dateOfBirth
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        givenName = try container.decodeIfPresent(String.self, forKey: .givenName) ?? ""
        familyName = try container.decodeIfPresent(String.self, forKey: .familyName) ?? ""
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        phone = try container.decodeIfPresent(String.self, forKey: .phone) ?? ""
        addressLine = try container.decodeIfPresent(String.self, forKey: .addressLine) ?? ""
        city = try container.decodeIfPresent(String.self, forKey: .city) ?? ""
        region = try container.decodeIfPresent(String.self, forKey: .region) ?? ""
        postalCode = try container.decodeIfPresent(String.self, forKey: .postalCode) ?? ""
        country = try container.decodeIfPresent(String.self, forKey: .country) ?? ""
        organisation = try container.decodeIfPresent(String.self, forKey: .organisation) ?? ""
        dateOfBirth = try container.decodeIfPresent(String.self, forKey: .dateOfBirth) ?? ""
    }
}

enum ProfileField: String, CaseIterable, Sendable {
    case givenName, familyName, email, phone, addressLine, city, region, postalCode, country, organisation, dateOfBirth

    var label: String {
        switch self {
        case .givenName: "Given name"
        case .familyName: "Family name"
        case .email: "Email"
        case .phone: "Phone"
        case .addressLine: "Street address"
        case .city: "City"
        case .region: "Region or state"
        case .postalCode: "Postal code"
        case .country: "Country"
        case .organisation: "Organisation"
        case .dateOfBirth: "Date of birth"
        }
    }
}

/// Lives inside the existing Library ownership boundary. One versioned profile
/// document with owner-only permissions; delete-all removes the file itself.
@MainActor
struct ProfileStore {
    static let nameLimit = 80
    static let emailLimit = 254
    static let phoneLimit = 40
    static let addressLimit = 200
    static let cityLimit = 80
    static let regionLimit = 80
    static let postalLimit = 24
    static let countryLimit = 80
    static let organisationLimit = 120
    static let dateOfBirthLimit = 40
    static let fileSizeLimit = 64 * 1_024

    let root: URL
    var directory: URL { root.appendingPathComponent("Library", isDirectory: true) }
    var fileURL: URL { directory.appendingPathComponent("Profile.json") }

    init(root: URL = LocalStore.shared.root) { self.root = root }

    private struct Document: Codable {
        let version: Int
        let fields: ProfileFields
    }

    func load() throws -> ProfileFields {
        try validateDirectories()
        guard let attributes = try attributes(fileURL) else { return ProfileFields() }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber,
              size.int64Value <= Int64(Self.fileSizeLimit) else { throw StoreError.invalidFile }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.fileSizeLimit + 1) ?? Data()
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let document: Document
        do {
            document = try JSONDecoder().decode(Document.self, from: data)
        } catch {
            throw StoreError.invalidFile
        }
        guard document.version == 1 else { throw StoreError.unsupportedVersion }
        try validate(document.fields)
        return document.fields
    }

    func save(_ fields: ProfileFields) throws {
        let cleaned = Self.cleaned(fields)
        try validate(cleaned)
        try validateDirectories()
        if let existing = try attributes(fileURL), existing[.type] as? FileAttributeType != .typeRegular {
            throw StoreError.invalidFile
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(version: 1, fields: cleaned))
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        try data.write(to: fileURL, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    func delete(_ field: ProfileField) throws {
        var fields = try load()
        switch field {
        case .givenName: fields.givenName = ""
        case .familyName: fields.familyName = ""
        case .email: fields.email = ""
        case .phone: fields.phone = ""
        case .addressLine: fields.addressLine = ""
        case .city: fields.city = ""
        case .region: fields.region = ""
        case .postalCode: fields.postalCode = ""
        case .country: fields.country = ""
        case .organisation: fields.organisation = ""
        case .dateOfBirth: fields.dateOfBirth = ""
        }
        try save(fields)
    }

    func deleteAll() throws {
        guard let attributes = try attributes(fileURL) else { return }
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw StoreError.invalidFile }
        try FileManager.default.removeItem(at: fileURL)
    }

    /// Look up a field value by its normalized label string.
    /// Matches labels: "given name", "family name", "email", "phone", "street address",
    /// "city", "region", "postal code", "country", "organisation"
    func value(for label: String) -> String? {
        let fields = try? load()
        let norm = label.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        switch norm {
        case "given name", "given_name": return fields?.givenName.isEmpty == true ? nil : fields!.givenName
        case "family name", "family_name": return fields?.familyName.isEmpty == true ? nil : fields!.familyName
        case "email", "e-mail": return fields?.email.isEmpty == true ? nil : fields!.email
        case "phone", "mobile": return fields?.phone.isEmpty == true ? nil : fields!.phone
        case "street address", "address", "street": return fields?.addressLine.isEmpty == true ? nil : fields!.addressLine
        case "city", "town": return fields?.city.isEmpty == true ? nil : fields!.city
        case "region", "state": return fields?.region.isEmpty == true ? nil : fields!.region
        case "postal code", "postal_code", "zip", "zip code": return fields?.postalCode.isEmpty == true ? nil : fields!.postalCode
        case "country": return fields?.country.isEmpty == true ? nil : fields!.country
        case "organisation", "company": return fields?.organisation.isEmpty == true ? nil : fields!.organisation
        case "date of birth", "birthday", "dob": return fields?.dateOfBirth.isEmpty == true ? nil : fields!.dateOfBirth
        default: return nil
        }
    }

    private static func cleaned(_ fields: ProfileFields) -> ProfileFields {
        var cleaned = fields
        cleaned.givenName = clean(fields.givenName)
        cleaned.familyName = clean(fields.familyName)
        cleaned.email = clean(fields.email)
        cleaned.phone = clean(fields.phone)
        cleaned.addressLine = clean(fields.addressLine)
        cleaned.city = clean(fields.city)
        cleaned.region = clean(fields.region)
        cleaned.postalCode = clean(fields.postalCode)
        cleaned.country = clean(fields.country)
        cleaned.organisation = clean(fields.organisation)
        cleaned.dateOfBirth = clean(fields.dateOfBirth)
        return cleaned
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func validate(_ fields: ProfileFields) throws {
        let values: [(String, Int)] = [
            (fields.givenName, Self.nameLimit),
            (fields.familyName, Self.nameLimit),
            (fields.email, Self.emailLimit),
            (fields.phone, Self.phoneLimit),
            (fields.addressLine, Self.addressLimit),
            (fields.city, Self.cityLimit),
            (fields.region, Self.regionLimit),
            (fields.postalCode, Self.postalLimit),
            (fields.country, Self.countryLimit),
            (fields.organisation, Self.organisationLimit),
            (fields.dateOfBirth, Self.dateOfBirthLimit),
        ]
        guard values.allSatisfy({ text, limit in
            text.count <= limit && text.rangeOfCharacter(from: .newlines) == nil
        }) else { throw StoreError.invalidFields }
        if !fields.email.isEmpty {
            let parts = fields.email.split(separator: "@", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
                  fields.email.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
                  parts[1].contains(".") else { throw StoreError.invalidFields }
        }
        if !fields.phone.isEmpty {
            let allowed = CharacterSet(charactersIn: "+0123456789 -().")
            guard fields.phone.unicodeScalars.allSatisfy({ allowed.contains($0) }),
                  fields.phone.filter(\.isNumber).count >= 5 else { throw StoreError.invalidFields }
        }
        if !fields.dateOfBirth.isEmpty {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.isLenient = false
            guard formatter.date(from: fields.dateOfBirth) != nil else { throw StoreError.invalidFields }
        }
    }

    private func validateDirectories() throws {
        guard root.isFileURL else { throw StoreError.invalidFile }
        for folder in [root, directory] {
            if let existing = try attributes(folder), existing[.type] as? FileAttributeType != .typeDirectory {
                throw StoreError.invalidFile
            }
        }
    }

    private func attributes(_ url: URL) throws -> [FileAttributeKey: Any]? {
        do { return try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    enum StoreError: LocalizedError {
        case invalidFields, invalidFile, unsupportedVersion

        var errorDescription: String? {
            switch self {
            case .invalidFields:
                "Check the profile values. Names are up to 80 characters, email must look like an address, phone uses digits and + - ( ) spaces, dates use YYYY-MM-DD, and no value can span lines."
            case .invalidFile:
                "Your autofill profile couldn’t be read safely. The existing file has been left in place."
            case .unsupportedVersion:
                "This autofill profile was created by a newer version of br0."
            }
        }
    }
}
