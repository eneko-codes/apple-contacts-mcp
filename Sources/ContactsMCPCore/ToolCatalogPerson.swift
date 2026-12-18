import Foundation

extension ToolCatalog {

    static let personID = string(
        "The person's id: the contact's CNContact.identifier, as contacts_search_contacts returns it, or Contacts.app's own id for the person, as contacts_get_person returns it.")

    static let personNameHelp =
        "The person's present name, as contacts_get_person returns it in name (the full name, or the organisation's name). The call is refused and nothing is changed when the present name differs; letter case and surrounding spaces are ignored."

    static let personFields = """
        id, name (the person's full name, or the organisation's name), company (true for an organisation's card), birth_date (YYYY-MM-DD, the year 1604 \
        standing for a birthday without a year), vcard (version 3.0), groups (id and name of each), the properties \
        title, first_name, middle_name, last_name, suffix, maiden_name, nickname, organization, job_title, department, \
        phonetic_first_name, phonetic_middle_name, phonetic_last_name, home_page and note, and the elements: phones, \
        emails, urls and related_names (id, label, value), custom_dates (id, label, date as YYYY-MM-DD), addresses \
        (id, label, street, city, state, zip, country, country_code, formatted_address), instant_messages (id, label, \
        service_name, user_name) and social_profiles (id, service_name, user_name, user_identifier, url)
        """

    static let elementFields = """
        a first line naming the person, the kind of element and its label, then JSON with person (id and name), kind, \
        name (the element's name: its kind and label) and element: its id and the fields of its kind, which are label \
        and value for a phone, email, url or related_name; label and date for a custom_date; label, street, city, \
        state, zip, country, country_code and formatted_address for an address; label, service_name and user_name for \
        an instant_message; service_name, user_name, user_identifier and url for a social_profile
        """

    static let elementKind = names(
        PersonElementKind.allCases.map(\.rawValue),
        "Which element of the person: phone, email, url, address, instant_message, social_profile, related_name or custom_date.")

    static let elementID = string(
        "The element's id, as contacts_get_person returns it. It is Contacts.app's own id and differs from the CNLabeledValue.identifier that Contacts.framework gives for the same entry.")

    static let elementNameHelp =
        "The element's present name: its kind as the dictionary spells it (phone, email, url, address, instant message, social profile, related name, custom date), then its label as contacts_get_person returns it (a social profile's service_name), or the kind alone when it has no label. Examples: 'phone mobile', 'email', 'social profile Twitter'. The call is refused and nothing is changed when the present name differs; letter case and surrounding spaces are ignored."

    static func elementProperties() -> [String: Value] {
        [
            "element": elementKind,
            "label": string("The label as text, such as home, work or mobile, or any text of your own, as contacts_get_person returns labels. Not on a social_profile. \"\" empties it on an update."),
            "value": string("Text of a phone, email, url or related_name."),
            "date": object(
                properties: [
                    "year": ["type": "integer", "description": "The year."], "month": ["type": "integer", "description": "The month, 1 to 12."],
                    "day": ["type": "integer", "description": "The day of the month, from 1."],
                ], required: ["year", "month", "day"], description: "The date of a custom_date."),
            "street": string("Street of an address; several lines are separated by line breaks."),
            "city": string("City of an address."),
            "state": string("State, province or region of an address."),
            "zip": string("Zip or postal code of an address."),
            "country": string("Country of an address."),
            "country_code": string("Two-letter ISO country code of an address."),
            "subLocality": string("A part of Contacts.framework's CNPostalAddress that Contacts.app's address does not have: passing it is refused by name, and no address that holds one is changed."),
            "subAdministrativeArea": string("A part of Contacts.framework's CNPostalAddress that Contacts.app's address does not have: passing it is refused by name, and no address that holds one is changed."),
            "service_type": names(instantMessageServiceTypes, "The service of an instant_message."),
            "user_name": string("User name of an instant_message or social_profile."),
            "service_name": string("Service name of a social_profile, such as Twitter."),
            "user_identifier": string("User identifier of a social_profile."),
            "url": string("URL of a social_profile."),
        ]
    }

    static let propertyMeaning: [PersonProperty: String] = [
        .title: "The person's name prefix, such as Dr (the dictionary's title; not job_title).",
        .firstName: "The person's first name.", .middleName: "The person's middle name.",
        .lastName: "The person's last name.", .suffix: "The person's name suffix, such as Jr.",
        .maidenName: "The person's maiden name.", .nickname: "The person's nickname.",
        .organization: "The organisation that employs the person, or the name of an organisation's card.",
        .jobTitle: "The person's job title, such as Director.", .department: "The department the person works in.",
        .phoneticFirstName: "The phonetic spelling of the first name.",
        .phoneticMiddleName: "The phonetic spelling of the middle name.",
        .phoneticLastName: "The phonetic spelling of the last name.",
        .homePage: "The person's home page, as a URL.",
    ]

    static let groupID = string(
        "The group's id: its CNGroup.identifier, as contacts_list_groups returns it, or Contacts.app's own id for the group. A group is never found by name.")

    static let getPerson = Tool(
        name: getPersonName,
        title: "Read a person in Contacts.app",
        description: """
            Reads one person through Contacts.app's scripting dictionary by Apple events: the only route to the note. \(dictionaryNames) Contacts.app must be running; this server never launches it.

            Returns the person as JSON in a window of \(Configuration.defaultMaxCharacters) characters, with \(personFields).

            Refuses while Contacts.app holds unsaved changes.
            """,
        inputSchema: object(
            properties: ["id": personID].merging(windowArguments) { _, new in new }, required: ["id"]),
        annotations: readOnly, effect: .read, on: "contact")

    static let updatePerson = Tool(
        name: updatePersonName,
        title: "Change a person in Contacts.app",
        description: """
            Sets properties of one person through Contacts.app's scripting dictionary by Apple events, then saves with the save command and checks the unsaved property. \(dictionaryNames) Contacts.app must be running; any failure quits it without saving. Only the properties passed are set, and no element or group is touched. The previous values are overwritten and this server cannot restore them. A note replaces the whole note.

            Returns a first line naming the person and the properties saved, then the person as JSON in a window of \(Configuration.defaultMaxCharacters) characters, with the fields below, vcard being null: \(personFields).

            Refuses while Contacts.app holds unsaved changes, a birth_date without a year, a note or image_path without confirm=true and expected_name, and a call whose expected_name differs from the person's present name.
            """,
        inputSchema: object(
            properties: [
                "id": personID,
                "note": string(
                    "The note, replacing the whole of it. \"\" empties it. Requires confirm=true and expected_name."),
                "birth_date": object(
                    properties: [
                        "year": ["type": "integer", "description": "The year: the dictionary's date needs one."],
                        "month": ["type": "integer", "description": "The month, 1 to 12."],
                        "day": ["type": "integer", "description": "The day of the month, from 1."],
                    ], description: "The birth date property. {} removes it."),
                "image_path": string(
                    "The path of an image file in ~/Downloads, absolute or starting with ~/, to set as the person's image, converted to TIFF; the file is read, never changed, and a file elsewhere is refused. \"\" removes the image. Requires confirm=true and expected_name."),
                "expected_name": string(personNameHelp + " Required with a note or image_path."),
                "confirm": boolean("Must be true when note or image_path is given: the call is refused without it.", default: false),
            ].merging(
                Dictionary(
                    uniqueKeysWithValues: PersonProperty.writable.filter { $0 != .note }.map {
                        ($0.rawValue, string("\(propertyMeaning[$0] ?? $0.dictionaryName) \"\" empties it."))
                    })
            ) { _, new in new }, required: ["id"], dependentRequired: ["note": ["confirm", "expected_name"], "image_path": ["confirm", "expected_name"]]),
        annotations: replacing, effect: .update, on: "contact",
        unconfirmedBecause:
            "Setting a property other than the note or the image is an ordinary edit that shows at once on the card; a note, which replaces the whole note, and an image, which replaces the picture, are refused without confirm=true and expected_name.")

    static let createPersonElement = Tool(
        name: createPersonElementName,
        title: "Add an element to a person",
        description: """
            Makes one new element (a phone, email, url, address, instant_message, social_profile, related_name or custom_date) on one person through Contacts.app's scripting dictionary by Apple events, then saves and checks the unsaved property. \(dictionaryNames) Contacts.app must be running; any failure quits it without saving. No other element is touched or rewritten. contacts_delete_person_element undoes it.

            Returns \(elementFields).

            Refuses while Contacts.app holds unsaved changes, an argument the kind has no property for (naming it), subLocality and subAdministrativeArea, and a kind without its required property: value for a phone, email, url and related_name, date for a custom_date, user_name for an instant_message.
            """,
        inputSchema: object(
            properties: elementProperties().merging(["id": personID]) { _, new in new },
            required: ["id", "element"]),
        annotations: additive, effect: .create, on: "contact element")

    static let updatePersonElement = Tool(
        name: updatePersonElementName,
        title: "Change an element of a person",
        description: """
            Sets properties of one element of one person, addressed by its id, through Contacts.app's scripting dictionary by Apple events, then saves and checks the unsaved property. \(dictionaryNames) Contacts.app must be running; any failure quits it without saving. Only the properties passed are set: the rest of the element and every other element stay as they are. The previous values are overwritten and this server cannot restore them.

            Returns \(elementFields).

            Refuses while Contacts.app holds unsaved changes, an argument the kind has no property for (naming it), and subLocality and subAdministrativeArea.
            """,
        inputSchema: object(
            properties: elementProperties().merging(["id": personID, "element_id": elementID]) { _, new in new },
            required: ["id", "element", "element_id"]),
        annotations: replacing, effect: .update, on: "contact element",
        unconfirmedBecause:
            "An ordinary edit of one element's own properties: the receipt names the person and the element, the previous values can be read with contacts_get_person before the call, and nothing else about the person changes.")

    static let deletePersonElement = Tool(
        name: deletePersonElementName,
        title: "Delete an element of a person",
        description: """
            Permanently deletes one element of one person, addressed by its id, through Contacts.app's scripting dictionary by Apple events, then saves and checks the unsaved property. \(dictionaryNames) Contacts.app must be running; any failure quits it without saving. No other element is touched. This server cannot undo it.

            Returns \(elementFields), the element as it was before it was deleted.

            Refuses while Contacts.app holds unsaved changes, a call without confirm=true, and a call whose expected_name differs from the element's present name.
            """,
        inputSchema: object(
            properties: [
                "id": personID, "element": elementKind, "element_id": elementID,
                "expected_name": string(elementNameHelp), "confirm": confirm,
            ], required: ["id", "element", "element_id", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "contact element")

    static let addPersonToGroup = Tool(
        name: addPersonToGroupName,
        title: "Add a person to a group in Contacts.app",
        description: """
            Adds one person to one group, both addressed by id, with Contacts.app's add command through Apple events, then saves, checks the unsaved property and reads the person's groups back. \(dictionaryNames) Contacts.app must be running; any failure quits it without saving. No other group changes, whatever its name.

            Returns a first line naming the person and the group, then JSON with person (id and name), group (id and name) and groups: the person's groups afterwards, each with id and name, up to \(Configuration.groupsListed).

            Refuses while Contacts.app holds unsaved changes, and a group id Contacts.app does not know.
            """,
        inputSchema: object(properties: ["id": personID, "group_id": groupID], required: ["id", "group_id"]),
        annotations: changing, effect: .update, on: "group membership")

    static let removePersonFromGroup = Tool(
        name: removePersonFromGroupName,
        title: "Remove a person from a group in Contacts.app",
        description: """
            Removes one person from one group, both addressed by id, with Contacts.app's remove command through Apple events, then saves, checks the unsaved property and reads the person's groups back. \(dictionaryNames) Contacts.app must be running; any failure quits it without saving. The person is kept, and no other group changes, whatever its name.

            Returns a first line naming the person and the group, then JSON with person (id and name), group (id and name) and groups: the person's groups afterwards, each with id and name, up to \(Configuration.groupsListed).

            Refuses while Contacts.app holds unsaved changes, a group id Contacts.app does not know and a call whose expected_name differs from the person's present name.
            """,
        inputSchema: object(
            properties: ["id": personID, "group_id": groupID, "expected_name": string(personNameHelp)],
            required: ["id", "group_id", "expected_name"]),
        annotations: changing, effect: .update, on: "group membership")
}
