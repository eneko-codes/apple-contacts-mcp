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
    public static let updateGroupName = "contacts_update_group"
    public static let deleteGroupName = "contacts_delete_group"
    public static let addMemberName = "contacts_add_member"
    public static let addSubgroupName = "contacts_add_subgroup"
    public static let removeSubgroupName = "contacts_remove_subgroup"
    public static let getPersonName = "contacts_get_person"
    public static let updatePersonName = "contacts_update_person"
    public static let createPersonElementName = "contacts_create_person_element"
    public static let updatePersonElementName = "contacts_update_person_element"
    public static let deletePersonElementName = "contacts_delete_person_element"
    public static let addPersonToGroupName = "contacts_add_person_to_group"
    public static let removePersonFromGroupName = "contacts_remove_person_from_group"

    public static func all() -> [Tool] {
        [
            status, listContainers, listGroups, search, get, getMe, getImage, exportVCard, importVCard, changeHistory,
            create, update, delete, createGroup, updateGroup, deleteGroup, addMember, addSubgroup,
            removeSubgroup, getPerson, updatePerson, createPersonElement, updatePersonElement, deletePersonElement,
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
        integer("Maximum number of \(things) in one page.", range: range, default: def)
    }

    static func offset(_ things: String) -> Value {
        integer(
            "Number of \(things) to skip. A result that does not hold every one says, in its first lines, the offset to pass for the next page.",
            range: Configuration.offsetRange, default: 0)
    }

    static let characterOffset = integer(
        "Number of characters of the text to skip. A result that does not hold all of it says, in its first lines, the value to pass for the rest.",
        range: Configuration.offsetRange, default: 0)

    static let maxCharacters = integer(
        "The most characters of the text to return.", range: Configuration.maxCharactersRange,
        default: Configuration.defaultMaxCharacters)

    static let windowArguments: [String: Value] = [
        "character_offset": characterOffset, "max_characters": maxCharacters,
    ]

    static let confirm: Value = [
        "type": "boolean", "default": false, "description": "Must be true. Without it the call is refused.",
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

    static let frameworkNames =
        "Argument and result names are Contacts.framework's (CNContact, CNGroup and CNContainer properties, in camelCase)."

    static let dictionaryNames =
        "Argument and result names are Contacts.app's scripting dictionary's, written with underscores (first_name, birth_date, element, id), not Contacts.framework's."

    static let transactionAuthor = string(
        "CNSaveRequest.transactionAuthor: a name recorded with this change, which contacts_get_change_history can exclude with excludedTransactionAuthors. At most \(Configuration.transactionAuthorWidth) characters.")

    static let contactIdentifier = string(
        "The contact's CNContact.identifier, as contacts_search_contacts returns it.")

    static let groupIdentifier = string("The group's CNGroup.identifier, as contacts_list_groups returns it.")

    static let storedContactIdentifier = string(
        "The stored contact's CNContact.identifier: contacts_search_contacts with unifyResults=false returns it. The identifier of a unified contact that links several contacts is not found.")

    static let contactNameHelp =
        "The stored contact's present displayName, as contacts_get_contact returns it with unified=false (a listing clips a name to \(Configuration.rowFieldWidth) characters). The call is refused and nothing is changed when the present name differs; letter case and surrounding spaces are ignored."

    static let groupNameHelp =
        "The group's present name, as contacts_list_groups returns it. The call is refused and nothing is changed when the present name differs; letter case and surrounding spaces are ignored."

    static let contactFields = """
        identifier, displayName (the full name, or organizationName when the contact has no personal name), contactType, \
        namePrefix, givenName, middleName, familyName, previousFamilyName, nameSuffix, nickname, organizationName, \
        departmentName, jobTitle, phoneticGivenName, phoneticMiddleName, phoneticFamilyName, phoneticOrganizationName, \
        phoneNumbers, emailAddresses, urlAddresses and contactRelations (each entry: identifier, label, localizedLabel, \
        value), postalAddresses (value: street, subLocality, city, subAdministrativeArea, state, postalCode, country, \
        isoCountryCode), socialProfiles (value: urlString, username, userIdentifier, service), instantMessageAddresses \
        (value: username, service), birthday and nonGregorianBirthday (calendar, era, year, month, day, isLeapMonth), \
        dates (each entry: identifier, label, localizedLabel, value as DateComponents) and imageDataAvailable
        """

    static let rowFields = """
        identifier, displayName, contactType, givenName, familyName, nickname, organizationName, jobTitle, \
        phoneNumbers and emailAddresses (each entry: identifier, label, localizedLabel, value), each text clipped to \
        \(Configuration.rowFieldWidth) characters
        """

    static let groupFields = "identifier, name, containerIdentifier and containerName"

    static let labelHelp = """
        The raw label: CNLabelHome (\(CNLabelHome)), CNLabelWork (\(CNLabelWork)), CNLabelOther \
        (\(CNLabelOther)), CNLabelSchool (\(CNLabelSchool)), \
        CNLabelPhoneNumberMobile (\(CNLabelPhoneNumberMobile)), CNLabelPhoneNumberMain \
        (\(CNLabelPhoneNumberMain)), CNLabelPhoneNumberiPhone (\(CNLabelPhoneNumberiPhone)), \
        CNLabelEmailiCloud (\(CNLabelEmailiCloud)), CNLabelURLAddressHomePage (\(CNLabelURLAddressHomePage)), \
        or any text of your own. Left out: a new entry has no label, and an entry kept by its identifier keeps \
        its own. "" removes the label.
        """

    private static func labeledValues(_ value: Value, _ description: String) -> Value {
        array(
            of: object(
                properties: [
                    "identifier": string(
                        "CNLabeledValue.identifier of an entry the contact already has, as contacts_get_contact returns it, to keep it; left out for a new entry."),
                    "label": string(labelHelp),
                    "value": value,
                ], required: ["value"]),
            description)
    }

    private static let postalAddress = object(
        properties: [
            "street": string("CNPostalAddress.street."), "subLocality": string("CNPostalAddress.subLocality."),
            "city": string("CNPostalAddress.city."),
            "subAdministrativeArea": string("CNPostalAddress.subAdministrativeArea."),
            "state": string("CNPostalAddress.state."), "postalCode": string("CNPostalAddress.postalCode."),
            "country": string("CNPostalAddress.country."),
            "isoCountryCode": string("CNPostalAddress.isoCountryCode."),
        ], description: "CNPostalAddress; at least one part is not empty.")

    private static let socialProfile = object(
        properties: [
            "urlString": string("CNSocialProfile.urlString."), "username": string("CNSocialProfile.username."),
            "userIdentifier": string("CNSocialProfile.userIdentifier."),
            "service": string(
                "CNSocialProfile.service: CNSocialProfileServiceFacebook (\(CNSocialProfileServiceFacebook)), Twitter (\(CNSocialProfileServiceTwitter)), LinkedIn (\(CNSocialProfileServiceLinkedIn)) and the other constants, or any text."),
        ], description: "CNSocialProfile; at least one part is not empty.")

    private static let instantMessage = object(
        properties: [
            "username": string("CNInstantMessageAddress.username."),
            "service": string(
                "CNInstantMessageAddress.service: CNInstantMessageServiceSkype (\(CNInstantMessageServiceSkype)), AIM (\(CNInstantMessageServiceAIM)) and the other constants, or any text."),
        ], required: ["username"], description: "CNInstantMessageAddress.")

    private static let dateParts: [String: Value] = [
        "year": ["type": "integer", "description": "Optional for a Gregorian date: a birthday may have no year."],
        "month": ["type": "integer", "description": "The month, 1 to 12 (1 to 13 in a non-Gregorian calendar)."],
        "day": ["type": "integer", "description": "The day of the month, from 1."],
    ]

    private static let gregorianDate = object(
        properties: dateParts, required: ["month", "day"], description: "DateComponents in the Gregorian calendar.")

    private static let nonGregorianDate = object(
        properties: dateParts.merging([
            "calendar": names(Array(Arguments.nonGregorianCalendars.keys.sorted()), "The calendar of the date."),
            "era": ["type": "integer", "description": "The era."],
            "isLeapMonth": boolean("Whether the month is a leap month."),
        ]) { _, new in new }, required: ["calendar", "year", "month", "day"],
        description: "DateComponents in the Chinese, Hebrew or Islamic calendar, the only ones CNContact.nonGregorianBirthday takes.")

    static func contactProperties(clearing: Bool) -> [String: Value] {
        let empty = clearing ? " \"\" empties it." : ""
        let replaces =
            clearing
            ? "Replaces the whole list: an entry whose identifier is not passed is removed, an entry passed with its identifier keeps it and its label unless label is given, its value is replaced as a whole, and the result says what was removed. [] empties it."
            : "The entries."
        func text(_ property: String) -> Value { string("CNContact.\(property).\(empty)") }
        return [
            "contactType": names(ContactType.allCases.map(\.rawValue), "CNContactType."),
            "namePrefix": text("namePrefix"), "givenName": text("givenName"), "middleName": text("middleName"),
            "familyName": text("familyName"), "previousFamilyName": text("previousFamilyName"),
            "nameSuffix": text("nameSuffix"), "nickname": text("nickname"),
            "organizationName": text("organizationName"), "departmentName": text("departmentName"),
            "jobTitle": text("jobTitle"), "phoneticGivenName": text("phoneticGivenName"),
            "phoneticMiddleName": text("phoneticMiddleName"), "phoneticFamilyName": text("phoneticFamilyName"),
            "phoneticOrganizationName": text("phoneticOrganizationName"),
            "phoneNumbers": labeledValues(string("The number as text."), "CNContact.phoneNumbers. \(replaces)"),
            "emailAddresses": labeledValues(string("The address."), "CNContact.emailAddresses. \(replaces)"),
            "urlAddresses": labeledValues(string("The URL."), "CNContact.urlAddresses. \(replaces)"),
            "contactRelations": labeledValues(
                string("The related person's name. CNContactRelation.name."),
                "CNContact.contactRelations; the label says how they are related, such as CNLabelContactRelationSister (\(CNLabelContactRelationSister)). \(replaces)"),
            "postalAddresses": labeledValues(postalAddress, "CNContact.postalAddresses. \(replaces)"),
            "socialProfiles": labeledValues(socialProfile, "CNContact.socialProfiles. \(replaces)"),
            "instantMessageAddresses": labeledValues(instantMessage, "CNContact.instantMessageAddresses. \(replaces)"),
            "dates": labeledValues(
                gregorianDate,
                "CNContact.dates, each labeled such as CNLabelDateAnniversary (\(CNLabelDateAnniversary)). \(replaces)"),
            "birthday": object(
                properties: dateParts, description: "CNContact.birthday, Gregorian.\(clearing ? " {} removes it." : "")"),
            "nonGregorianBirthday": object(
                properties: nonGregorianDate.objectValue?["properties"]?.objectValue ?? [:],
                description: "CNContact.nonGregorianBirthday: Chinese, Hebrew or Islamic only.\(clearing ? " {} removes it." : "")"),
            "imagePath": string(
                "The path of an image file in ~/Downloads, absolute or starting with ~/, to store as CNContact.imageData; the file is read, never changed, and a file elsewhere is refused.\(empty)"),
            "transactionAuthor": transactionAuthor,
        ]
    }

    static let status = Tool(
        name: statusName,
        title: "Contacts permission status",
        description: """
            Reports whether Contacts access (Contacts.framework) and Automation of Contacts.app are granted, and whether Contacts.app is running. It reads no contact and asks macOS for no permission; with Contacts.app running and Automation granted it sends one Apple event, which reads Contacts.app's unsaved property. Its names belong to neither vocabulary of the other tools.

            Returns JSON with authorizationStatus (notDetermined, restricted, denied or authorized), sortOrder and countryCode (CNContactsUserDefaults), currentHistoryToken (base64, null without access), contactsApp (running, not running or not installed), contactsAppAutomation (PERMITTED, NOT REQUESTED YET, DENIED or unknown while Contacts.app is not running), contactsAppHasUnsavedChanges (true, false or null when it cannot be read), binary (this server's path), imagesFolder (~/Downloads, the only folder an image is read from) and limits (contactsPerPage, containersPerPage, groupsPerPage, changeHistoryEventsPerPage, recordCharacters, exportedContactsAtMost, importedContactsAtMost and callTimeoutSeconds). When a permission is missing, lines before the JSON give the steps to grant it.
            """,
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "Contacts access")

    static let listContainers = Tool(
        name: listContainersName,
        title: "List contact containers",
        description: """
            Lists CNContainer objects, the accounts that hold contacts and groups, with CNContactStore.containers(matching:). \(frameworkNames) At most one of identifiers, contactIdentifier and groupIdentifier narrows it.

            Returns \(Configuration.defaultContainerLimit) containers to a page, ordered by name then identifier, each with identifier, name, type (unassigned, local, exchange or cardDAV) and isDefault, which is whether it is CNContactStore.defaultContainerIdentifier.
            """,
        inputSchema: object(properties: [
            "identifiers": array(
                of: ["type": "string"], "Only the containers with these CNContainer.identifier values, as contacts_list_containers returns them."),
            "contactIdentifier": string(
                "Only the container of this contact, as contacts_search_contacts returns its identifier. Contacts finds nothing for the identifier of a unified contact with several linked contacts: search with unifyResults=false."),
            "groupIdentifier": string("Only the container of this group, as contacts_list_groups returns its identifier."),
            "limit": limit("containers", range: Configuration.containerLimitRange, default: Configuration.defaultContainerLimit),
            "offset": offset("containers"),
        ]),
        annotations: readOnly, effect: .read, on: "container")

    static let listGroups = Tool(
        name: listGroupsName,
        title: "List contact groups",
        description: """
            Lists CNGroup objects, which Contacts.app calls Lists, with CNContactStore.groups(matching:). \(frameworkNames) At most one of identifiers, containerIdentifier and parentGroupIdentifier narrows it. iCloud has no subgroups and Exchange has no groups.

            Returns \(Configuration.defaultGroupLimit) groups to a page, ordered by name then identifier, each with \(groupFields). Two groups can have the same name, even in different accounts; the identifier tells them apart and containerName says which account holds each.
            """,
        inputSchema: object(properties: [
            "identifiers": array(of: ["type": "string"], "Only the groups with these CNGroup.identifier values, as contacts_list_groups returns them."),
            "containerIdentifier": string("Only the groups in this container, as contacts_list_containers returns its identifier."),
            "parentGroupIdentifier": string("Only the subgroups of this group, as contacts_list_groups returns its identifier."),
            "limit": limit("groups", range: Configuration.groupLimitRange, default: Configuration.defaultGroupLimit),
            "offset": offset("groups"),
        ]),
        annotations: readOnly, effect: .read, on: "group")

    static let search = Tool(
        name: searchName,
        title: "Search contacts",
        description: """
            Finds contacts with CNContactFetchRequest. \(frameworkNames) At most one of name, emailAddress, phoneNumber, identifiers, groupIdentifier and containerIdentifier narrows it, because Contacts does not support compound predicates; none lists every contact. Contacts has no predicate for an organization, a nickname or a note.

            Returns \(Configuration.defaultContactLimit) contacts to a page in sortOrder, then identifier, each with \(rowFields).
            """,
        inputSchema: object(properties: [
            "name": string("CNContact.predicateForContacts(matchingName:): contacts whose name matches."),
            "emailAddress": string("CNContact.predicateForContacts(matchingEmailAddress:)."),
            "phoneNumber": string("CNContact.predicateForContacts(matching: CNPhoneNumber)."),
            "identifiers": array(of: ["type": "string"], "CNContact.predicateForContacts(withIdentifiers:), as contacts_search_contacts returns identifiers."),
            "groupIdentifier": string("The members of this group, as contacts_list_groups returns its identifier: CNContact.predicateForContactsInGroup(withIdentifier:)."),
            "containerIdentifier": string("The contacts of this container, as contacts_list_containers returns its identifier: CNContact.predicateForContactsInContainer(withIdentifier:)."),
            "unifyResults": boolean(
                "CNContactFetchRequest.unifyResults: whether linked contacts come back as one. false returns each contact the account stores, the identifiers contacts_add_member takes.",
                default: true),
            "sortOrder": names(
                ContactSortOrder.allCases.map(\.rawValue),
                "CNContactSortOrder. Default userDefault, the order set in Contacts settings."),
            "limit": limit("contacts", range: Configuration.contactLimitRange, default: Configuration.defaultContactLimit),
            "offset": offset("contacts"),
        ]),
        annotations: readOnly, effect: .read, on: "contact")

    static let get = Tool(
        name: getName,
        title: "Read a contact",
        description: """
            Reads one contact with CNContactStore.unifiedContact(withIdentifier:), or with unified=false the contact the account stores. \(frameworkNames) The note is not read: Contacts.framework gives it only to apps holding the com.apple.developer.contacts.notes entitlement, which this server cannot carry.

            Returns the contact as JSON in a window of \(Configuration.defaultMaxCharacters) characters, with \(contactFields). The note is not in it.
            """,
        inputSchema: object(
            properties: [
                "identifier": contactIdentifier,
                "unified": boolean(
                    "Whether to read the unified contact (true) or the stored one (false). The unified contact can have another identifier.",
                    default: true),
            ].merging(windowArguments) { _, new in new }, required: ["identifier"]),
        annotations: readOnly, effect: .read, on: "contact")

    static let getMe = Tool(
        name: getMeName,
        title: "Read my contact card",
        description: """
            Reads the contact that Contacts.app shows as My Card, with CNContactStore.unifiedMeContact(withKeysToFetch:). \(frameworkNames)

            Returns the contact as JSON in a window of \(Configuration.defaultMaxCharacters) characters, with \(contactFields), or a sentence saying that no My Card is set and contact null.
            """,
        inputSchema: object(properties: windowArguments),
        annotations: readOnly, effect: .read, on: "contact")

    static let getImage = Tool(
        name: getImageName,
        title: "Read a contact's image",
        description: """
            Reads CNContact.imageData, or with thumbnail=true CNContact.thumbnailImageData, of a unified contact. \(frameworkNames)

            Returns a sentence naming the contact (displayName and identifier) and the image as JPEG, redrawn to at most \(ContactPhoto.longestSide) pixels on its long side and \(ContactPhoto.longestBytes) bytes; or a sentence saying the contact has none.
            """,
        inputSchema: object(
            properties: [
                "identifier": contactIdentifier,
                "thumbnail": boolean("Read thumbnailImageData instead of imageData.", default: false),
            ], required: ["identifier"]),
        annotations: readOnly, effect: .read, on: "contact image")

    static let exportVCard = Tool(
        name: exportVCardName,
        title: "Export contacts as vCard",
        description: """
            Serializes unified contacts with CNContactVCardSerialization.data(with:), which leaves out the note. \(frameworkNames) No file is written: the vCard comes back as text.

            Returns a line naming each contact exported (displayName and identifier, up to \(Configuration.noticeItemsListed) and a count of the rest), then the vCard text in a window of \(Configuration.defaultMaxCharacters) characters, for \(Configuration.exportedContactsRange.lowerBound) to \(Configuration.exportedContactsRange.upperBound) contacts.
            """,
        inputSchema: object(
            properties: [
                "identifiers": array(
                    of: ["type": "string"],
                    "The contacts to export, as contacts_search_contacts returns their identifiers; at most \(Configuration.exportedContactsRange.upperBound)."),
            ].merging(windowArguments) { _, new in new }, required: ["identifiers"]),
        annotations: readOnly, effect: .read, on: "contact")

    static let importVCard = Tool(
        name: importVCardName,
        title: "Import contacts from vCard",
        description: """
            Parses vCard text with CNContactVCardSerialization.contacts(with:) and adds every contact it holds to a container with CNSaveRequest.add, in one save. \(frameworkNames) It does not look for duplicates. contacts_delete_contact undoes each added contact. Contacts.framework stops reading at a card it cannot parse, so each card is read on its own. It cannot store a NOTE without the notes entitlement: the contact is added without it. No file is read: the vCard is the text passed in.

            Returns the added contacts, at most \(Configuration.importedContactsLimit), each with identifier, displayName and contactType. When a card could not be read, or a contact lost its note, the first lines say which, up to \(Configuration.noticeItemsListed) of each.
            """,
        inputSchema: object(
            properties: [
                "vCard": string(
                    "vCard text, at most \(Configuration.vCardCharactersLimit) characters and \(Configuration.importedContactsLimit) contacts."),
                "containerIdentifier": string("The container to add them to, as contacts_list_containers returns its identifier. Left out: the default container."),
                "transactionAuthor": transactionAuthor,
            ], required: ["vCard"]),
        annotations: additive, effect: .create, on: "contact")

    static let changeHistory = Tool(
        name: changeHistoryName,
        title: "Read the change history",
        description: """
            Reads CNChangeHistoryFetchRequest events with CNContactStore.enumeratorForChangeHistoryFetchRequest. \(frameworkNames) Without startingToken the history starts with a dropEverything event followed by an addContact event for every contact, and with includeGroupChanges one for every group too.

            Returns currentHistoryToken (as of the call, base64) and \(Configuration.defaultHistoryLimit) events to a page in the order Contacts gives them, each with type (dropEverything, addContact, updateContact, deleteContact, addGroup, updateGroup, deleteGroup, addMemberToGroup, removeMemberFromGroup, addSubgroupToGroup or removeSubgroupFromGroup) and, as the type has them: contact or member (\(rowFields)), group or subgroup (\(groupFields)), containerIdentifier with containerName, and contactIdentifier or groupIdentifier alone for a deleted contact or group, whose name no longer exists.
            """,
        inputSchema: object(properties: [
            "startingToken": string("A currentHistoryToken from an earlier call or from contacts_status: only what changed after it is returned. A token from a call whose pages were not all read skips the events never read."),
            "includeGroupChanges": boolean("Also return group changes.", default: false),
            "shouldUnifyResults": boolean("Return unified contacts rather than the stored ones.", default: true),
            "excludedTransactionAuthors": array(
                of: ["type": "string"], "Leave out changes made with these transactionAuthor values."),
            "limit": limit("events", range: Configuration.historyLimitRange, default: Configuration.defaultHistoryLimit),
            "offset": offset("events"),
        ]),
        annotations: readOnly, effect: .read, on: "change history")

    static let create = Tool(
        name: createName,
        title: "Create a contact",
        description: """
            Saves a new CNMutableContact to a container with CNSaveRequest.add. \(frameworkNames) It does not look for duplicates. The account syncs it to every device; contacts_delete_contact undoes it.

            Returns a first line saying that the contact was created, with its displayName and identifier, then the saved contact as JSON in a window of \(Configuration.defaultMaxCharacters) characters, with \(contactFields).
            """,
        inputSchema: object(
            properties: contactProperties(clearing: false).merging([
                "containerIdentifier": string("The container, as contacts_list_containers returns its identifier. Left out: the default container.")
            ]) { _, new in new }),
        annotations: additive, effect: .create, on: "contact")

    static let update = Tool(
        name: updateName,
        title: "Change a contact",
        description: """
            Changes properties of one stored contact with CNSaveRequest.update. \(frameworkNames) A property left out stays as it is. A list replaces the whole list, and imagePath replaces the whole picture. The previous values are overwritten and this server cannot restore them; the account syncs the change to every device. It cannot save a contact that has a note: Contacts fails to save it and nothing changes.

            Returns a first line naming the contact and the properties changed, a line for each list given (how many entries it held before and after, and which it removed, each by label and identifier), then the saved contact as JSON in a window of \(Configuration.defaultMaxCharacters) characters, with \(contactFields).

            Refuses a list or imagePath without confirm=true and expected_name, and a call whose expected_name differs from the contact's present name.
            """,
        inputSchema: object(
            properties: contactProperties(clearing: true).merging([
                "identifier": storedContactIdentifier,
                "expected_name": string(contactNameHelp + " Required with a list or imagePath."),
                "confirm": boolean("Must be true when a list or imagePath is given: the call is refused without it.", default: false),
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
        description: """
            Permanently removes one stored contact with CNSaveRequest.delete. \(frameworkNames) Contacts has no trash, the account syncs the removal to every device, and nothing can read the contact afterwards.

            Returns a first line naming the contact deleted, then JSON with removed: the contact once, as it was, with \(contactFields).

            Refuses a call without confirm=true and a call whose expected_name differs from the contact's present name.
            """,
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
        description: """
            Saves a new CNMutableGroup to a container with CNSaveRequest.add. \(frameworkNames) Exchange has no groups. contacts_delete_group undoes it.

            Returns a first line naming the new group, then JSON with group: \(groupFields).
            """,
        inputSchema: object(
            properties: [
                "name": string("CNGroup.name."),
                "containerIdentifier": string("The container, as contacts_list_containers returns its identifier. Left out: the default container."),
                "transactionAuthor": transactionAuthor,
            ], required: ["name"]),
        annotations: additive, effect: .create, on: "group")

    static let updateGroup = Tool(
        name: updateGroupName,
        title: "Rename a group",
        description: """
            Changes a group's name with CNSaveRequest.update. \(frameworkNames) The previous name is overwritten.

            Returns a first line naming the old and the new name, then JSON with group: \(groupFields).
            """,
        inputSchema: object(
            properties: ["identifier": groupIdentifier, "name": string("The new CNGroup.name."), "transactionAuthor": transactionAuthor],
            required: ["identifier", "name"]),
        annotations: changing, effect: .update, on: "group")

    static let deleteGroup = Tool(
        name: deleteGroupName,
        title: "Delete a group",
        description: """
            Permanently removes one group with CNSaveRequest.delete. \(frameworkNames) The contacts in it are kept.

            Returns a first line naming the group deleted, then JSON with removed: the group as it was, with \(groupFields).

            Refuses a call without confirm=true and a call whose expected_name differs from the group's present name.
            """,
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
        description: """
            Adds one stored contact to one group, addressed by identifier, with CNSaveRequest.addMember, then reads the group's members to check it took effect. \(frameworkNames) No other group changes, whatever its name.

            Returns a first line naming the contact and the group, then JSON with group (\(groupFields)) and contact (\(rowFields)).

            Refuses a contact that has a note: Contacts cannot save it.
            """,
        inputSchema: object(
            properties: [
                "contactIdentifier": string(
                    "The stored contact's CNContact.identifier: contacts_search_contacts with unifyResults=false returns it. A unified contact is not accepted."),
                "groupIdentifier": groupIdentifier,
                "transactionAuthor": transactionAuthor,
            ], required: ["contactIdentifier", "groupIdentifier"]),
        annotations: changing, effect: .update, on: "group membership")

    static let addSubgroup = Tool(
        name: addSubgroupName,
        title: "Add a subgroup to a group",
        description: """
            Makes one group a subgroup of another with CNSaveRequest.addSubgroup. \(frameworkNames) iCloud has no subgroups.

            Returns a first line naming both groups, then JSON with subgroup and group, each with \(groupFields).
            """,
        inputSchema: object(
            properties: [
                "subgroupIdentifier": string("The group to nest, as contacts_list_groups returns its identifier."),
                "groupIdentifier": string("The parent group, as contacts_list_groups returns its identifier."),
                "transactionAuthor": transactionAuthor,
            ], required: ["subgroupIdentifier", "groupIdentifier"]),
        annotations: changing, effect: .update, on: "subgroup")

    static let removeSubgroup = Tool(
        name: removeSubgroupName,
        title: "Remove a subgroup from a group",
        description: """
            Takes one group out of another with CNSaveRequest.removeSubgroup. \(frameworkNames) The subgroup is kept.

            Returns a first line naming both groups, then JSON with subgroup and group, each with \(groupFields).

            Refuses a call whose expected_name differs from the subgroup's present name.
            """,
        inputSchema: object(
            properties: [
                "subgroupIdentifier": string("The nested group, as contacts_list_groups returns its identifier."),
                "groupIdentifier": string("The parent group, as contacts_list_groups returns its identifier."),
                "expected_name": string(
                    "The subgroup's present name, as contacts_list_groups returns it. The call is refused and nothing is changed when the present name differs; letter case and surrounding spaces are ignored."),
                "transactionAuthor": transactionAuthor,
            ], required: ["subgroupIdentifier", "groupIdentifier", "expected_name"]),
        annotations: changing, effect: .update, on: "subgroup")
}
