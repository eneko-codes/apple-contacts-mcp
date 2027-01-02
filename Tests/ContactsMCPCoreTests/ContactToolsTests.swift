import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("Contact tools against the in-memory store")
struct ContactToolsTests {

    private static func store() -> FakeContactStore {
        FakeContactStore(
            contacts: [
                Fixtures.contact("c-1", given: "Ada"), Fixtures.contact("c-2", given: "Boris"),
                Fixtures.contact("c-3", given: "Chloe"),
            ],
            groups: [Fixtures.group, Fixtures.sameNameGroup])
    }

    @Test("Every tool refuses an argument it does not list, naming the ones it takes")
    func unknownArgument() async {
        for tool in ToolCatalog.all() {
            let result = await call(tool.name, ["invented": "x"], store: Self.store())
            #expect(result.isError, "\(tool.name)")
            #expect(result.text.contains("'invented' is not an argument of \(tool.name)"), "\(tool.name)")
        }
    }

    @Test("Without authorization every contact tool is refused with the way to grant it")
    func unauthorized() async {
        let store = Self.store()
        store.status = .denied
        let result = await call(ToolCatalog.searchName, store: store)
        #expect(result.isError)
        #expect(result.text.contains("System Settings"))
    }

    @Test("Search takes one predicate and refuses two")
    func onePredicate() async {
        let result = await call(ToolCatalog.searchName, ["name": "Ada", "emailAddress": "x@example.com"], store: Self.store())
        #expect(result.isError)
        #expect(result.text.contains("one of name, emailAddress"))
    }

    @Test("Search finds by name and renders labels raw")
    func searchByName() async {
        let result = await call(ToolCatalog.searchName, ["name": "boris"], store: Self.store())
        let contacts = result.json["contacts"] as? [[String: Any]]
        #expect(contacts?.count == 1)
        #expect(contacts?.first?["identifier"] as? String == "c-2")
        let phones = contacts?.first?["phoneNumbers"] as? [[String: Any]]
        #expect(phones?.first?["label"] as? String == "_$!<Mobile>!$_")
    }

    @Test("Get returns the record and says where the note is")
    func get() async {
        let result = await call(ToolCatalog.getName, ["identifier": "c-1"], store: Self.store())
        #expect(!result.isError)
        #expect(result.json["givenName"] as? String == "Ada")
        #expect(result.json["note"] == nil)
        #expect(result.notices.contains("The note is not included. Read it with \(ToolCatalog.getPersonName)."))
        let missing = await call(ToolCatalog.getName, ["identifier": "nope"], store: Self.store())
        #expect(missing.isError)
        #expect(missing.text.contains("No contact has identifier 'nope'"))
    }

    @Test("A record is read through a window that resumes where the last ended")
    func recordWindow() async {
        let first = await call(ToolCatalog.getName, ["identifier": "c-1", "max_characters": 100], store: Self.store())
        #expect(first.notices.contains("Characters 1–100 of"))
        #expect(first.notices.contains("Pass character_offset=100 for the rest."))
        let second = await call(
            ToolCatalog.getName, ["identifier": "c-1", "max_characters": 100, "character_offset": 100], store: Self.store())
        #expect(second.text.contains("Characters 101–200 of"))
    }

    @Test("My Card is read like any contact, and its absence is said before an empty answer")
    func meContact() async {
        let present = await call(
            ToolCatalog.getMeName, store: FakeContactStore(contacts: [Fixtures.contact("me", given: "Ada")]))
        #expect(!present.isError, "\(present.text)")
        #expect(present.json["identifier"] as? String == "me")
        #expect(present.json["givenName"] as? String == "Ada")
        let absent = await call(ToolCatalog.getMeName, store: FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")]))
        #expect(!absent.isError)
        #expect(absent.notices.contains("No contact is set as My Card"))
        #expect(absent.json["contact"] is NSNull)
    }

    @Test("Every property of a contact can be written and read back, the last name, previous family name and phonetic names included")
    func everyProperty() async {
        let store = FakeContactStore()
        let properties = [
            "namePrefix", "givenName", "middleName", "familyName", "previousFamilyName", "nameSuffix", "nickname",
            "organizationName", "departmentName", "jobTitle", "phoneticGivenName", "phoneticMiddleName", "phoneticFamilyName",
            "phoneticOrganizationName",
        ]
        var arguments: [String: Value] = [:]
        for property in properties { arguments[property] = .string("Invented \(property)") }
        let created = await call(ToolCatalog.createName, arguments, store: store)
        #expect(!created.isError, "\(created.text)")
        for property in properties {
            #expect(created.json[property] as? String == "Invented \(property)", "\(property)")
        }
        var changed: [String: Value] = ["identifier": "created-1"]
        for property in properties { changed[property] = .string("Changed \(property)") }
        let updated = await call(ToolCatalog.updateName, changed, store: store)
        for property in properties {
            #expect(updated.json[property] as? String == "Changed \(property)", "\(property)")
        }
    }

    @Test("Create needs a property, saves and answers with the stored contact")
    func create() async {
        let store = Self.store()
        let none = await call(ToolCatalog.createName, [:], store: store)
        #expect(none.isError)
        let result = await call(
            ToolCatalog.createName,
            [
                "givenName": "Dora", "birthday": ["month": 2, "day": 29],
                "postalAddresses": [["label": "_$!<Home>!$_", "value": ["street": "1 Example Street", "isoCountryCode": "GB"]]],
            ], store: store)
        #expect(!result.isError, "\(result.text)")
        #expect(result.json["givenName"] as? String == "Dora")
        #expect(store.contacts.count == 4)
        #expect(store.contacts.last?.postalAddresses.first?.value.isoCountryCode == "GB")
    }

    @Test("A date that does not exist is refused before the store is reached")
    func impossibleDate() async {
        let store = Self.store()
        let result = await call(ToolCatalog.createName, ["givenName": "X", "birthday": ["year": 2025, "month": 2, "day": 29]], store: store)
        #expect(result.isError)
        #expect(store.writes.isEmpty)
    }

    @Test("A non-Gregorian birthday needs a calendar Contacts takes, and a Gregorian one refuses a calendar")
    func calendars() async {
        let store = Self.store()
        let wrong = await call(
            ToolCatalog.updateName,
            ["identifier": "c-1", "nonGregorianBirthday": ["calendar": "gregorian", "year": 1, "month": 1, "day": 1]], store: store)
        #expect(wrong.isError)
        let hebrew = await call(
            ToolCatalog.updateName,
            ["identifier": "c-1", "birthday": ["calendar": "hebrew", "month": 1, "day": 1]], store: store)
        #expect(hebrew.isError)
        #expect(store.writes.isEmpty)
    }

    @Test("Update reports what it changed; an empty object removes a birthday")
    func update() async {
        let store = Self.store()
        let result = await call(ToolCatalog.updateName, ["identifier": "c-1", "givenName": "Adela", "birthday": [:]], store: store)
        #expect(!result.isError, "\(result.text)")
        #expect(result.notices.contains("Changed birthday, givenName of the contact 'Adela Fictitious' (identifier c-1)."))
        #expect(result.objects == [TouchedObject(name: "Adela Fictitious", identifier: "c-1")])
        #expect(store.contacts[0].givenName == "Adela")
        let nothing = await call(ToolCatalog.updateName, ["identifier": "c-1"], store: store)
        #expect(nothing.isError)
    }

    @Test("A list or an image replaces what is there, so it needs confirm=true and the contact's present name, and a name that differs changes nothing")
    func replacementNeedsName() async {
        let store = Self.store()
        let list: Value = [["value": "+1 555 0199"]]
        for extra: [String: Value] in [[:], ["expected_name": "Ada Fictitious"], ["confirm": true]] {
            var arguments: [String: Value] = ["identifier": "c-1", "phoneNumbers": list]
            arguments.merge(extra) { _, new in new }
            let refused = await call(ToolCatalog.updateName, arguments, store: store)
            #expect(refused.isError, "\(extra)")
            #expect(refused.text.contains("Setting phoneNumbers replaces") && refused.text.contains("expected_name and confirm=true"))
        }
        let image = await call(ToolCatalog.updateName, ["identifier": "c-1", "imagePath": "/Users/user/Work/x.png"], store: store)
        #expect(image.isError && image.text.contains("Setting imagePath replaces"))
        let wrong = await call(
            ToolCatalog.updateName,
            ["identifier": "c-1", "phoneNumbers": list, "expected_name": "Boris Fictitious", "confirm": true], store: store)
        #expect(wrong.isError && wrong.failure == "ToolError.nameMismatch")
        #expect(store.writes.isEmpty)
        let ordinary = await call(ToolCatalog.updateName, ["identifier": "c-1", "jobTitle": "Director"], store: store)
        #expect(!ordinary.isError, "\(ordinary.text)")
        let done = await call(
            ToolCatalog.updateName,
            ["identifier": "c-1", "phoneNumbers": [["identifier": "phone-c-1", "value": "+1 555 0199"]], "expected_name": "ada fictitious", "confirm": true],
            store: store)
        #expect(!done.isError, "\(done.text)")
        #expect(store.contacts[0].phoneNumbers.map(\.value) == ["+1 555 0199"])
    }

    @Test("Delete is refused without confirm or without the present name, and returns the record with them")
    func delete() async {
        let store = Self.store()
        let unconfirmed = await call(
            ToolCatalog.deleteName, ["identifier": "c-1", "expected_name": "Ada Fictitious"], store: store)
        #expect(unconfirmed.isError)
        #expect(unconfirmed.text.contains("confirm=true"))
        let unnamed = await call(ToolCatalog.deleteName, ["identifier": "c-1", "confirm": true], store: store)
        #expect(unnamed.isError)
        #expect(unnamed.text.contains("expected_name"))
        #expect(store.contacts.count == 3)
        let done = await call(
            ToolCatalog.deleteName, ["identifier": "c-1", "expected_name": " ada FICTITIOUS ", "confirm": true], store: store)
        #expect(!done.isError)
        #expect((done.json["removed"] as? [String: Any])?["identifier"] as? String == "c-1")
        #expect((done.json["removed"] as? [String: Any])?["displayName"] as? String == "Ada Fictitious")
        #expect(done.objects == [TouchedObject(name: "Ada Fictitious", identifier: "c-1")])
        #expect(store.contacts.count == 2)
    }

    @Test("A name that differs refuses the deletion of a contact, a group and a subgroup and changes nothing")
    func nameMismatch() async {
        let store = Self.store()
        let contact = await call(
            ToolCatalog.deleteName, ["identifier": "c-1", "expected_name": "Boris Fictitious", "confirm": true], store: store)
        #expect(contact.isError)
        #expect(contact.text.contains("'Ada Fictitious'") && contact.text.contains("'Boris Fictitious'"))
        #expect(contact.failure == "ToolError.nameMismatch")
        #expect(contact.objects == [TouchedObject(name: "Ada Fictitious", identifier: "c-1")])
        let group = await call(
            ToolCatalog.deleteGroupName, ["identifier": "group-a", "expected_name": "Friends", "confirm": true], store: store)
        #expect(group.isError)
        #expect(group.text.contains("'Family'") && group.text.contains("'Friends'"))
        store.nesting["group-a"] = ["group-b"]
        let subgroup = await call(
            ToolCatalog.removeSubgroupName,
            ["subgroupIdentifier": "group-b", "groupIdentifier": "group-a", "expected_name": "Friends"], store: store)
        #expect(subgroup.isError)
        #expect(store.contacts.count == 3 && store.groupRecords.count == 2)
        #expect(store.nesting["group-a"] == ["group-b"])
        store.contacts = [Fixtures.contact("c-long", given: String(repeating: "A", count: 200))]
        let long = await call(
            ToolCatalog.deleteName, ["identifier": "c-long", "expected_name": "Short", "confirm": true], store: store)
        #expect(long.text.contains("the name is cut here at 80 characters"))
        #expect(store.writes.isEmpty)
    }

    @Test("Groups are created, renamed and deleted by identifier; deleting needs confirm")
    func groupLifecycle() async {
        let store = Self.store()
        let created = await call(ToolCatalog.createGroupName, ["name": "Invented"], store: store)
        let identifier = (created.json["group"] as? [String: Any])?["identifier"] as? String
        #expect(identifier != nil)
        let mismatched = await call(
            ToolCatalog.renameGroupName, ["identifier": .string(identifier ?? ""), "expected_name": "Other", "name": "Renamed"], store: store)
        #expect(mismatched.isError && mismatched.text.contains("'Invented'"))
        #expect(store.groupRecords.contains { $0.name == "Invented" })
        let renamed = await call(
            ToolCatalog.renameGroupName, ["identifier": .string(identifier ?? ""), "expected_name": "invented", "name": "Renamed"], store: store)
        #expect((renamed.json["group"] as? [String: Any])?["name"] as? String == "Renamed")
        let refused = await call(
            ToolCatalog.deleteGroupName, ["identifier": .string(identifier ?? ""), "expected_name": "Renamed"], store: store)
        #expect(refused.isError)
        let deleted = await call(
            ToolCatalog.deleteGroupName,
            ["identifier": .string(identifier ?? ""), "expected_name": "renamed", "confirm": true], store: store)
        #expect(!deleted.isError, "\(deleted.text)")
        #expect(deleted.objects.map(\.name) == ["Renamed"])
        #expect(store.contacts.count == 3)
    }

    @Test("Subgroups nest and unnest, and a group cannot be its own subgroup")
    func subgroups() async {
        let store = Self.store()
        let added = await call(
            ToolCatalog.addSubgroupName, ["subgroupIdentifier": "group-b", "groupIdentifier": "group-a"], store: store)
        #expect(!added.isError)
        let listed = await call(ToolCatalog.listGroupsName, ["parentGroupIdentifier": "group-a"], store: store)
        #expect((listed.json["groups"] as? [[String: Any]])?.count == 1)
        let own = await call(
            ToolCatalog.addSubgroupName, ["subgroupIdentifier": "group-a", "groupIdentifier": "group-a"], store: store)
        #expect(own.isError)
        let removed = await call(
            ToolCatalog.removeSubgroupName,
            ["subgroupIdentifier": "group-b", "groupIdentifier": "group-a", "expected_name": "Family"], store: store)
        #expect(!removed.isError, "\(removed.text)")
        #expect(store.nesting["group-a"]?.isEmpty == true)
    }

    @Test("Containers list with the default one marked, and take one filter")
    func containers() async {
        let result = await call(ToolCatalog.listContainersName, store: Self.store())
        let rows = result.json["containers"] as? [[String: Any]]
        #expect(rows?.first?["isDefault"] as? Bool == true)
        let both = await call(ToolCatalog.listContainersName, ["identifiers": ["a"], "groupIdentifier": "b"], store: Self.store())
        #expect(both.isError)
    }

    @Test("The vCard of contacts comes back as text, and an import adds what it parses")
    func vCard() async {
        let store = Self.store()
        let exported = await call(ToolCatalog.exportVCardName, ["identifiers": ["c-1", "c-2"]], store: store)
        #expect(exported.text.contains("FN:Ada Fictitious"))
        #expect(exported.notices.contains("Ada Fictitious (c-1)") && exported.notices.contains("Boris Fictitious (c-2)"))
        #expect(exported.objects.map(\.name) == ["Ada Fictitious", "Boris Fictitious"])
        let none = await call(ToolCatalog.exportVCardName, ["identifiers": []], store: store)
        #expect(none.isError)
        let imported = await call(ToolCatalog.importVCardName, ["vCard": "BEGIN:VCARD\nVERSION:3.0\nFN:Invented Person\nEND:VCARD"], store: store)
        #expect(!imported.isError, "\(imported.text)")
        #expect(store.contacts.count == 4)
    }

    @Test("The image comes back as a JPEG block, or a sentence when there is none")
    func image() async {
        let store = Self.store()
        let none = await call(ToolCatalog.getImageName, ["identifier": "c-1"], store: store)
        #expect(none.text.contains("has no imageData"))
        #expect(none.text.contains("Ada Fictitious"))
        #expect(none.objects == [TouchedObject(name: "Ada Fictitious", identifier: "c-1")])
        let corrupt = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        corrupt.images["c-1"] = Data("not an image".utf8)
        let failed = await call(ToolCatalog.getImageName, ["identifier": "c-1"], store: corrupt)
        #expect(failed.isError)
    }

    @Test("The change history pages and carries the token")
    func history() async {
        let store = Self.store()
        store.events = (0..<5).map { index in
            var event = ChangeEvent(type: "deleteContact")
            event.contactIdentifier = "gone-\(index)"
            return event
        }
        let first = await call(ToolCatalog.changeHistoryName, ["limit": 2], store: store)
        #expect(first.notices.contains("Showing 1–2 events; more exist. Pass offset=2 for the next page."))
        #expect(first.json["currentHistoryToken"] as? String == Data("token-1".utf8).base64EncodedString())
        let last = await call(ToolCatalog.changeHistoryName, ["limit": 2, "offset": 4], store: store)
        #expect((last.json["events"] as? [[String: Any]])?.count == 1)
        let bad = await call(ToolCatalog.changeHistoryName, ["startingToken": "***"], store: store)
        #expect(bad.isError)
    }

    @Test("Status reports both permissions without reading a contact")
    func status() async {
        let result = await call(ToolCatalog.statusName)
        #expect(result.json["authorizationStatus"] as? String == "authorized")
        #expect(result.json["contactsAppAutomation"] as? String == "PERMITTED")
        #expect(result.json["contactsApp"] as? String == "running")
        #expect((result.json["folders"] as? String)?.contains("No folder is chosen yet") == true)
        #expect((result.json["folders"] as? String)?.contains("contacts_choose_folder") == true)
        #expect(result.objects.isEmpty)
        #expect(result.json["sortOrder"] as? String == "givenName")
    }

    @Test("A call that outlasts its limit is abandoned with an error that says a write may have happened")
    func timeout() async {
        let gate = Gate()
        let tools = ContactTools(
            store: HeldStore(gate: gate), person: FakePersonStore(), timeout: .milliseconds(50))
        let result = await tools.handle(.init(name: ToolCatalog.createName, arguments: ["givenName": "X"]))
        #expect(result.isError)
        #expect(result.text.contains("may still have been made"))
        gate.release()
    }

    @Test("Every row and record names the contact beside its identifier, and the log objects are the names")
    func names() async {
        let store = Self.store()
        let found = await call(ToolCatalog.searchName, ["name": "ada"], store: store)
        let row = (found.json["contacts"] as? [[String: Any]])?.first
        #expect(row?["displayName"] as? String == "Ada Fictitious")
        #expect(found.objects == [TouchedObject(name: "Ada Fictitious", identifier: "c-1")])
        let organisation = ContactRecord(identifier: "o-1")
        var named = organisation
        named.organizationName = "ACME Ltd"
        #expect(named.displayName == "ACME Ltd")
        #expect(ContactRecord(identifier: "o-2").displayName == ContactRecord.unnamed)
        let groups = await call(ToolCatalog.listGroupsName, store: store)
        #expect(groups.objects.map(\.name) == ["Family", "Family"])
        #expect(groups.objects.map(\.identifier) == ["group-a", "group-b"])
    }

    @Test("The image path is refused outside the chosen folders before the store is reached")
    func imagePathScope() async {
        let store = Self.store()
        let tools = ContactTools(store: store, person: FakePersonStore())
        let result = await tools.handle(.init(name: ToolCatalog.createName, arguments: ["givenName": "X", "imagePath": "/etc/hosts"]))
        #expect(result.isError)
        #expect(result.text.contains("contacts_choose_folder"))
        #expect(store.writes.isEmpty)
        #expect(result.failure == "ToolError.folderRefused")
    }
}

private struct HeldStore: ContactStore {
    let gate: Gate
    func authorization() -> ContactsAuthorization { .authorized }
    func requestAccess() async throws -> ContactsAuthorization { .authorized }
    func defaults() -> ContactsDefaults { ContactsDefaults(sortOrder: "givenName", countryCode: "us") }
    func currentHistoryToken() -> Data? { nil }
    func defaultContainerIdentifier() -> String? { nil }
    func containers(_ filter: ContainerFilter) throws -> [ContainerRecord] { [] }
    func groups(_ filter: GroupFilter) throws -> [GroupRecord] { [] }
    func contacts(_ filter: ContactFilter, unifyResults: Bool, sortOrder: ContactSortOrder) throws -> [ContactRecord] { [] }
    func contact(identifier: String, unified: Bool) throws -> ContactRecord { throw ToolError.contactNotFound(identifier) }
    func meContact() throws -> ContactRecord? { nil }
    func image(identifier: String, thumbnail: Bool) throws -> Data? { nil }
    func vCard(identifiers: [String]) throws -> String { "" }
    func importVCard(_ text: String, containerIdentifier: String?, transactionAuthor: String?) throws -> VCardImport { VCardImport(contacts: []) }
    func changeHistory(_ request: ChangeHistoryRequest, upTo count: Int) throws -> ChangeHistory {
        ChangeHistory(events: [], moreExist: false, currentHistoryToken: nil)
    }
    func createContact(_ edit: ContactEdit, containerIdentifier: String?, transactionAuthor: String?) throws -> ContactRecord {
        gate.hold()
        return ContactRecord(identifier: "x")
    }
    func updateContact(identifier: String, _ edit: ContactEdit, transactionAuthor: String?) throws -> ContactRecord { ContactRecord(identifier: "x") }
    func deleteContact(identifier: String, transactionAuthor: String?) throws -> ContactRecord { ContactRecord(identifier: "x") }
    func createGroup(name: String, containerIdentifier: String?, transactionAuthor: String?) throws -> GroupRecord { GroupRecord(identifier: "g", name: name) }
    func updateGroup(identifier: String, name: String, transactionAuthor: String?) throws -> GroupRecord { GroupRecord(identifier: "g", name: name) }
    func deleteGroup(identifier: String, transactionAuthor: String?) throws -> GroupRecord { GroupRecord(identifier: "g", name: "") }
    func addMember(contactIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {}
    func addSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {}
    func removeSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {}
}
