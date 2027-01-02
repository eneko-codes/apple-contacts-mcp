import Contacts
import Foundation

public enum ToolCatalog {

    public static let statusName = "contacts_status"
    public static let listContainersName = "contacts_list_containers"
    public static let listGroupsName = "contacts_list_groups"
    public static let searchName = "contacts_search_contacts"
    public static let getName = "contacts_get_contact"
    public static let getMeName = "contacts_get_me_contact"
    public static let getImageName = "contacts_get_image"
    public static let exportVCardName = "contacts_export_vcard"
    public static let importVCardName = "contacts_import_vcard"
    public static let changeHistoryName = "contacts_get_change_history"
    public static let createName = "contacts_create_contact"
    public static let updateName = "contacts_update_contact"
    public static let deleteName = "contacts_delete_contact"
    public static let createGroupName = "contacts_create_group"
    public static let renameGroupName = "contacts_rename_group"
    public static let deleteGroupName = "contacts_delete_group"
    public static let addMemberName = "contacts_add_member"
    public static let addSubgroupName = "contacts_add_subgroup"
    public static let removeSubgroupName = "contacts_remove_subgroup"
    public static let getPersonName = "contacts_get_person"
    public static let updatePersonName = "contacts_update_person"
    public static let createPersonElementName = "contacts_create_person_element"
    public static let updatePersonElementName = "contacts_update_person_element"
    public static let deletePersonElementName = "contacts_delete_person_element"
    public static let deletePersonNoteName = "contacts_delete_person_note"
    public static let deletePersonImageName = "contacts_delete_person_image"
    public static let addPersonToGroupName = "contacts_add_person_to_group"
    public static let removePersonFromGroupName = "contacts_remove_person_from_group"

    public static func all() -> [Tool] {
        [
            ChosenFolders.tool(prefix: "contacts"),
            status, listContainers, listGroups, search, get, getMe, getImage, exportVCard, importVCard, changeHistory,
            create, update, delete, createGroup, renameGroup, deleteGroup, addMember, addSubgroup,
            removeSubgroup, getPerson, updatePerson, deletePersonNote, deletePersonImage, createPersonElement, updatePersonElement,
            deletePersonElement,
            addPersonToGroup, removePersonFromGroup,
        ]
    }

    static func object(
        properties: [String: Value], required: [String] = [], dependentRequired: [String: [String]] = [:],
        description: String? = nil
    ) -> Value {
        var schema: [String: Value] = [
            "type": "object", "properties": .object(properties), "additionalProperties": false,
        ]
        if !required.isEmpty { schema["required"] = .array(required.map { .string($0) }) }
        if !dependentRequired.isEmpty {
            schema["dependentRequired"] = .object(dependentRequired.mapValues { .array($0.map { .string($0) }) })
        }
        if let description { schema["description"] = .string(description) }
        return .object(schema)
    }

    static func string(_ description: String) -> Value {
        ["type": "string", "description": .string(description)]
    }

    static func names(_ values: [String], _ description: String) -> Value {
        ["type": "string", "enum": .array(values.map { .string($0) }), "description": .string(description)]
    }

    static func integer(_ description: String, range: ClosedRange<Int>, default def: Int) -> Value {
        [
            "type": "integer", "description": .string(description), "minimum": .int(range.lowerBound),
            "maximum": .int(range.upperBound), "default": .int(def),
        ]
    }

    static func boolean(_ description: String, default def: Bool? = nil) -> Value {
        var schema: [String: Value] = ["type": "boolean", "description": .string(description)]
        if let def { schema["default"] = .bool(def) }
        return .object(schema)
    }

    static func array(of items: Value, _ description: String) -> Value {
        ["type": "array", "items": items, "description": .string(description)]
    }

    static func limit(_ things: String, range: ClosedRange<Int>, default def: Int) -> Value {
        integer("The most \(things) to list.", range: range, default: def)
    }

    static func offset(_ things: String) -> Value {
        integer(
            "Number of \(things) to skip.",
            range: Configuration.offsetRange, default: 0)
    }

    static let characterOffset = integer(
        "Number of characters of the text to skip.",
        range: Configuration.offsetRange, default: 0)

    static let maxCharacters = integer(
        "The most characters of the text to read.", range: Configuration.maxCharactersRange,
        default: Configuration.defaultMaxCharacters)

    static let windowArguments: [String: Value] = [
        "character_offset": characterOffset, "max_characters": maxCharacters,
    ]

    static let confirm: Value = [
        "type": "boolean", "default": false, "description": "True to go ahead with the deletion.",
    ]

    static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    static let additive = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)

    static let changing = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    static let replacing = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false)

    static let destructive = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: false)

    static let transactionAuthor = string(
        "A name recorded with this change in the change history.")

    static let contactIdentifier = string(
        "The contact's identifier.")

    static let groupIdentifier = string("The group's identifier.")

    static let storedContactIdentifier = string(
        "The identifier of the stored contact, not of a unified one.")

    static let contactNameHelp =
        "The stored contact's present displayName."

    static let groupNameHelp =
        "The group's present name."

    static let labelHelp = "The label: a Contacts label constant or any text. \"\" removes it."

    private static func labeledValues(_ value: Value, _ description: String) -> Value {
        array(
            of: object(
                properties: [
                    "identifier": string(
                        "Identifier of an entry the contact already has, to keep it; left out for a new entry."),
                    "label": string(labelHelp),
                    "value": value,
                ], required: ["value"]),
            description)
    }

    private static let postalAddress = object(
        properties: [
            "street": string("Street."), "subLocality": string("Sub-locality."),
            "city": string("City."),
            "subAdministrativeArea": string("Sub-administrative area."),
            "state": string("State."), "postalCode": string("Postal code."),
            "country": string("Country."),
            "isoCountryCode": string("ISO country code."),
        ], description: "A postal address.")

    private static let socialProfile = object(
        properties: [
            "urlString": string("Profile URL."), "username": string("User name."),
            "userIdentifier": string("User identifier."),
            "service": string(
                "The service: a CNSocialProfileService constant such as \(CNSocialProfileServiceTwitter), or any text."),
        ], description: "A social profile.")

    private static let instantMessage = object(
        properties: [
            "username": string("User name."),
            "service": string(
                "The service: a CNInstantMessageService constant such as \(CNInstantMessageServiceSkype), or any text."),
        ], required: ["username"], description: "An instant message address.")

    private static let dateParts: [String: Value] = [
        "year": ["type": "integer", "description": "The year."],
        "month": ["type": "integer", "description": "The month."],
        "day": ["type": "integer", "description": "The day of the month."],
    ]

    private static let gregorianDate = object(
        properties: dateParts, required: ["month", "day"], description: "A Gregorian date.")

    private static let nonGregorianDate = object(
        properties: dateParts.merging([
            "calendar": names(Array(Arguments.nonGregorianCalendars.keys.sorted()), "The calendar of the date."),
            "era": ["type": "integer", "description": "The era."],
            "isLeapMonth": boolean("Whether the month is a leap month."),
        ]) { _, new in new }, required: ["calendar", "year", "month", "day"],
        description: "A date in a non-Gregorian calendar.")

    static func contactProperties(clearing: Bool) -> [String: Value] {
        let empty = clearing ? " \"\" empties it." : ""
        let whole = clearing ? " The whole list: name every entry to keep by identifier." : ""
        func text(_ meaning: String) -> Value { string("The contact's \(meaning).\(empty)") }
        return [
            "contactType": names(ContactType.allCases.map(\.rawValue), "Whether the contact is a person or an organization."),
            "namePrefix": text("name prefix"), "givenName": text("given name"), "middleName": text("middle name"),
            "familyName": text("family name"), "previousFamilyName": text("previous family name"),
            "nameSuffix": text("name suffix"), "nickname": text("nickname"),
            "organizationName": text("organization name"), "departmentName": text("department name"),
            "jobTitle": text("job title"), "phoneticGivenName": text("phonetic given name"),
            "phoneticMiddleName": text("phonetic middle name"), "phoneticFamilyName": text("phonetic family name"),
            "phoneticOrganizationName": text("phonetic organization name"),
            "phoneNumbers": labeledValues(string("The number as text."), "The contact's phone numbers.\(whole)"),
            "emailAddresses": labeledValues(string("The address."), "The contact's email addresses.\(whole)"),
            "urlAddresses": labeledValues(string("The URL."), "The contact's URLs.\(whole)"),
            "contactRelations": labeledValues(
                string("The related person's name."), "The contact's related people.\(whole)"),
            "postalAddresses": labeledValues(postalAddress, "The contact's postal addresses.\(whole)"),
            "socialProfiles": labeledValues(socialProfile, "The contact's social profiles.\(whole)"),
            "instantMessageAddresses": labeledValues(instantMessage, "The contact's instant message addresses.\(whole)"),
            "dates": labeledValues(gregorianDate, "The contact's labeled dates.\(whole)"),
            "birthday": object(properties: dateParts, description: "The contact's Gregorian birthday.\(clearing ? " {} removes it." : "")"),
            "nonGregorianBirthday": object(
                properties: nonGregorianDate.objectValue?["properties"]?.objectValue ?? [:],
                description: "The contact's birthday in a non-Gregorian calendar.\(clearing ? " {} removes it." : "")"),
            "imagePath": string("Path of an image file in a chosen folder to set as the contact's picture."),
            "transactionAuthor": transactionAuthor,
        ]
    }

    static let status = Tool(
        name: statusName,
        title: "Contacts permission status",
        description: "Report whether Contacts access and Automation of Contacts.app are granted and whether Contacts.app is running.",
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "Contacts access")

    static let listContainers = Tool(
        name: listContainersName,
        title: "List contact containers",
        description: "List the accounts that hold contacts and groups, optionally narrowed by identifier, contact or group.",
        inputSchema: object(properties: [
            "identifiers": array(
                of: ["type": "string"], "Only the containers with these identifiers."),
            "contactIdentifier": string(
                "Only the container of the contact with this identifier."),
            "groupIdentifier": string("Only the container of the group with this identifier."),
            "limit": limit("containers", range: Configuration.containerLimitRange, default: Configuration.defaultContainerLimit),
            "offset": offset("containers"),
        ]),
        annotations: readOnly, effect: .read, on: "container")

    static let listGroups = Tool(
        name: listGroupsName,
        title: "List contact groups",
        description: "List contact groups, which Contacts.app calls Lists, optionally narrowed by identifier, account or parent group.",
        inputSchema: object(properties: [
            "identifiers": array(of: ["type": "string"], "Only the groups with these identifiers."),
            "containerIdentifier": string("Only the groups in the container with this identifier."),
            "parentGroupIdentifier": string("Only the subgroups of the group with this identifier."),
            "limit": limit("groups", range: Configuration.groupLimitRange, default: Configuration.defaultGroupLimit),
            "offset": offset("groups"),
        ]),
        annotations: readOnly, effect: .read, on: "group")

    static let search = Tool(
        name: searchName,
        title: "Search contacts",
        description: "Find contacts by name, email address, phone number, identifier, group or account.",
        inputSchema: object(properties: [
            "name": string("Contacts whose name matches."),
            "emailAddress": string("Contacts with this email address."),
            "phoneNumber": string("Contacts with this phone number."),
            "identifiers": array(of: ["type": "string"], "The contacts with these identifiers."),
            "groupIdentifier": string("The members of the group with this identifier."),
            "containerIdentifier": string("The contacts of the container with this identifier."),
            "unifyResults": boolean(
                "Whether linked contacts are one contact (true) or each account's own contact (false).",
                default: true),
            "sortOrder": names(
                ContactSortOrder.allCases.map(\.rawValue),
                "The order of the contacts."),
            "limit": limit("contacts", range: Configuration.contactLimitRange, default: Configuration.defaultContactLimit),
            "offset": offset("contacts"),
        ]),
        annotations: readOnly, effect: .read, on: "contact")

    static let get = Tool(
        name: getName,
        title: "Read a contact",
        description: "Read one contact by identifier, unified or as its account stores it.",
        inputSchema: object(
            properties: [
                "identifier": contactIdentifier,
                "unified": boolean(
                    "Whether to read the unified contact (true) or the stored one (false).",
                    default: true),
            ].merging(windowArguments) { _, new in new }, required: ["identifier"]),
        annotations: readOnly, effect: .read, on: "contact")

    static let getMe = Tool(
        name: getMeName,
        title: "Read my contact card",
        description: "Read the contact that Contacts.app shows as My Card.",
        inputSchema: object(properties: windowArguments),
        annotations: readOnly, effect: .read, on: "contact")

    static let getImage = Tool(
        name: getImageName,
        title: "Read a contact's image",
        description: "Read the picture or the thumbnail of one contact.",
        inputSchema: object(
            properties: [
                "identifier": contactIdentifier,
                "thumbnail": boolean("Whether to read the thumbnail instead of the full picture.", default: false),
            ], required: ["identifier"]),
        annotations: readOnly, effect: .read, on: "contact image")

    static let exportVCard = Tool(
        name: exportVCardName,
        title: "Export contacts as vCard",
        description: "Convert contacts to vCard text.",
        inputSchema: object(
            properties: [
                "identifiers": array(
                    of: ["type": "string"],
                    "The identifiers of the contacts to convert."),
            ].merging(windowArguments) { _, new in new }, required: ["identifiers"]),
        annotations: readOnly, effect: .read, on: "contact")

    static let importVCard = Tool(
        name: importVCardName,
        title: "Import contacts from vCard",
        description: "Add the contacts held in vCard text to an account.",
        inputSchema: object(
            properties: [
                "vCard": string(
                    "The vCard text."),
                "containerIdentifier": string("The identifier of the account to add them to."),
                "transactionAuthor": transactionAuthor,
            ], required: ["vCard"]),
        annotations: additive, effect: .create, on: "contact")

    static let changeHistory = Tool(
        name: changeHistoryName,
        title: "Read the change history",
        description: "List the changes made to contacts and groups, optionally since a history token.",
        inputSchema: object(properties: [
            "startingToken": string("A history token: only the changes after it."),
            "includeGroupChanges": boolean("Whether group changes are listed too.", default: false),
            "shouldUnifyResults": boolean("Whether linked contacts are one contact.", default: true),
            "excludedTransactionAuthors": array(
                of: ["type": "string"], "Transaction authors whose changes are left out."),
            "limit": limit("events", range: Configuration.historyLimitRange, default: Configuration.defaultHistoryLimit),
            "offset": offset("events"),
        ]),
        annotations: readOnly, effect: .read, on: "change history")

    static let create = Tool(
        name: createName,
        title: "Create a contact",
        description: "Create one contact in an account.",
        inputSchema: object(
            properties: contactProperties(clearing: false).merging([
                "containerIdentifier": string("The identifier of the account to add it to.")
            ]) { _, new in new }),
        annotations: additive, effect: .create, on: "contact")

    static let update = Tool(
        name: updateName,
        title: "Change a contact",
        description: "Change properties of one stored contact.",
        inputSchema: object(
            properties: contactProperties(clearing: true).merging([
                "identifier": storedContactIdentifier,
                "expected_name": string(contactNameHelp),
                "confirm": boolean("True to go ahead with replacing the list or picture.", default: false),
            ]) { _, new in new },
            required: ["identifier"],
            dependentRequired: Dictionary(
                uniqueKeysWithValues: ContactTools.replacingArguments.map { ($0, ["confirm", "expected_name"]) })),
        annotations: replacing, effect: .update, on: "contact",
        unconfirmedBecause:
            "Setting a plain property, a birthday or a date is an ordinary edit that shows at once on the card; a list, which replaces the whole list, and an image, which replaces the picture, are refused without confirm=true and expected_name.")

    static let delete = Tool(
        name: deleteName,
        title: "Delete a contact",
        description: "Delete one stored contact permanently.",
        inputSchema: object(
            properties: [
                "identifier": storedContactIdentifier, "expected_name": string(contactNameHelp), "confirm": confirm,
                "transactionAuthor": transactionAuthor,
            ],
            required: ["identifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "contact")

    static let createGroup = Tool(
        name: createGroupName,
        title: "Create a group",
        description: "Create one group in an account.",
        inputSchema: object(
            properties: [
                "name": string("The group's name."),
                "containerIdentifier": string("The identifier of the account to add it to."),
                "transactionAuthor": transactionAuthor,
            ], required: ["name"]),
        annotations: additive, effect: .create, on: "group")

    static let renameGroup = Tool(
        name: renameGroupName,
        title: "Rename a group",
        description: "Rename one group.",
        inputSchema: object(
            properties: [
                "identifier": groupIdentifier, "expected_name": string(groupNameHelp), "name": string("The group's new name."),
                "transactionAuthor": transactionAuthor,
            ],
            required: ["identifier", "expected_name", "name"]),
        annotations: changing, effect: .update, on: "group")

    static let deleteGroup = Tool(
        name: deleteGroupName,
        title: "Delete a group",
        description: "Delete one group permanently, keeping its contacts.",
        inputSchema: object(
            properties: [
                "identifier": groupIdentifier, "expected_name": string(groupNameHelp), "confirm": confirm,
                "transactionAuthor": transactionAuthor,
            ],
            required: ["identifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "group")

    static let addMember = Tool(
        name: addMemberName,
        title: "Add a contact to a group",
        description: "Add one stored contact to a group.",
        inputSchema: object(
            properties: [
                "contactIdentifier": string(
                    "The identifier of the stored contact, not of a unified one."),
                "groupIdentifier": groupIdentifier,
                "transactionAuthor": transactionAuthor,
            ], required: ["contactIdentifier", "groupIdentifier"]),
        annotations: changing, effect: .update, on: "group membership")

    static let addSubgroup = Tool(
        name: addSubgroupName,
        title: "Add a subgroup to a group",
        description: "Nest one group inside another.",
        inputSchema: object(
            properties: [
                "subgroupIdentifier": string("The identifier of the group to nest."),
                "groupIdentifier": string("The identifier of the parent group."),
                "transactionAuthor": transactionAuthor,
            ], required: ["subgroupIdentifier", "groupIdentifier"]),
        annotations: changing, effect: .update, on: "subgroup")

    static let removeSubgroup = Tool(
        name: removeSubgroupName,
        title: "Remove a subgroup from a group",
        description: "Remove a nested group from its parent group, keeping both groups.",
        inputSchema: object(
            properties: [
                "subgroupIdentifier": string("The identifier of the nested group."),
                "groupIdentifier": string("The identifier of the parent group."),
                "expected_name": string(
                    "The nested group's present name."),
                "transactionAuthor": transactionAuthor,
            ], required: ["subgroupIdentifier", "groupIdentifier", "expected_name"]),
        annotations: changing, effect: .update, on: "subgroup")
}
