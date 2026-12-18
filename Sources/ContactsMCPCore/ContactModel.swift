import Foundation

public struct LabeledValue<Value: Sendable & Equatable>: Sendable, Equatable {
    public var identifier: String?
    public var label: String?
    public var localizedLabel: String?
    public var value: Value

    public init(identifier: String? = nil, label: String?, localizedLabel: String? = nil, value: Value) {
        self.identifier = identifier
        self.label = label
        self.localizedLabel = localizedLabel
        self.value = value
    }
}

public struct PostalAddressRecord: Sendable, Equatable {
    public var street = ""
    public var subLocality = ""
    public var city = ""
    public var subAdministrativeArea = ""
    public var state = ""
    public var postalCode = ""
    public var country = ""
    public var isoCountryCode = ""

    public init(
        street: String = "", subLocality: String = "", city: String = "", subAdministrativeArea: String = "",
        state: String = "", postalCode: String = "", country: String = "", isoCountryCode: String = ""
    ) {
        self.street = street
        self.subLocality = subLocality
        self.city = city
        self.subAdministrativeArea = subAdministrativeArea
        self.state = state
        self.postalCode = postalCode
        self.country = country
        self.isoCountryCode = isoCountryCode
    }
}

public struct SocialProfileRecord: Sendable, Equatable {
    public var urlString = ""
    public var username = ""
    public var userIdentifier = ""
    public var service = ""

    public init(urlString: String = "", username: String = "", userIdentifier: String = "", service: String = "") {
        self.urlString = urlString
        self.username = username
        self.userIdentifier = userIdentifier
        self.service = service
    }
}

public struct InstantMessageRecord: Sendable, Equatable {
    public var username = ""
    public var service = ""

    public init(username: String = "", service: String = "") {
        self.username = username
        self.service = service
    }
}

public enum ContactType: String, Sendable, Equatable, CaseIterable {
    case person
    case organization
}

public struct ContactRecord: Sendable, Equatable {
    public var identifier: String
    public var contactType: ContactType = .person
    public var fullName: String?
    public var namePrefix = ""
    public var givenName = ""
    public var middleName = ""
    public var familyName = ""
    public var previousFamilyName = ""
    public var nameSuffix = ""
    public var nickname = ""
    public var organizationName = ""
    public var departmentName = ""
    public var jobTitle = ""
    public var phoneticGivenName = ""
    public var phoneticMiddleName = ""
    public var phoneticFamilyName = ""
    public var phoneticOrganizationName = ""
    public var phoneNumbers: [LabeledValue<String>] = []
    public var emailAddresses: [LabeledValue<String>] = []
    public var urlAddresses: [LabeledValue<String>] = []
    public var contactRelations: [LabeledValue<String>] = []
    public var postalAddresses: [LabeledValue<PostalAddressRecord>] = []
    public var socialProfiles: [LabeledValue<SocialProfileRecord>] = []
    public var instantMessageAddresses: [LabeledValue<InstantMessageRecord>] = []
    public var birthday: DateComponents?
    public var nonGregorianBirthday: DateComponents?
    public var dates: [LabeledValue<DateComponents>] = []
    public var imageDataAvailable = false

    public init(identifier: String) {
        self.identifier = identifier
    }

    public static let unnamed = "(no name)"

    public var displayName: String {
        for candidate in [fullName, organizationName, nickname] {
            if let candidate, !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return candidate }
        }
        return Self.unnamed
    }
}

public struct ContainerRecord: Sendable, Equatable {
    public var identifier: String
    public var name: String
    public var type: String
    public var isDefault: Bool

    public init(identifier: String, name: String, type: String, isDefault: Bool = false) {
        self.identifier = identifier
        self.name = name
        self.type = type
        self.isDefault = isDefault
    }
}

public struct GroupRecord: Sendable, Equatable {
    public var identifier: String
    public var name: String
    public var containerIdentifier: String?
    public var containerName: String?

    public init(identifier: String, name: String, containerIdentifier: String? = nil, containerName: String? = nil) {
        self.identifier = identifier
        self.name = name
        self.containerIdentifier = containerIdentifier
        self.containerName = containerName
    }
}

public enum FieldEdit<Value: Sendable & Equatable>: Sendable, Equatable {
    case unchanged
    case cleared
    case set(Value)
}

public struct ContactEdit: Sendable, Equatable {
    public var contactType: ContactType?
    public var namePrefix: String?
    public var givenName: String?
    public var middleName: String?
    public var familyName: String?
    public var previousFamilyName: String?
    public var nameSuffix: String?
    public var nickname: String?
    public var organizationName: String?
    public var departmentName: String?
    public var jobTitle: String?
    public var phoneticGivenName: String?
    public var phoneticMiddleName: String?
    public var phoneticFamilyName: String?
    public var phoneticOrganizationName: String?
    public var phoneNumbers: [LabeledValue<String>]?
    public var emailAddresses: [LabeledValue<String>]?
    public var urlAddresses: [LabeledValue<String>]?
    public var contactRelations: [LabeledValue<String>]?
    public var postalAddresses: [LabeledValue<PostalAddressRecord>]?
    public var socialProfiles: [LabeledValue<SocialProfileRecord>]?
    public var instantMessageAddresses: [LabeledValue<InstantMessageRecord>]?
    public var birthday: FieldEdit<DateComponents> = .unchanged
    public var nonGregorianBirthday: FieldEdit<DateComponents> = .unchanged
    public var dates: [LabeledValue<DateComponents>]?
    public var imageData: FieldEdit<Data> = .unchanged

    public init() {}

    public var isEmpty: Bool { self == ContactEdit() }
}

public enum ContactFilter: Sendable, Equatable {
    case all
    case name(String)
    case emailAddress(String)
    case phoneNumber(String)
    case identifiers([String])
    case group(String)
    case container(String)
}

public enum ContainerFilter: Sendable, Equatable {
    case all
    case identifiers([String])
    case ofContact(String)
    case ofGroup(String)
}

public enum GroupFilter: Sendable, Equatable {
    case all
    case identifiers([String])
    case subgroups(ofGroup: String)
    case container(String)
}

public enum ContactSortOrder: String, Sendable, Equatable, CaseIterable {
    case none
    case userDefault
    case givenName
    case familyName
}

public struct ContactsDefaults: Sendable, Equatable {
    public var sortOrder: String
    public var countryCode: String

    public init(sortOrder: String, countryCode: String) {
        self.sortOrder = sortOrder
        self.countryCode = countryCode
    }
}

public struct ChangeHistoryRequest: Sendable, Equatable {
    public var startingToken: Data?
    public var includeGroupChanges = false
    public var shouldUnifyResults = true
    public var excludedTransactionAuthors: [String] = []

    public init() {}
}

public struct ChangeEvent: Sendable, Equatable {
    public var type: String
    public var contact: ContactRecord?
    public var contactIdentifier: String?
    public var group: GroupRecord?
    public var groupIdentifier: String?
    public var containerIdentifier: String?
    public var containerName: String?
    public var member: ContactRecord?
    public var subgroup: GroupRecord?

    public init(type: String) {
        self.type = type
    }
}

public struct ChangeHistory: Sendable, Equatable {
    public var events: [ChangeEvent]
    public var moreExist: Bool
    public var currentHistoryToken: Data?

    public init(events: [ChangeEvent], moreExist: Bool, currentHistoryToken: Data?) {
        self.events = events
        self.moreExist = moreExist
        self.currentHistoryToken = currentHistoryToken
    }
}

public enum PersonProperty: String, Sendable, CaseIterable, Hashable {
    case name
    case title
    case firstName = "first_name"
    case middleName = "middle_name"
    case lastName = "last_name"
    case suffix
    case maidenName = "maiden_name"
    case nickname
    case organization
    case jobTitle = "job_title"
    case department
    case phoneticFirstName = "phonetic_first_name"
    case phoneticMiddleName = "phonetic_middle_name"
    case phoneticLastName = "phonetic_last_name"
    case homePage = "home_page"
    case note

    public var dictionaryName: String {
        rawValue.replacingOccurrences(of: "_", with: " ")
    }

    public var isWritable: Bool { self != .name }

    public static var writable: [PersonProperty] { allCases.filter(\.isWritable) }
}

public enum PersonElementField: String, Sendable, CaseIterable, Hashable {
    case label
    case value
    case date
    case street
    case city
    case state
    case zip
    case country
    case countryCode = "country_code"
    case formattedAddress = "formatted_address"
    case serviceName = "service_name"
    case serviceType = "service_type"
    case userName = "user_name"
    case userIdentifier = "user_identifier"
    case url

    public var dictionaryName: String {
        self == .date ? "value" : rawValue.replacingOccurrences(of: "_", with: " ")
    }
}

public enum PersonElementKind: String, Sendable, CaseIterable, Hashable {
    case phone
    case email
    case url
    case address
    case instantMessage = "instant_message"
    case socialProfile = "social_profile"
    case relatedName = "related_name"
    case customDate = "custom_date"

    public var dictionaryName: String { rawValue.replacingOccurrences(of: "_", with: " ") }

    public var pluralName: String {
        switch self {
        case .phone: "phones"
        case .email: "emails"
        case .url: "urls"
        case .address: "addresses"
        case .instantMessage: "instant messages"
        case .socialProfile: "social profiles"
        case .relatedName: "related names"
        case .customDate: "custom dates"
        }
    }

    public var writableFields: [PersonElementField] {
        switch self {
        case .phone, .email, .url, .relatedName: [.label, .value]
        case .customDate: [.label, .date]
        case .address: [.label, .street, .city, .state, .zip, .country, .countryCode]
        case .instantMessage: [.label, .serviceType, .userName]
        case .socialProfile: [.serviceName, .userName, .userIdentifier, .url]
        }
    }

    public var readableFields: [PersonElementField] {
        switch self {
        case .address: writableFields + [.formattedAddress]
        case .instantMessage: [.label, .serviceName, .userName]
        default: writableFields
        }
    }

    public var requiredOnCreate: [PersonElementField] {
        switch self {
        case .phone, .email, .url, .relatedName: [.value]
        case .customDate: [.date]
        case .instantMessage: [.userName]
        case .address, .socialProfile: []
        }
    }
}

public let instantMessageServiceTypes = [
    "AIM", "Facebook", "Gadu Gadu", "Google Talk", "ICQ", "Jabber", "MSN", "QQ", "Skype", "Yahoo",
]

public struct PersonElement: Sendable, Equatable {
    public var kind: PersonElementKind
    public var id: String
    public var fields: [PersonElementField: String]

    public init(kind: PersonElementKind, id: String, fields: [PersonElementField: String]) {
        self.kind = kind
        self.id = id
        self.fields = fields
    }

    public var label: String {
        let text = kind == .socialProfile ? fields[.serviceName] : fields[.label]
        return text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    public var name: String {
        label.isEmpty ? kind.dictionaryName : "\(kind.dictionaryName) \(label)"
    }
}

public struct PersonGroup: Sendable, Equatable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct PersonHead: Sendable, Equatable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static func displayName(name: String, organization: String) -> String {
        for candidate in [name, organization] where !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return candidate
        }
        return ContactRecord.unnamed
    }
}

public enum ContactsAppAvailability: Sendable, Equatable {
    case ready
    case notInstalled
    case notRunning
    case automationDenied
    case consentNotGranted

    public var blocksCalls: Bool {
        switch self {
        case .ready, .consentNotGranted: return false
        case .notInstalled, .notRunning, .automationDenied: return true
        }
    }
}

public struct PersonRecord: Sendable, Equatable {
    public var id: String
    public var values: [PersonProperty: String]
    public var company: Bool
    public var birthDate: String?
    public var vcard: String?
    public var elements: [PersonElement]
    public var groups: [PersonGroup]

    public init(
        id: String, values: [PersonProperty: String], company: Bool, birthDate: String? = nil, vcard: String? = nil,
        elements: [PersonElement] = [], groups: [PersonGroup] = []
    ) {
        self.id = id
        self.values = values
        self.company = company
        self.birthDate = birthDate
        self.vcard = vcard
        self.elements = elements
        self.groups = groups
    }

    public var displayName: String {
        PersonHead.displayName(name: values[.name] ?? "", organization: values[.organization] ?? "")
    }

    public var head: PersonHead { PersonHead(id: id, name: displayName) }
}

public struct PersonChanges: Sendable, Equatable {
    public var texts: [PersonProperty: String] = [:]
    public var birthDate: FieldEdit<DateComponents> = .unchanged
    public var image: FieldEdit<Data> = .unchanged

    public init() {}

    public var isEmpty: Bool { texts.isEmpty && birthDate == .unchanged && image == .unchanged }

    public var names: [String] {
        texts.keys.map(\.rawValue).sorted() + (birthDate == .unchanged ? [] : ["birth_date"])
            + (image == .unchanged ? [] : ["image_path"])
    }
}
