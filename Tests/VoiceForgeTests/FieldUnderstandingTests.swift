import Foundation
import Testing
@testable import VoiceForge

@Suite struct FieldUnderstandingTests {
    private func evidence(_ text: String, _ source: FieldEvidenceSource = .title) -> FieldEvidence {
        FieldEvidence(text: text, source: source)
    }

    private func classify(_ text: String, source: FieldEvidenceSource = .title,
                          role: AutofillFieldRole = .textField) -> FieldClassification {
        FieldUnderstanding.classify(evidence: [evidence(text, source)], role: role)
    }

    @Test func classifiesStructuredLabels() {
        #expect(classify("First name").type == .givenName)
        #expect(classify("Given name").type == .givenName)
        #expect(classify("Last name").type == .familyName)
        #expect(classify("Surname").type == .familyName)
        #expect(classify("Full name").type == .fullName)
        #expect(classify("Your name").type == .fullName)
        #expect(classify("Email address").type == .email)
        #expect(classify("E-mail").type == .email)
        #expect(classify("Mobile phone").type == .phone)
        #expect(classify("Street address").type == .addressLine)
        #expect(classify("Address line 1").type == .addressLine)
        #expect(classify("Town or city").type == .city)
        #expect(classify("State or province").type == .region)
        #expect(classify("Postal code").type == .postalCode)
        #expect(classify("ZIP").type == .postalCode)
        #expect(classify("Country").type == .country)
        #expect(classify("Company name").type == .organisation)
        #expect(classify("Website").type == .url)
        #expect(classify("Date of birth").type == .dateOfBirth)
        #expect(classify("Total amount").type == .amount)
    }

    @Test func denyWinsOverEveryFillMatchAndSource() {
        let mixed = FieldUnderstanding.classify(evidence: [
            evidence("Email", .title),
            evidence("Password", .placeholder),
        ], role: .textField)
        #expect(mixed.isDenied)
        #expect(mixed.type == .password)
        #expect(mixed.labelSource == .placeholder)
        #expect(classify("One-time code").type == .oneTimeCode)
        #expect(classify("Verification code").type == .oneTimeCode)
        #expect(classify("CVV").type == .paymentCard)
        #expect(classify("Card number").type == .paymentCard)
        #expect(classify("PIN").type == .pin)
        #expect(classify("IBAN").type == .bankAccount)
        #expect(classify("Security question").type == .securityQuestion)
    }

    @Test func wordBoundariesAvoidUserNameAndEmailing() {
        #expect(classify("Username").type == .unknown)
        #expect(classify("Emailing preferences").type == .unknown)
        #expect(classify("Telephone").type == .phone)
        #expect(classify("First name").type == .givenName)
    }

    @Test func pinCodeIsPostalButNakedPinIsDenied() {
        #expect(classify("PIN code").type == .postalCode)
        #expect(classify("Postal PIN code").type == .postalCode)
        #expect(classify("ATM PIN").type == .pin)
        #expect(classify("Card PIN number").type == .pin)
    }

    @Test func placeholderAndAncestorLabelsAreUsedInPriorityOrderAndKeepTheirSource() {
        let classification = FieldUnderstanding.classify(evidence: [
            evidence("Form", .title),
            evidence("Email address", .placeholder),
            evidence("Contact details", .ancestor),
        ], role: .textField)
        #expect(classification.type == .email)
        #expect(classification.label == "Email address")
        #expect(classification.labelSource == .placeholder)
        #expect(FieldUnderstanding.classify(evidence: [], role: .textField).type == .unknown)
        #expect(FieldUnderstanding.classify(evidence: [], role: .textArea).type == .freeText)
        #expect(FieldUnderstanding.classify(evidence: [evidence("Tell us more", .sibling)], role: .textArea).type == .message)
    }

    @Test func comboBoxesAndUnknownRolesNeverClassifyForFilling() {
        #expect(FieldUnderstanding.classify(evidence: [evidence("Email")], role: .comboBox).type == .unknown)
        #expect(FieldUnderstanding.classify(evidence: [evidence("Email")], role: .other).type == .unknown)
    }

    @Test func fieldTypeRawValuesAreStableAuditVocabulary() {
        #expect(AutofillFieldType.givenName.rawValue == "given_name")
        #expect(AutofillFieldType.email.rawValue == "email")
        #expect(AutofillFieldType.paymentCard.isDenied)
        #expect(!AutofillFieldType.email.isDenied)
        #expect(FieldEvidenceSource.placeholder.rawValue == "placeholder")
    }
}
