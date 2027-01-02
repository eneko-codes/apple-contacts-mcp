import Foundation

extension ToolCatalog {

    static let personID = string("The person's id.")

    static let personNameHelp = "The person's present name."

    static let elementKind = names(
        PersonElementKind.allCases.map(\.rawValue), "Which element of the person.")

    static let elementID = string("The element's id.")

    static let elementNameHelp = "The element's present name: its kind and its label, such as phone mobile."

    static func elementProperties() -> [String: Value] {
        [
            "element": elementKind,
            "label": string("The label, such as home, work or mobile, or any text."),
            "value": string("Text of a phone, email, url or related_name."),
            "date": object(
                properties: [
                    "year": ["type": "integer", "description": "The year."], "month": ["type": "integer", "description": "The month."],
                    "day": ["type": "integer", "description": "The day of the month."],
                ], required: ["year", "month", "day"], description: "The date of a custom_date."),
            "street": string("Street of an address."),
            "city": string("City of an address."),
            "state": string("State, province or region of an address."),
            "zip": string("Zip or postal code of an address."),
            "country": string("Country of an address."),
            "country_code": string("Two-letter ISO country code of an address."),
            "subLocality": string("A sub-locality or sub-administrative area, which Contacts.app's addresses do not hold."),
            "subAdministrativeArea": string("A sub-locality or sub-administrative area, which Contacts.app's addresses do not hold."),
            "service_type": names(instantMessageServiceTypes, "The service of an instant_message."),
            "user_name": string("User name of an instant_message or social_profile."),
            "service_name": string("Service name of a social_profile."),
            "user_identifier": string("User identifier of a social_profile."),
            "url": string("URL of a social_profile."),
        ]
    }

    static let propertyMeaning: [PersonProperty: String] = [
        .title: "The person's name prefix.",
        .firstName: "The person's first name.", .middleName: "The person's middle name.",
        .lastName: "The person's last name.", .suffix: "The person's name suffix.",
        .maidenName: "The person's maiden name.", .nickname: "The person's nickname.",
        .organization: "The organisation that employs the person, or the name of an organisation's card.",
        .jobTitle: "The person's job title.", .department: "The department the person works in.",
        .phoneticFirstName: "The phonetic spelling of the first name.",
        .phoneticMiddleName: "The phonetic spelling of the middle name.",
        .phoneticLastName: "The phonetic spelling of the last name.",
        .homePage: "The person's home page.",
    ]

    static let groupID = string(
        "The group's id.")

    static let getPerson = Tool(
        name: getPersonName,
        title: "Read a person in Contacts.app",
        description: "Read one person from Contacts.app, with the note and every element.",
        inputSchema: object(
            properties: ["id": personID].merging(windowArguments) { _, new in new }, required: ["id"]),
        annotations: readOnly, effect: .read, on: "contact")

    static let updatePerson = Tool(
        name: updatePersonName,
        title: "Change a person in Contacts.app",
        description: "Set properties of one person in Contacts.app, the note and the picture included.",
        inputSchema: object(
            properties: [
                "id": personID,
                "note": string("The note, replacing the whole of it."),
                "birth_date": object(
                    properties: [
                        "year": ["type": "integer", "description": "The year."],
                        "month": ["type": "integer", "description": "The month."],
                        "day": ["type": "integer", "description": "The day of the month."],
                    ], description: "The birth date. {} removes it."),
                "image_path": string("Path of an image file in a chosen folder to set as the person's picture."),
                "expected_name": string(personNameHelp),
                "confirm": boolean("True to go ahead with replacing the note or picture.", default: false),
            ].merging(
                Dictionary(
                    uniqueKeysWithValues: PersonProperty.writable.filter { $0 != .note }.map {
                        ($0.rawValue, string("\(propertyMeaning[$0] ?? $0.dictionaryName) \"\" empties it."))
                    })
            ) { _, new in new }, required: ["id"], dependentRequired: ["note": ["confirm", "expected_name"], "image_path": ["confirm", "expected_name"]]),
        annotations: replacing, effect: .update, on: "contact",
        unconfirmedBecause:
            "Setting a property other than the note or the image is an ordinary edit that shows at once on the card; a note, which replaces the whole note, and an image, which replaces the picture, are refused without confirm=true and expected_name.")

    static let deletePersonNote = Tool(
        name: deletePersonNoteName,
        title: "Delete the note of a person",
        description: "Delete the note of one person in Contacts.app permanently.",
        inputSchema: object(
            properties: ["id": personID, "expected_name": string(personNameHelp), "confirm": confirm],
            required: ["id", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "contact note")

    static let deletePersonImage = Tool(
        name: deletePersonImageName,
        title: "Delete the picture of a person",
        description: "Delete the picture of one person in Contacts.app permanently.",
        inputSchema: object(
            properties: ["id": personID, "expected_name": string(personNameHelp), "confirm": confirm],
            required: ["id", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "contact image")

    static let createPersonElement = Tool(
        name: createPersonElementName,
        title: "Add an element to a person",
        description: "Add one element, such as a phone or an address, to a person in Contacts.app.",
        inputSchema: object(
            properties: elementProperties().merging(["id": personID]) { _, new in new },
            required: ["id", "element"]),
        annotations: additive, effect: .create, on: "contact element")

    static let updatePersonElement = Tool(
        name: updatePersonElementName,
        title: "Change an element of a person",
        description: "Change one element of a person in Contacts.app.",
        inputSchema: object(
            properties: elementProperties().merging(["id": personID, "element_id": elementID]) { _, new in new },
            required: ["id", "element", "element_id"]),
        annotations: replacing, effect: .update, on: "contact element",
        unconfirmedBecause:
            "An ordinary edit of one element's own properties: the receipt names the person and the element, the previous values can be read with contacts_get_person before the call, and nothing else about the person changes.")

    static let deletePersonElement = Tool(
        name: deletePersonElementName,
        title: "Delete an element of a person",
        description: "Delete one element of a person in Contacts.app permanently.",
        inputSchema: object(
            properties: [
                "id": personID, "element": elementKind, "element_id": elementID,
                "expected_name": string(elementNameHelp), "confirm": confirm,
            ], required: ["id", "element", "element_id", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "contact element")

    static let addPersonToGroup = Tool(
        name: addPersonToGroupName,
        title: "Add a person to a group in Contacts.app",
        description: "Add one person to a group in Contacts.app.",
        inputSchema: object(properties: ["id": personID, "group_id": groupID], required: ["id", "group_id"]),
        annotations: changing, effect: .update, on: "group membership")

    static let removePersonFromGroup = Tool(
        name: removePersonFromGroupName,
        title: "Remove a person from a group in Contacts.app",
        description: "Remove one person from a group in Contacts.app, keeping the person and the group.",
        inputSchema: object(
            properties: ["id": personID, "group_id": groupID, "expected_name": string(personNameHelp)],
            required: ["id", "group_id", "expected_name"]),
        annotations: changing, effect: .update, on: "group membership")
}
