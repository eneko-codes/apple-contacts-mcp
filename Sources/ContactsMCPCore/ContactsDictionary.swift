import Foundation

public struct CommandTerm: Sendable {
    public let name: String
    public let eventClass: Code
    public let eventID: Code
    public let parameters: [String: Code]

    init(_ name: String, _ eventClass: Code, _ eventID: Code, parameters: [String: Code] = [:]) {
        self.name = name
        self.eventClass = eventClass
        self.eventID = eventID
        self.parameters = parameters
    }

    public func parameter(_ parameterName: String) -> Code {
        guard let code = parameters[parameterName] else {
            preconditionFailure("the command '\(name)' has no parameter '\(parameterName)'")
        }
        return code
    }

    public func event(
        direct: EventValue? = nil, _ fields: [(String, EventValue)] = [], subject: Specifier? = nil
    ) -> ScriptEvent {
        ScriptEvent(
            eventClass, eventID, direct: direct, fields.map { RecordField(parameter($0.0), $0.1) }, subject: subject)
    }
}

public struct PropertyTerm: Sendable {

    public enum Kind: Sendable, Equatable {
        case text
        case boolean
        case date
        case picture
        case oneOf([String])
        case textOrDate
    }

    public let owner: String
    public let name: String
    public let code: Code
    public let kind: Kind
    public let writable: Bool

    init(_ owner: String, _ name: String, _ code: Code, _ kind: Kind, writable: Bool = false) {
        self.owner = owner
        self.name = name
        self.code = code
        self.kind = kind
        self.writable = writable
    }
}

public enum ContactsTerms {

    static let application = Code("capp")
    static let person = Code("azf4")
    static let group = Code("azf5")
    static let phone = Code("az20")
    static let email = Code("az21")
    static let url = Code("az70")
    static let address = Code("az27")
    static let instantMessage = Code("az80")
    static let socialProfile = Code("sp01")
    static let relatedName = Code("az53")
    static let customDate = Code("az52")

    static let classes: [(name: String, code: Code)] = [
        ("application", application), ("person", person), ("group", group), ("phone", phone), ("email", email),
        ("url", url), ("address", address), ("instant message", instantMessage),
        ("social profile", socialProfile), ("related name", relatedName), ("custom date", customDate),
    ]

    static let elementTerms: [(owner: String, element: String)] = [
        ("application", "person"), ("application", "group"), ("person", "phone"), ("person", "email"),
        ("person", "url"), ("person", "address"), ("person", "instant message"), ("person", "social profile"),
        ("person", "related name"), ("person", "custom date"), ("person", "group"),
    ]

    static let endOfContainer = Code("end ")
    static let tiffPicture = Code("TIFF")

    enum Commands {
        static let get = CommandTerm("get", "core", "getd")
        static let set = CommandTerm("set", "core", "setd", parameters: ["to": "data"])
        static let make = CommandTerm(
            "make", "core", "crel",
            parameters: ["new": "kocl", "at": "insh", "with data": "data", "with properties": "prdt"])
        static let delete = CommandTerm("delete", "core", "delo")
        static let save = CommandTerm("save", "core", "save")
        static let quit = CommandTerm("quit", "aevt", "quit", parameters: ["saving": "savo"])
        static let add = CommandTerm("add", "az00", "az44", parameters: ["to": "az45"])
        static let remove = CommandTerm("remove", "az00", "az46", parameters: ["from": "az47"])

        static let all = [get, set, make, delete, save, quit, add, remove]
    }

    static let savingNo = Code("no  ")

    static let unsaved = PropertyTerm("application", "unsaved", "azf2", .boolean)

    static let entryID = PropertyTerm("entry", "id", "ID  ", .text)

    static let groupName = PropertyTerm("group", "name", "pnam", .text, writable: true)

    static let personName = PropertyTerm("person", "name", "pnam", .text)
    static let personCompany = PropertyTerm("person", "company", "az51", .boolean, writable: true)
    static let personBirthDate = PropertyTerm("person", "birth date", "az11", .date, writable: true)
    static let personImage = PropertyTerm("person", "image", "az50", .picture, writable: true)
    static let personVCard = PropertyTerm("person", "vcard", "az49", .text)

    static func term(_ property: PersonProperty) -> PropertyTerm {
        let code: Code
        switch property {
        case .name: code = "pnam"
        case .title: code = "az39"
        case .firstName: code = "azf7"
        case .middleName: code = "az40"
        case .lastName: code = "azf8"
        case .suffix: code = "az41"
        case .maidenName: code = "az42"
        case .nickname: code = "az43"
        case .organization: code = "az38"
        case .jobTitle: code = "az12"
        case .department: code = "az55"
        case .phoneticFirstName: code = "azf9"
        case .phoneticMiddleName: code = "az56"
        case .phoneticLastName: code = "az10"
        case .homePage: code = "az13"
        case .note: code = "az37"
        }
        return PropertyTerm("person", property.dictionaryName, code, .text, writable: property.isWritable)
    }

    static func elementClass(_ kind: PersonElementKind) -> Code {
        switch kind {
        case .phone: phone
        case .email: email
        case .url: url
        case .address: address
        case .instantMessage: instantMessage
        case .socialProfile: socialProfile
        case .relatedName: relatedName
        case .customDate: customDate
        }
    }

    static func term(_ field: PersonElementField, of kind: PersonElementKind) -> PropertyTerm {
        let code: Code
        var type = PropertyTerm.Kind.text
        switch field {
        case .label: code = "az18"
        case .value: code = "az17"
        case .date:
            code = "az17"
            type = .date
        case .street: code = "az28"
        case .city: code = "az29"
        case .state: code = "az30"
        case .zip: code = "az31"
        case .country: code = "az32"
        case .countryCode: code = "az33"
        case .formattedAddress: code = "az65"
        case .serviceName: code = "az81"
        case .serviceType:
            code = "az82"
            type = .oneOf(instantMessageServices.map(\.name))
        case .userName: code = "az83"
        case .userIdentifier: code = "spid"
        case .url: code = "spur"
        }
        let writable = kind.writableFields.contains(field)
        return PropertyTerm(kind.dictionaryName, field.dictionaryName, code, type, writable: writable)
    }

    static let instantMessageServices: [(name: String, code: Code)] = [
        ("AIM", "az85"), ("Facebook", "az94"), ("Gadu Gadu", "az86"), ("Google Talk", "az87"), ("ICQ", "az88"),
        ("Jabber", "az89"), ("MSN", "az90"), ("QQ", "az91"), ("Skype", "az92"), ("Yahoo", "az93"),
    ]

    static func code(ofInstantMessageService name: String) -> Code? {
        instantMessageServices.first { $0.name == name }?.code
    }

    static var propertyTerms: [PropertyTerm] {
        var terms = [unsaved, entryID, groupName, personName, personCompany, personBirthDate, personImage, personVCard]
        terms += PersonProperty.allCases.map { term($0) }.filter { $0.name != "name" }
        for kind in PersonElementKind.allCases {
            terms += (Set(kind.readableFields).union(kind.writableFields)).map { term($0, of: kind) }
        }
        return terms
    }
}
