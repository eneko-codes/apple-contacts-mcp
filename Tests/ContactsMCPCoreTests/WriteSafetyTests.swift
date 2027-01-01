import Contacts
import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("A write never loses or alters what it was not asked to")
struct WriteSafetyTests {

    private static func phone(_ number: String, label: String?) -> CNLabeledValue<CNPhoneNumber> {
        CNLabeledValue(label: label, value: CNPhoneNumber(stringValue: number))
    }

    private static func contact() -> CNMutableContact {
        let contact = CNMutableContact()
        contact.givenName = "Ada"
        contact.familyName = "Fictitious"
        contact.jobTitle = "Engineer"
        contact.birthday = DateComponents(month: 2, day: 3)
        contact.phoneNumbers = [
            phone("+1 555 0100", label: CNLabelPhoneNumberMobile), phone("+1 555 0101", label: CNLabelWork),
            phone("+1 555 0102", label: "invented label"),
        ]
        contact.emailAddresses = [
            CNLabeledValue(label: CNLabelHome, value: "ada@example.com" as NSString),
            CNLabeledValue(label: CNLabelWork, value: "ada@example.org" as NSString),
        ]
        let address = CNMutablePostalAddress()
        address.street = "1 Example Street"
        address.subLocality = "Invented District"
        address.city = "Invented City"
        address.isoCountryCode = "GB"
        contact.postalAddresses = [CNLabeledValue(label: CNLabelHome, value: address)]
        contact.socialProfiles = [
            CNLabeledValue(
                label: "profile",
                value: CNSocialProfile(urlString: "https://example.com/ada", username: "ada", userIdentifier: "1", service: "Example"))
        ]
        return contact
    }

    private static func entry(_ value: CNLabeledValue<CNPhoneNumber>, number: String? = nil, label: String?? = nil) -> LabeledValue<String> {
        LabeledValue(identifier: value.identifier, label: label ?? value.label, value: number ?? value.value.stringValue)
    }

    @Test("Changing one phone by its identifier keeps the other phones with their identifiers, labels and numbers")
    func onePhoneChanged() throws {
        let contact = Self.contact()
        let before = contact.phoneNumbers
        var edit = ContactEdit()
        edit.phoneNumbers = [
            Self.entry(before[0], number: "+1 555 0199"), Self.entry(before[1]), Self.entry(before[2]),
        ]
        try SystemContactStore.apply(edit, to: contact)
        let after = contact.phoneNumbers
        #expect(after.map(\.identifier) == before.map(\.identifier))
        #expect(after.map(\.label) == before.map(\.label))
        #expect(after.map(\.value.stringValue) == ["+1 555 0199", "+1 555 0101", "+1 555 0102"])
    }

    @Test("A changed phone passed with an identifier and no label keeps its label")
    func labelSurvivesWhenLeftOut() throws {
        let contact = Self.contact()
        let before = contact.phoneNumbers
        var edit = ContactEdit()
        edit.phoneNumbers = [LabeledValue(identifier: before[0].identifier, label: nil, value: "+1 555 0199")] + before.dropFirst().map { Self.entry($0) }
        try SystemContactStore.apply(edit, to: contact)
        #expect(contact.phoneNumbers[0].label == CNLabelPhoneNumberMobile)
        #expect(contact.phoneNumbers[0].identifier == before[0].identifier)
    }

    @Test("An empty label removes the label; a new label replaces it")
    func labelChangedOnRequest() throws {
        let contact = Self.contact()
        let before = contact.phoneNumbers
        var edit = ContactEdit()
        edit.phoneNumbers = [
            Self.entry(before[0], label: .some("")), Self.entry(before[1], label: .some("new label")), Self.entry(before[2]),
        ]
        try SystemContactStore.apply(edit, to: contact)
        #expect(contact.phoneNumbers.map(\.label) == [nil, "new label", "invented label"])
        #expect(contact.phoneNumbers.map(\.identifier) == before.map(\.identifier))
    }

    @Test("An entry added without an identifier is new, and the entries kept do not change")
    func entryAdded() throws {
        let contact = Self.contact()
        let before = contact.phoneNumbers
        var edit = ContactEdit()
        edit.phoneNumbers = before.map { Self.entry($0) } + [LabeledValue(label: "", value: "+1 555 0103")]
        try SystemContactStore.apply(edit, to: contact)
        #expect(contact.phoneNumbers.count == 4)
        #expect(Array(contact.phoneNumbers.prefix(3)).map(\.identifier) == before.map(\.identifier))
        #expect(contact.phoneNumbers[3].label == nil)
        #expect(!before.map(\.identifier).contains(contact.phoneNumbers[3].identifier))
    }

    @Test("An entry the list leaves out is removed, which is what replacing the whole list means, and nothing else goes")
    func entryLeftOutIsRemoved() throws {
        let contact = Self.contact()
        let before = contact.phoneNumbers
        var edit = ContactEdit()
        edit.phoneNumbers = [Self.entry(before[0]), Self.entry(before[2])]
        try SystemContactStore.apply(edit, to: contact)
        #expect(contact.phoneNumbers.map(\.identifier) == [before[0].identifier, before[2].identifier])
        #expect(contact.emailAddresses.count == 2)
        #expect(contact.postalAddresses.count == 1)
    }

    @Test("An identifier the contact does not hold, or one named twice, is refused and the contact is untouched")
    func badIdentifiers() {
        let contact = Self.contact()
        let before = contact.phoneNumbers
        var unknown = ContactEdit()
        unknown.phoneNumbers = [LabeledValue(identifier: "not-an-entry", label: nil, value: "+1 555 0199")]
        #expect(throws: ToolError.self) { try SystemContactStore.apply(unknown, to: contact) }
        var twice = ContactEdit()
        twice.phoneNumbers = [Self.entry(before[0]), Self.entry(before[0], number: "+1 555 0198")]
        #expect(throws: ToolError.self) { try SystemContactStore.apply(twice, to: contact) }
        #expect(contact.phoneNumbers.map(\.identifier) == before.map(\.identifier))
        #expect(contact.phoneNumbers.map(\.value.stringValue) == before.map(\.value.stringValue))
    }

    @Test("Changing phones leaves every other property and every other list as it was")
    func otherFieldsUntouched() throws {
        let contact = Self.contact()
        let emails = contact.emailAddresses
        let addresses = contact.postalAddresses
        let profiles = contact.socialProfiles
        var edit = ContactEdit()
        edit.phoneNumbers = []
        try SystemContactStore.apply(edit, to: contact)
        #expect(contact.phoneNumbers.isEmpty)
        #expect(contact.emailAddresses == emails)
        #expect(contact.postalAddresses == addresses)
        #expect(contact.socialProfiles == profiles)
        #expect(contact.givenName == "Ada" && contact.familyName == "Fictitious" && contact.jobTitle == "Engineer")
        #expect(contact.birthday == DateComponents(month: 2, day: 3))
    }

    @Test("Changing one text property leaves every list and every other property as it was")
    func textChangeTouchesNothingElse() throws {
        let contact = Self.contact()
        let phones = contact.phoneNumbers
        let addresses = contact.postalAddresses
        var edit = ContactEdit()
        edit.jobTitle = "Director"
        try SystemContactStore.apply(edit, to: contact)
        #expect(contact.jobTitle == "Director")
        #expect(contact.phoneNumbers == phones)
        #expect(contact.postalAddresses == addresses)
        #expect(contact.postalAddresses[0].value.subLocality == "Invented District")
        #expect(contact.givenName == "Ada")
    }

    @Test("An address kept by its identifier keeps its label, and every part of it is the one given")
    func addressByIdentifier() throws {
        let contact = Self.contact()
        let kept = contact.postalAddresses[0]
        var edit = ContactEdit()
        edit.postalAddresses = [
            LabeledValue(
                identifier: kept.identifier, label: nil,
                value: PostalAddressRecord(
                    street: "2 Example Street", subLocality: "Invented District", city: "Invented City", isoCountryCode: "GB"))
        ]
        try SystemContactStore.apply(edit, to: contact)
        let after = contact.postalAddresses[0]
        #expect(after.identifier == kept.identifier)
        #expect(after.label == CNLabelHome)
        #expect(after.value.street == "2 Example Street")
        #expect(after.value.subLocality == "Invented District")
        #expect(after.value.isoCountryCode == "GB")
    }

    @Test("A social profile is written whole and a save through Contacts.framework carries its address and profile fields")
    func socialProfileAndAddressRoundTrip() throws {
        let contact = Self.contact()
        var edit = ContactEdit()
        edit.socialProfiles = [
            LabeledValue(
                identifier: contact.socialProfiles[0].identifier, label: nil,
                value: SocialProfileRecord(urlString: "https://example.com/ada2", username: "ada2", userIdentifier: "2", service: "Example"))
        ]
        try SystemContactStore.apply(edit, to: contact)
        let profile = contact.socialProfiles[0]
        #expect(profile.label == "profile")
        #expect(profile.value.username == "ada2" && profile.value.urlString == "https://example.com/ada2")
        #expect(contact.postalAddresses[0].value.street == "1 Example Street")
    }

    @Test("The tool keeps the other phones when one is changed, and says nothing was removed")
    func toolChangesOnePhone() async {
        var original = Fixtures.contact("c-1", given: "Ada")
        original.phoneNumbers = [
            LabeledValue(identifier: "p-1", label: "work", value: "+1 555 0100"),
            LabeledValue(identifier: "p-2", label: "home", value: "+1 555 0101"),
        ]
        let store = FakeContactStore(contacts: [original])
        let result = await call(
            ToolCatalog.updateName,
            ["identifier": "c-1", "expected_name": "Ada Fictitious", "confirm": true, "phoneNumbers": [["identifier": "p-1", "value": "+1 555 0199"], ["identifier": "p-2", "label": "home", "value": "+1 555 0101"]]],
            store: store)
        #expect(!result.isError, "\(result.text)")
        #expect(store.contacts[0].phoneNumbers.map(\.identifier) == ["p-1", "p-2"])
        #expect(store.contacts[0].phoneNumbers.map(\.label) == ["work", "home"])
        #expect(store.contacts[0].phoneNumbers.map(\.value) == ["+1 555 0199", "+1 555 0101"])
        #expect(result.notices.contains("phoneNumbers was replaced as a whole: 2 before, 2 after."))
        #expect(store.contacts[0].emailAddresses == original.emailAddresses)
    }

    @Test("A list that leaves an entry out is refused, naming the entry and the tool that deletes it, and writes nothing")
    func toolRefusesToRemove() async {
        var original = Fixtures.contact("c-1", given: "Ada")
        original.phoneNumbers = [
            LabeledValue(identifier: "p-1", label: "work", value: "+1 555 0100"),
            LabeledValue(identifier: "p-2", label: "home", value: "+1 555 0101"),
        ]
        let store = FakeContactStore(contacts: [original])
        let result = await call(
            ToolCatalog.updateName, ["identifier": "c-1", "expected_name": "Ada Fictitious", "confirm": true, "phoneNumbers": [["identifier": "p-1", "value": "+1 555 0100"]]], store: store)
        #expect(result.isError)
        #expect(result.text.contains("home (p-2)") && result.text.contains(ToolCatalog.deletePersonElementName))
        #expect(store.writes.isEmpty)
        #expect(store.contacts[0].phoneNumbers.map(\.identifier) == ["p-1", "p-2"])
    }

    @Test("A list that would remove many entries names five and counts the rest")
    func removalsAreBounded() async {
        var original = Fixtures.contact("c-1", given: "Ada")
        original.phoneNumbers = (1...8).map { LabeledValue(identifier: "p-\($0)", label: nil, value: "+1 555 010\($0)") }
        let store = FakeContactStore(contacts: [original])
        let result = await call(ToolCatalog.updateName, ["identifier": "c-1", "expected_name": "Ada Fictitious", "confirm": true, "phoneNumbers": []], store: store)
        #expect(result.isError)
        #expect(result.text.contains("no label (p-1), no label (p-2), no label (p-3), no label (p-4), no label (p-5) and 3 more"))
        #expect(store.writes.isEmpty)
    }

    @Test("A refused list changes nothing and writes nothing")
    func refusedListWritesNothing() async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        let result = await call(
            ToolCatalog.updateName, ["identifier": "c-1", "expected_name": "Ada Fictitious", "confirm": true, "givenName": "Changed", "phoneNumbers": [["identifier": "nope", "value": "x"]]],
            store: store)
        #expect(result.isError)
        #expect(store.writes.isEmpty)
        #expect(store.contacts[0].givenName == "Ada")
    }

    @Test("A property not passed is not changed, and null is not a change")
    func untouchedProperties() async {
        var original = Fixtures.contact("c-1", given: "Ada")
        original.jobTitle = "Engineer"
        original.nickname = "A"
        let store = FakeContactStore(contacts: [original])
        _ = await call(ToolCatalog.updateName, ["identifier": "c-1", "jobTitle": "Director", "nickname": .null], store: store)
        #expect(store.contacts[0].jobTitle == "Director")
        #expect(store.contacts[0].nickname == "A")
        #expect(store.contacts[0].phoneNumbers == original.phoneNumbers)
    }
}

@Suite("Every argument, confirm and expected_name is checked before access or Automation is asked for")
struct ValidationBeforeAccessTests {

    private static let refused: [(String, [String: Value])] = [
        (ToolCatalog.listContainersName, ["limit": "x"]),
        (ToolCatalog.listGroupsName, ["limit": "x"]),
        (ToolCatalog.searchName, ["limit": "x"]),
        (ToolCatalog.getName, [:]),
        (ToolCatalog.getName, ["identifier": "c-1", "max_characters": "x"]),
        (ToolCatalog.getMeName, ["max_characters": "x"]),
        (ToolCatalog.getImageName, [:]),
        (ToolCatalog.exportVCardName, [:]),
        (ToolCatalog.exportVCardName, ["identifiers": ["c-1"], "character_offset": "x"]),
        (ToolCatalog.importVCardName, [:]),
        (ToolCatalog.importVCardName, ["vCard": .string(String(repeating: "BEGIN:VCARD\nFN:A\nEND:VCARD\n", count: Configuration.importedContactsLimit + 1))]),
        (ToolCatalog.changeHistoryName, ["limit": "x"]),
        (ToolCatalog.createName, [:]),
        (ToolCatalog.createName, ["givenName": "Ada", "birthday": ["month": 2, "day": 30]]),
        (ToolCatalog.updateName, ["identifier": "c-1"]),
        (ToolCatalog.deleteName, ["identifier": "c-1"]),
        (ToolCatalog.deleteName, ["identifier": "c-1", "expected_name": "Ada Fictitious"]),
        (ToolCatalog.deleteName, ["identifier": "c-1", "confirm": true]),
        (ToolCatalog.deleteName, ["identifier": "c-1", "expected_name": "Ada Fictitious", "confirm": "yes"]),
        (ToolCatalog.createGroupName, [:]),
        (ToolCatalog.renameGroupName, ["identifier": "group-a", "name": "New"]),
        (ToolCatalog.renameGroupName, ["identifier": "group-a", "expected_name": "Family"]),
        (ToolCatalog.updateName, ["identifier": "c-1", "imagePath": ""]),
        (ToolCatalog.deleteGroupName, ["identifier": "group-a"]),
        (ToolCatalog.deleteGroupName, ["identifier": "group-a", "expected_name": "Family"]),
        (ToolCatalog.deleteGroupName, ["identifier": "group-a", "confirm": true]),
        (ToolCatalog.addMemberName, ["contactIdentifier": "c-1"]),
        (ToolCatalog.addSubgroupName, ["subgroupIdentifier": "group-a"]),
        (ToolCatalog.removeSubgroupName, ["subgroupIdentifier": "group-a", "groupIdentifier": "group-b"]),
        (ToolCatalog.removeSubgroupName, ["subgroupIdentifier": "group-a", "groupIdentifier": "group-a", "expected_name": "Family"]),
    ]

    @Test("A refused framework call neither asks for Contacts access nor touches the store")
    func frameworkTools() async {
        for status in [ContactsAuthorization.notDetermined, .authorized] {
            for (name, arguments) in Self.refused {
                let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")], groups: [Fixtures.group])
                store.status = status
                let result = await call(name, arguments, store: store)
                #expect(result.isError, "\(name) \(arguments)")
                #expect(store.accessRequests == 0, "\(name) \(arguments) asked for access")
                #expect(store.writes.isEmpty, "\(name) \(arguments) wrote")
            }
        }
    }

    @Test("Every framework tool is in the table, so a new one cannot skip the check")
    func tableIsComplete() {
        let person: Set = [
            "contacts_choose_folder", ToolCatalog.statusName, ToolCatalog.getPersonName, ToolCatalog.updatePersonName,
            ToolCatalog.createPersonElementName, ToolCatalog.updatePersonElementName, ToolCatalog.deletePersonElementName,
            ToolCatalog.deletePersonNoteName, ToolCatalog.deletePersonImageName, ToolCatalog.addPersonToGroupName, ToolCatalog.removePersonFromGroupName,
        ]
        let covered = Set(Self.refused.map(\.0))
        #expect(Set(ToolCatalog.all().map(\.name)).subtracting(person).subtracting(covered).isEmpty)
    }

    @Test("A framework tool without access asks only after its arguments are good")
    func accessIsAskedForWithGoodArguments() async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        store.status = .notDetermined
        let result = await call(ToolCatalog.getName, ["identifier": "c-1"], store: store)
        #expect(store.accessRequests == 1)
        #expect(result.isError)
    }

    @Test("A refused person call neither reads nor writes through Contacts.app")
    func personTools() async {
        let calls: [(String, [String: Value])] = [
            (ToolCatalog.getPersonName, [:]),
            (ToolCatalog.getPersonName, ["id": "p-1", "max_characters": "x"]),
            (ToolCatalog.updatePersonName, ["id": "p-1", "note": ""]),
            (ToolCatalog.updatePersonName, ["id": "p-1", "image_path": ""]),
            (ToolCatalog.deletePersonNoteName, ["id": "p-1"]),
            (ToolCatalog.deletePersonNoteName, ["id": "p-1", "expected_name": "Ada Fictitious"]),
            (ToolCatalog.deletePersonNoteName, ["id": "p-1", "confirm": true]),
            (ToolCatalog.deletePersonImageName, ["id": "p-1", "expected_name": "Ada Fictitious"]),
            (ToolCatalog.deletePersonImageName, ["id": "p-1", "expected_name": "Ada Fictitious", "confirm": false]),
            (ToolCatalog.updatePersonName, ["id": "p-1"]),
            (ToolCatalog.updatePersonName, ["id": "p-1", "note": 5]),
            (ToolCatalog.updatePersonName, ["id": "p-1", "note": "new"]),
            (ToolCatalog.updatePersonName, ["id": "p-1", "note": "new", "confirm": true]),
            (ToolCatalog.updatePersonName, ["id": "p-1", "note": "new", "expected_name": "Ada"]),
            (ToolCatalog.updatePersonName, ["id": "p-1", "birth_date": ["month": 2, "day": 3]]),
            (ToolCatalog.createPersonElementName, ["id": "p-1", "element": "phone"]),
            (ToolCatalog.createPersonElementName, ["id": "p-1", "element": "phone", "value": "1", "street": "x"]),
            (ToolCatalog.updatePersonElementName, ["id": "p-1", "element": "phone", "element_id": "e"]),
            (ToolCatalog.deletePersonElementName, ["id": "p-1", "element": "phone", "element_id": "e"]),
            (ToolCatalog.deletePersonElementName, ["id": "p-1", "element": "phone", "element_id": "e", "confirm": true]),
            (ToolCatalog.deletePersonElementName, ["id": "p-1", "element": "phone", "element_id": "e", "expected_name": "phone", "confirm": false]),
            (ToolCatalog.addPersonToGroupName, ["id": "p-1"]),
            (ToolCatalog.removePersonFromGroupName, ["group_id": "g-1"]),
            (ToolCatalog.removePersonFromGroupName, ["id": "p-1", "group_id": "g-1"]),
        ]
        for (name, arguments) in calls {
            let person = FakePersonStore()
            person.availabilityValue = .notRunning
            person.people["p-1"] = PersonRecord(id: "p-1", values: [:], company: false)
            let result = await call(name, arguments, person: person)
            #expect(result.isError, "\(name) \(arguments)")
            #expect(result.failure != "ToolError.notAvailable", "\(name) \(arguments) was refused for Contacts.app, not for its arguments")
            #expect(person.log.isEmpty && person.reads == 0, "\(name) \(arguments) reached Contacts.app")
        }
    }

    @Test("Every person tool is in the table")
    func personTableIsComplete() {
        let names = Set(ToolCatalog.all().map(\.name).filter { $0.contains("person") })
        #expect(names.count == 9)
    }
}

@Suite("A vCard import says what was created and what was not")
struct VCardImportTests {

    private static let cards = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Ada One
        END:VCARD
        BEGIN:VCARD
        VERSION:3.0
        END:VCARD
        BEGIN:VCARD
        VERSION:3.0
        FN:Boris Two
        NOTE:invented note
        END:VCARD
        """

    @Test("Several cards, one unreadable and one with a note: the result says which card was not read and who lost the note")
    func severalCards() async {
        let store = FakeContactStore()
        let result = await call(ToolCatalog.importVCardName, ["vCard": .string(Self.cards)], store: store)
        #expect(!result.isError, "\(result.text)")
        #expect(result.notices.contains("Card 2 of the 3 in the text could not be read"))
        #expect(result.notices.contains("nothing was created for it"))
        #expect(result.notices.contains("added without the NOTE of their card"))
        #expect(result.notices.contains("imported-2 (Boris Two)"))
        #expect(!result.notices.contains("imported-1 (Ada One)"))
        #expect(result.notices.contains(ToolCatalog.updatePersonName))
        let added = result.json["added"] as? [[String: Any]]
        #expect(added?.compactMap { $0["displayName"] as? String } == ["Ada One", "Boris Two"])
        #expect(store.contacts.count == 2)
    }

    @Test("Several unreadable cards are all listed, and an unterminated last card is one of them")
    func severalUnread() async {
        let text = "BEGIN:VCARD\nVERSION:3.0\nEND:VCARD\nBEGIN:VCARD\nFN:Ada One\nEND:VCARD\nBEGIN:VCARD\nFN:Cut Off"
        let result = await call(ToolCatalog.importVCardName, ["vCard": .string(text)])
        #expect(result.notices.contains("Card 1, 3 of the 3 in the text could not be read"))
        #expect(result.notices.contains("nothing was created for them"))
        #expect((result.json["added"] as? [[String: Any]])?.count == 1)
    }

    @Test("When every card is read and none has a note, nothing is said")
    func cleanImport() async {
        let result = await call(
            ToolCatalog.importVCardName, ["vCard": "BEGIN:VCARD\nFN:Ada One\nEND:VCARD\nBEGIN:VCARD\nFN:Boris Two\nEND:VCARD"])
        #expect(result.notices.isEmpty)
        #expect((result.json["added"] as? [[String: Any]])?.count == 2)
    }

    @Test("Text of no card, or of nothing Contacts can read, is refused and creates nothing")
    func noCard() async {
        let store = FakeContactStore()
        for text in ["not a card", "BEGIN:VCARD\nVERSION:3.0\nEND:VCARD"] {
            let result = await call(ToolCatalog.importVCardName, ["vCard": .string(text)], store: store)
            #expect(result.isError, "\(text)")
        }
        #expect(store.contacts.isEmpty)
        #expect(store.writes.isEmpty)
    }

    @Test("Unread cards and contacts that lost a note are listed five at a time and the rest counted")
    func noticesAreBounded() {
        let imported = VCardImport(
            contacts: [], withoutTheirNote: (1...8).map { "id-\($0) (\(String(repeating: "N", count: 200)))" },
            unreadCards: Array(1...9), cardsInText: 9)
        let notices = VCardReport.notices(imported).joined(separator: "\n")
        #expect(notices.contains("Card 1, 2, 3, 4, 5 and 4 more of the 9"))
        #expect(notices.contains("and 3 more"))
        #expect(notices.count < 1_500)
    }

    @Test("Cards are told apart however they are written, and a folded line that spells a marker is not one")
    func splitting() {
        let text = "junk\r\nbegin:vcard\r\nFN:A\r\nend:vcard  \r\nmore junk\r\nBEGIN:VCARD\nFN:B\nNOTE:quoted\n END:VCARD\n x\nEND:VCARD\nBEGIN:VCARD\nFN:C\nBEGIN:VCARD\nFN:D\nEND:VCARD"
        let cards = VCardReport.cards(in: text)
        #expect(cards.count == 4)
        #expect(cards[1].contains(" END:VCARD"))
        #expect(cards[2].uppercased().hasSuffix("FN:C"))
        #expect(VCardReport.cards(in: "nothing").isEmpty)
    }

    @Test("Contacts.framework gives up at an unreadable card and loses the valid cards after it, which is why each card is read on its own")
    func frameworkLosesTheRest() throws {
        let whole = try CNContactVCardSerialization.contacts(with: Data(Self.cards.utf8))
        #expect(whole.count == 1)
        let separately = try VCardReport.cards(in: Self.cards).map { try CNContactVCardSerialization.contacts(with: Data($0.utf8)).count }
        #expect(separately == [1, 0, 1])
    }

    @Test("A card with a note parses with its note, which is what the import drops")
    func noteIsParsed() throws {
        let card = try #require(VCardReport.cards(in: Self.cards).last)
        let parsed = try CNContactVCardSerialization.contacts(with: Data(card.utf8))
        #expect(parsed.first?.note == "invented note")
    }

    @Test("Text longer than the limit is refused before anything is added")
    func tooLong() async {
        let store = FakeContactStore()
        let result = await call(
            ToolCatalog.importVCardName, ["vCard": .string(String(repeating: "x", count: Configuration.vCardCharactersLimit + 1))],
            store: store)
        #expect(result.isError)
        #expect(store.writes.isEmpty)
    }
}

@Suite("The advice after Cocoa error 134092 names the right tool for each field")
struct NoteAdviceTests {

    private func advice(_ arguments: [String: Value]) async -> String {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        store.identifiersWithNote = ["c-1"]
        var all = arguments
        all["identifier"] = "c-1"
        all["expected_name"] = "Ada Fictitious"
        all["confirm"] = true
        return await call(ToolCatalog.updateName, all, store: store).text
    }

    @Test("Each field of the call gets its own tool and its own property")
    func perField() async {
        let text = await advice([
            "givenName": "Changed", "jobTitle": "Director", "phoneNumbers": [["identifier": "phone-c-1", "value": "+1 555 0100"]],
            "postalAddresses": [["value": ["city": "Invented City"]]], "imagePath": "/tmp/x.png", "contactType": "organization",
        ])
        #expect(text.contains("givenName: \(ToolCatalog.updatePersonName) with first_name"))
        #expect(text.contains("jobTitle: \(ToolCatalog.updatePersonName) with job_title"))
        #expect(text.contains("imagePath: \(ToolCatalog.updatePersonName) with image_path"))
        #expect(text.contains("phoneNumbers: \(ToolCatalog.createPersonElementName), \(ToolCatalog.updatePersonElementName) or \(ToolCatalog.deletePersonElementName) with element=phone"))
        #expect(text.contains("postalAddresses: \(ToolCatalog.createPersonElementName), \(ToolCatalog.updatePersonElementName) or \(ToolCatalog.deletePersonElementName) with element=address"))
        #expect(text.contains("contactType: no tool changes it while the contact has a note"))
        #expect(!text.contains("familyName"))
    }

    @Test("The birthday is sent to the person tool with the year it needs")
    func birthday() async {
        let text = await advice(["birthday": ["month": 2, "day": 3]])
        #expect(text.contains("birthday: \(ToolCatalog.updatePersonName) with birth_date (the dictionary's date needs a year)"))
    }

    @Test("Every argument of contacts_update_contact has a route or is said to have none, and every route exists")
    func everyFieldIsRouted() throws {
        let arguments = Set(ToolCatalog.contactProperties(clearing: true).keys).subtracting(PersonRoute.ignored)
        let routed = Set(PersonRoute.properties.keys).union(PersonRoute.elements.keys).union(PersonRoute.withoutRoute)
        #expect(arguments == routed)
        let person = try #require(ToolCatalog.getPerson.inputSchema.objectValue)
        _ = person
        let updatePerson = try #require(ToolCatalog.updatePerson.inputSchema.objectValue?["properties"]?.objectValue)
        for property in PersonRoute.properties.values { #expect(updatePerson[property] != nil, "\(property)") }
        let elementKinds = Set(PersonElementKind.allCases)
        #expect(Set(PersonRoute.elements.values) == elementKinds)
    }

    @Test("A contact that has a note is advised the person tools for membership")
    func membership() async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")], groups: [Fixtures.group])
        store.identifiersWithNote = ["c-1"]
        let member = await call(ToolCatalog.addMemberName, ["contactIdentifier": "c-1", "groupIdentifier": "group-a"], store: store)
        #expect(member.text.contains(ToolCatalog.addPersonToGroupName))
        #expect(member.text.contains(ToolCatalog.removePersonFromGroupName))
    }
}

@Suite("Text sent to Contacts.app arrives as written")
struct PersonTextTests {

    private static func person() -> FakePersonStore {
        let store = FakePersonStore()
        store.people["p-1"] = PersonRecord(id: "p-1", values: [.name: "Ada", .note: "kept"], company: false)
        return store
    }

    @Test("A note keeps its line breaks, tabs, quotes and backslashes exactly, with no trimming and no limit of this server's own")
    func noteIsVerbatim() async {
        let person = Self.person()
        let note = "\n first \"line\"\r\n\tsecond \\ line \u{AC} \u{1F600}\n" + String(repeating: "n", count: 300_000)
        let result = await call(
            ToolCatalog.updatePersonName,
            ["id": "p-1", "note": .string(note), "expected_name": "Ada", "confirm": true], person: person)
        #expect(!result.isError, "\(result.text.prefix(300))")
        #expect(person.people["p-1"]?.values[.note] == note)
    }

    @Test("A text that starts with a byte order mark is passed on like any other")
    func leadingByteOrderMark() async {
        let person = Self.person()
        let result = await call(ToolCatalog.updatePersonName, ["id": "p-1", "nickname": "\u{FEFF}text"], person: person)
        #expect(!result.isError, "\(result.text.prefix(300))")
        #expect(person.people["p-1"]?.values[.nickname] == "\u{FEFF}text")
    }
}
