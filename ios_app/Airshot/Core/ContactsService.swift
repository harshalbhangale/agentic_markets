import Contacts

@MainActor
final class ContactsService {
    static let shared = ContactsService()
    private let store = CNContactStore()

    struct MatchedContact {
        let fullName: String
        let firstName: String
        let phoneNumber: String?
        let thumbnailData: Data?
    }

    enum ContactsError: LocalizedError {
        case accessDenied

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                return "Contacts access denied. Go to Settings > Airshot to enable."
            }
        }
    }

    /// Search contacts by name. Returns the best match or nil.
    func findContact(named name: String) async throws -> MatchedContact? {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .notDetermined {
            let granted = try await store.requestAccess(for: .contacts)
            guard granted else { throw ContactsError.accessDenied }
        } else if status == .denied || status == .restricted {
            // Silently return nil — don't throw for denied contacts
            // (we just won't show the contact match card)
            return nil
        }

        let keysToFetch: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactThumbnailImageDataKey as CNKeyDescriptor,
        ]

        let predicate = CNContact.predicateForContacts(matchingName: name)
        let contacts = try store.unifiedContacts(matching: predicate, keysToFetch: keysToFetch)

        guard let best = contacts.first else { return nil }

        return MatchedContact(
            fullName: "\(best.givenName) \(best.familyName)".trimmingCharacters(in: .whitespaces),
            firstName: best.givenName.isEmpty ? best.familyName : best.givenName,
            phoneNumber: bestPhoneNumber(from: best),
            thumbnailData: best.thumbnailImageData
        )
    }

    private func bestPhoneNumber(from contact: CNContact) -> String? {
        // Prefer mobile, then iPhone, then any
        let preferredLabels = [CNLabelPhoneNumberMobile, CNLabelPhoneNumberiPhone]
        for label in preferredLabels {
            if let match = contact.phoneNumbers.first(where: { $0.label == label }) {
                return match.value.stringValue
            }
        }
        return contact.phoneNumbers.first?.value.stringValue
    }
}
