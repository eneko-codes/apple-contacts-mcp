import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("A change reaches the object it names and nothing else")
struct DefectTests {

    @Test("A membership change acts on the group it names by identifier, never on another group of the same name")
    func sameNameGroups() async {
        let store = FakeContactStore(
            contacts: [Fixtures.contact("c-1", given: "Ada")], groups: [Fixtures.group, Fixtures.sameNameGroup])
        #expect(Fixtures.group.name == Fixtures.sameNameGroup.name)

        let added = await call(
            ToolCatalog.addMemberName, ["contactIdentifier": "c-1", "groupIdentifier": "group-a"], store: store)
        #expect(!added.isError, "\(added.text)")
        #expect(store.membership["group-a"] == ["c-1"])
        #expect(store.membership["group-b"] == nil)
    }

    @Test("The same holds through Contacts.app: a person joins and leaves only the group whose id was given")
    func sameNameGroupsThroughContactsApp() async {
        let first = PersonGroup(id: "group-a:ABGroup", name: "Family")
        let second = PersonGroup(id: "group-b:ABGroup", name: "Family")
        let person = FakePersonStore()
        person.knownGroups = [first, second]
        person.people["p-1"] = PersonRecord(id: "p-1", values: [.name: "Ada Fictitious"], company: false)

        let added = await call(ToolCatalog.addPersonToGroupName, ["id": "p-1", "group_id": "group-a:ABGroup"], person: person)
        #expect(!added.isError, "\(added.text)")
        #expect(person.people["p-1"]?.groups == [first])

        person.people["p-1"]?.groups = [first, second]
        let removed = await call(
            ToolCatalog.removePersonFromGroupName,
            ["id": "p-1", "group_id": "group-a:ABGroup", "expected_name": "Ada Fictitious"], person: person)
        #expect(!removed.isError, "\(removed.text)")
        #expect(person.people["p-1"]?.groups == [second])
    }

    @Test("The membership tools take identifiers and no group name")
    func membershipTakesNoName() {
        let expected: [String: [String]] = [
            ToolCatalog.addMemberName: ["contactIdentifier", "groupIdentifier", "transactionAuthor"],
            ToolCatalog.addPersonToGroupName: ["group_id", "id"],
            ToolCatalog.removePersonFromGroupName: ["expected_name", "group_id", "id"],
        ]
        for (name, properties) in expected {
            let tool = ToolCatalog.all().first { $0.name == name }
            #expect(tool?.inputSchema.objectValue?["properties"]?.objectValue?.keys.sorted() == properties, "\(name)")
        }
    }

    @Test("An address part the dictionary lacks is refused by name, and nothing is written")
    func absentAddressParts() async {
        let person = FakePersonStore()
        person.people["p-1"] = PersonRecord(id: "p-1", values: [:], company: false)
        for part in ["subLocality", "subAdministrativeArea"] {
            var arguments: [String: Value] = ["id": "p-1", "element": "address", "city": "Invented City"]
            arguments[part] = "x"
            let make = await call(ToolCatalog.createPersonElementName, arguments, person: person)
            #expect(make.isError)
            #expect(make.text.contains("'\(part)'"))
            #expect(make.text.contains("no such part of an address"))
        }
        #expect(person.log.isEmpty)
    }

    @Test("When an existing address holds a part the dictionary cannot show, the result says so and that the call set none of them")
    func hiddenAddressParts() async {
        var contact = Fixtures.contact("c-1", given: "Ada")
        contact.postalAddresses = [
            LabeledValue(label: nil, value: PostalAddressRecord(street: "1 Example Street", subLocality: "Invented District", city: "Invented City"))
        ]
        let store = FakeContactStore(contacts: [contact])
        let person = FakePersonStore()
        person.people["c-1"] = PersonRecord(
            id: "c-1", values: [:], company: false,
            elements: [PersonElement(kind: .address, id: "a-1", fields: [.street: "1 Example Street", .city: "Invented City"])])
        let read = await call(ToolCatalog.getPersonName, ["id": "c-1"], store: store, person: person)
        #expect(read.notices.contains("holds a subLocality or subAdministrativeArea"))
        #expect(read.notices.contains("this call set none of them"))
        let changed = await call(
            ToolCatalog.updatePersonElementName, ["id": "c-1", "element": "address", "element_id": "a-1", "city": "Other City"],
            store: store, person: person)
        #expect(!changed.isError, "\(changed.text)")
        #expect(changed.notices.contains("this call set none of them"))
        #expect(person.people["c-1"]?.elements[0].fields[.street] == "1 Example Street")
        #expect(person.people["c-1"]?.elements[0].fields[.city] == "Other City")
    }

    @Test("A failed save of a contact with a note is an error naming the tools to use, and Contacts.app is not tried instead")
    func noSilentFallback() async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")], groups: [Fixtures.group])
        store.identifiersWithNote = ["c-1"]
        let person = FakePersonStore()
        person.people["c-1"] = PersonRecord(id: "c-1", values: [:], company: false)

        let update = await call(
            ToolCatalog.updateName, ["identifier": "c-1", "expected_name": "Ada Fictitious", "confirm": true, "postalAddresses": [["value": ["city": "Invented City"]]]],
            store: store, person: person)
        #expect(update.isError)
        for name in [ToolCatalog.updatePersonName, ToolCatalog.createPersonElementName, ToolCatalog.updatePersonElementName, ToolCatalog.deletePersonElementName] {
            #expect(update.text.contains(name), "\(name)")
        }

        let membership = await call(
            ToolCatalog.addMemberName, ["contactIdentifier": "c-1", "groupIdentifier": "group-a"], store: store, person: person)
        #expect(membership.isError)
        #expect(membership.text.contains(ToolCatalog.addPersonToGroupName))
        #expect(membership.text.contains(ToolCatalog.removePersonFromGroupName))
        #expect(person.log.isEmpty)
        #expect(store.contacts[0].postalAddresses.isEmpty)
    }

    @Test("Only the person tools write through Contacts.app, and update_person sends only what it was given")
    func personRoute() async {
        let store = FakeContactStore()
        let person = FakePersonStore()
        person.people["c-1"] = PersonRecord(id: "c-1", values: [.name: "Ada Fictitious", .note: "old"], company: false)
        let result = await call(
            ToolCatalog.updatePersonName,
            ["id": "c-1", "note": "new note", "expected_name": "Ada Fictitious", "confirm": true], store: store, person: person)
        #expect(!result.isError, "\(result.text)")
        #expect(person.log == ["set note"])
        #expect(person.people["c-1"]?.values[.note] == "new note")
        #expect(result.notices.contains("Saved note of 'Ada Fictitious'"))
    }

    @Test("Automation denied refuses every person tool before anything is written")
    func personRefusals() async {
        let person = FakePersonStore()
        person.people["c-1"] = PersonRecord(id: "c-1", values: [:], company: false)
        person.availabilityValue = .automationDenied
        let calls: [(String, [String: Value])] = [
            (ToolCatalog.getPersonName, ["id": "c-1"]),
            (ToolCatalog.updatePersonName, ["id": "c-1", "nickname": "n"]),
            (ToolCatalog.createPersonElementName, ["id": "c-1", "element": "phone", "value": "+1 555 0100"]),
            (ToolCatalog.updatePersonElementName, ["id": "c-1", "element": "phone", "element_id": "e", "value": "x"]),
            (ToolCatalog.deletePersonElementName, ["id": "c-1", "element": "phone", "element_id": "e", "expected_name": "phone", "confirm": true]),
            (ToolCatalog.addPersonToGroupName, ["id": "c-1", "group_id": "g"]),
            (ToolCatalog.removePersonFromGroupName, ["id": "c-1", "group_id": "g", "expected_name": "Ada"]),
        ]
        for (name, arguments) in calls {
            let result = await call(name, arguments, person: person)
            #expect(result.isError, "\(name)")
            #expect(result.text.contains("Automation"), "\(name)")
        }
        #expect(person.log.isEmpty)
        person.availabilityValue = .ready
        let empty = await call(ToolCatalog.updatePersonName, ["id": "c-1"], person: person)
        #expect(empty.isError)
        #expect(person.log.isEmpty)
    }

    @Test("A save that landed is reported as saved, not as an error, when reading it back fails: a retry would duplicate it")
    func readBackFailure() async {
        let person = FakePersonStore()
        person.people["c-1"] = PersonRecord(id: "c-1", values: [.name: "Ada"], company: false)
        person.failReadsAfterWrite = true
        let result = await call(ToolCatalog.updatePersonName, ["id": "c-1", "nickname": "n"], person: person)
        #expect(!result.isError)
        #expect(result.notices.contains("Saved: nickname for 'Ada'. Reading the person back failed, so the change is not confirmed"))
        #expect(result.objects == [TouchedObject(name: "Ada", identifier: "c-1")])
        #expect(person.log.count == 1)
        let created = await call(
            ToolCatalog.createPersonElementName, ["id": "c-1", "element": "phone", "value": "+1 555 0100"], person: person)
        #expect(!created.isError)
        #expect(created.json["element_id"] as? String == "element-1")
        #expect(created.notices.contains("not confirmed"))
    }

    @Test("A blank predicate is refused instead of becoming a search of every contact")
    func blankPredicate() async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        for arguments: [String: Value] in [["name": ""], ["identifiers": [" "]], ["identifiers": []]] {
            let result = await call(ToolCatalog.searchName, arguments, store: store)
            #expect(result.isError, "\(arguments)")
        }
    }

    @Test("Entries read from a record can be sent back, localizedLabel included")
    func roundTrip() async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        let entry: Value = ["identifier": "phone-c-1", "label": "_$!<Mobile>!$_", "localizedLabel": "mobile", "value": "+1 555 0199"]
        let result = await call(ToolCatalog.updateName, ["identifier": "c-1", "expected_name": "Ada Fictitious", "confirm": true, "phoneNumbers": [entry]], store: store)
        #expect(!result.isError, "\(result.text)")
        #expect(store.contacts[0].phoneNumbers.first?.value == "+1 555 0199")
    }

    @Test("changedProperties leaves out an argument sent as null")
    func nullIsNotAChange() async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        let result = await call(ToolCatalog.updateName, ["identifier": "c-1", "givenName": .null, "jobTitle": "Dr"], store: store)
        #expect(result.notices.contains("Changed jobTitle of the contact"))
    }
}
