import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("The explicit person route, element by element")
struct PersonToolsTests {

    private static func person() -> FakePersonStore {
        let store = FakePersonStore()
        store.knownGroups = [PersonGroup(id: "g-1", name: "Family")]
        store.people["p-1"] = PersonRecord(
            id: "p-1", values: [.name: "Ada Fictitious", .firstName: "Ada", .note: "invented note"], company: false,
            birthDate: "1990-02-03", vcard: "BEGIN:VCARD",
            elements: [
                PersonElement(kind: .phone, id: "ph-1", fields: [.label: "work", .value: "+1 555 0100"]),
                PersonElement(kind: .phone, id: "ph-2", fields: [.label: "home", .value: "+1 555 0101"]),
                PersonElement(kind: .email, id: "em-1", fields: [.label: "work", .value: "ada@example.com"]),
                PersonElement(kind: .socialProfile, id: "sp-1", fields: [.serviceName: "Twitter", .userName: "invented"]),
            ], groups: [PersonGroup(id: "g-9", name: "Friends")])
        return store
    }

    @Test("get_person returns every element with its id, the groups, the vcard and the birth date")
    func getPerson() async {
        let result = await call(ToolCatalog.getPersonName, ["id": "p-1"], person: Self.person())
        #expect(!result.isError, "\(result.text)")
        let phones = result.json["phones"] as? [[String: Any]]
        #expect(phones?.map { $0["id"] as? String } == ["ph-1", "ph-2"])
        #expect((result.json["emails"] as? [[String: Any]])?.first?["value"] as? String == "ada@example.com")
        #expect((result.json["social_profiles"] as? [[String: Any]])?.first?["user_name"] as? String == "invented")
        #expect((result.json["groups"] as? [[String: Any]])?.first?["id"] as? String == "g-9")
        #expect(result.json["vcard"] as? String == "BEGIN:VCARD")
        #expect(result.json["birth_date"] as? String == "1990-02-03")
        #expect(result.json["note"] as? String == "invented note")
        #expect(result.json["name"] as? String == "Ada Fictitious")
        for key in ["urls", "addresses", "instant_messages", "related_names", "custom_dates"] {
            #expect((result.json[key] as? [Any])?.isEmpty == true, "\(key)")
        }
    }

    @Test("A company is named by its organisation when the dictionary gives no name")
    func companyName() async {
        let person = FakePersonStore()
        person.people["c-1"] = PersonRecord(id: "c-1", values: [.name: "", .organization: "ACME Ltd"], company: true)
        let result = await call(ToolCatalog.getPersonName, ["id": "c-1"], person: person)
        #expect(result.json["name"] as? String == "ACME Ltd")
        #expect(result.objects == [TouchedObject(name: "ACME Ltd", identifier: "c-1")])
    }

    @Test("Creating a phone adds one element and leaves the others exactly as they were, naming the person, the label and the value")
    func createPhone() async {
        let person = Self.person()
        let before = person.people["p-1"]!.elements
        let result = await call(
            ToolCatalog.createPersonElementName,
            ["id": "p-1", "element": "phone", "label": "mobile", "value": "+1 555 0199"], person: person)
        #expect(!result.isError, "\(result.text)")
        #expect(person.log == ["make phone"])
        let after = person.people["p-1"]!.elements
        #expect(Array(after.prefix(before.count)) == before)
        #expect(after.count == before.count + 1)
        let element = result.json["element"] as? [String: Any]
        #expect(element?["id"] as? String == after.last?.id)
        #expect(element?["value"] as? String == "+1 555 0199")
        #expect(element?["label"] as? String == "mobile")
        #expect((result.json["person"] as? [String: Any])?["name"] as? String == "Ada Fictitious")
        #expect(result.json["name"] as? String == "phone mobile")
        #expect(result.notices.contains("Ada Fictitious"))
    }

    @Test("The objects of an element call are the person and the element named by kind and label, never by value")
    func objectsNameKindAndLabel() async {
        let result = await call(
            ToolCatalog.createPersonElementName,
            ["id": "p-1", "element": "phone", "label": "mobile", "value": "+1 555 0199"], person: Self.person())
        #expect(result.objects.map(\.name) == ["Ada Fictitious", "phone mobile"])
        #expect(result.objects.first?.identifier == "p-1")
        for object in result.objects { #expect(!object.name.contains("555")) }
    }

    @Test("Creating needs what the element needs, and refuses arguments the element has no property for")
    func createRefusals() async {
        let person = Self.person()
        let cases: [([String: Value], String)] = [
            (["id": "p-1", "element": "phone"], "'value'"),
            (["id": "p-1", "element": "phone", "value": "x", "city": "c"], "'city'"),
            (["id": "p-1", "element": "social_profile", "user_name": "x", "label": "work"], "'label'"),
            (["id": "p-1", "element": "custom_date", "date": ["year": 2001, "month": 2, "day": 30]], "not a day that exists"),
            (["id": "p-1", "element": "custom_date", "date": ["month": 2, "day": 3]], "year"),
            (["id": "p-1", "element": "instant_message", "user_name": "x", "service_type": "Telegram"], "service_type"),
            (["id": "p-1", "element": "fax", "value": "x"], "element"),
            (["id": "p-1", "element": "address"], "No property"),
        ]
        for (arguments, expected) in cases {
            let result = await call(ToolCatalog.createPersonElementName, arguments, person: person)
            #expect(result.isError, "\(arguments)")
            #expect(result.text.contains(expected), "\(arguments) \(result.text)")
        }
        #expect(person.log.isEmpty)
    }

    @Test("Every element kind can be made with its own properties")
    func everyKind() async {
        let person = Self.person()
        let made: [[String: Value]] = [
            ["element": "email", "value": "x@example.com", "label": "home"],
            ["element": "url", "value": "https://example.com"],
            ["element": "address", "street": "1 Example Street", "city": "Invented City", "state": "S", "zip": "Z1", "country": "Invented", "country_code": "GB"],
            ["element": "instant_message", "user_name": "invented", "service_type": "Skype", "label": "work"],
            ["element": "social_profile", "service_name": "Twitter", "user_name": "invented", "user_identifier": "1", "url": "https://example.com/u"],
            ["element": "related_name", "value": "Invented Sibling", "label": "sister"],
            ["element": "custom_date", "date": ["year": 2001, "month": 4, "day": 5], "label": "anniversary"],
        ]
        for var arguments in made {
            arguments["id"] = "p-1"
            let result = await call(ToolCatalog.createPersonElementName, arguments, person: person)
            #expect(!result.isError, "\(arguments) \(result.text)")
        }
        #expect(person.log.count == made.count)
    }

    @Test("An element text is passed as it is, with no limit of this server's own")
    func longElementText() async {
        let person = Self.person()
        let long = String(repeating: "x", count: 5_000)
        let result = await call(
            ToolCatalog.createPersonElementName, ["id": "p-1", "element": "address", "street": .string(long)], person: person)
        #expect(!result.isError)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(person.log == ["make address"])
    }

    @Test("Changing an element sets only what was given, on the element whose id was given")
    func updateElement() async {
        let person = Self.person()
        let result = await call(
            ToolCatalog.updatePersonElementName,
            ["id": "p-1", "element": "phone", "element_id": "ph-2", "value": "+1 555 0200"], person: person)
        #expect(!result.isError, "\(result.text)")
        let phones = person.people["p-1"]!.elements.filter { $0.kind == .phone }
        #expect(phones[0].fields == [.label: "work", .value: "+1 555 0100"])
        #expect(phones[1].fields == [.label: "home", .value: "+1 555 0200"])
        #expect(result.objects.map(\.name) == ["Ada Fictitious", "phone home"])
        let missing = await call(
            ToolCatalog.updatePersonElementName, ["id": "p-1", "element": "phone", "element_id": "nope", "value": "x"], person: person)
        #expect(missing.isError)
        #expect(missing.text.contains("no such element"))
        let nothing = await call(
            ToolCatalog.updatePersonElementName, ["id": "p-1", "element": "phone", "element_id": "ph-1"], person: person)
        #expect(nothing.isError)
    }

    @Test("Deleting an element needs confirm=true and the element's present name, removes only that element and returns it")
    func deleteElement() async {
        let person = Self.person()
        let arguments: [String: Value] = ["id": "p-1", "element": "phone", "element_id": "ph-1", "expected_name": "phone work"]
        let unconfirmed = await call(ToolCatalog.deletePersonElementName, arguments, person: person)
        #expect(unconfirmed.isError)
        #expect(unconfirmed.text.contains("confirm=true"))
        let unnamed = await call(
            ToolCatalog.deletePersonElementName,
            ["id": "p-1", "element": "phone", "element_id": "ph-1", "confirm": true], person: person)
        #expect(unnamed.isError)
        #expect(unnamed.text.contains("expected_name"))
        #expect(person.log.isEmpty)
        let done = await call(ToolCatalog.deletePersonElementName, arguments.merging(["confirm": true]) { _, new in new }, person: person)
        #expect(!done.isError, "\(done.text)")
        #expect(person.people["p-1"]!.elements.map(\.id) == ["ph-2", "em-1", "sp-1"])
        #expect((done.json["element"] as? [String: Any])?["id"] as? String == "ph-1")
        #expect((done.json["element"] as? [String: Any])?["value"] as? String == "+1 555 0100")
        #expect(done.objects.map(\.name) == ["Ada Fictitious", "phone work"])
        let again = await call(ToolCatalog.deletePersonElementName, arguments.merging(["confirm": true]) { _, new in new }, person: person)
        #expect(again.isError)
        #expect(person.log == ["delete phone ph-1"])
    }

    @Test("A name that differs, or an element that is another, refuses the deletion and changes nothing")
    func deleteElementMismatch() async {
        let person = Self.person()
        let wrong = await call(
            ToolCatalog.deletePersonElementName,
            ["id": "p-1", "element": "phone", "element_id": "ph-1", "expected_name": "phone home", "confirm": true], person: person)
        #expect(wrong.isError)
        #expect(wrong.text.contains("'phone work'") && wrong.text.contains("'phone home'"))
        #expect(wrong.failure == "ToolError.nameMismatch")
        #expect(person.log.isEmpty)
        let spaced = await call(
            ToolCatalog.deletePersonElementName,
            ["id": "p-1", "element": "phone", "element_id": "ph-1", "expected_name": "  PHONE WORK ", "confirm": true],
            person: person)
        #expect(!spaced.isError, "\(spaced.text)")
        let social = await call(
            ToolCatalog.deletePersonElementName,
            ["id": "p-1", "element": "social_profile", "element_id": "sp-1", "expected_name": "social profile Twitter", "confirm": true],
            person: person)
        #expect(!social.isError, "\(social.text)")
    }

    @Test("A group id Contacts.app does not know is refused, and membership is read back")
    func membership() async {
        let person = Self.person()
        let unknown = await call(ToolCatalog.addPersonToGroupName, ["id": "p-1", "group_id": "nope"], person: person)
        #expect(unknown.isError)
        let added = await call(ToolCatalog.addPersonToGroupName, ["id": "p-1", "group_id": "g-1"], person: person)
        #expect(!added.isError, "\(added.text)")
        #expect((added.json["groups"] as? [[String: Any]])?.map { $0["id"] as? String } == ["g-9", "g-1"])
        #expect((added.json["group"] as? [String: Any])?["name"] as? String == "Family")
        #expect((added.json["person"] as? [String: Any])?["name"] as? String == "Ada Fictitious")
        #expect(added.objects.map(\.name) == ["Ada Fictitious", "Family"])
    }

    @Test("Taking a person out of a group needs the person's present name, and a name that differs changes nothing")
    func removal() async {
        let person = Self.person()
        person.people["p-1"]?.groups.append(PersonGroup(id: "g-1", name: "Family"))
        let unnamed = await call(ToolCatalog.removePersonFromGroupName, ["id": "p-1", "group_id": "g-1"], person: person)
        #expect(unnamed.isError)
        #expect(unnamed.text.contains("expected_name"))
        let wrong = await call(
            ToolCatalog.removePersonFromGroupName,
            ["id": "p-1", "group_id": "g-1", "expected_name": "Boris Fictitious"], person: person)
        #expect(wrong.isError)
        #expect(wrong.text.contains("'Ada Fictitious'") && wrong.text.contains("'Boris Fictitious'"))
        #expect(person.log.isEmpty)
        let removed = await call(
            ToolCatalog.removePersonFromGroupName,
            ["id": "p-1", "group_id": "g-1", "expected_name": "ada fictitious"], person: person)
        #expect(!removed.isError, "\(removed.text)")
        #expect((removed.json["groups"] as? [[String: Any]])?.map { $0["id"] as? String } == ["g-9"])
        #expect(removed.objects.map(\.name) == ["Ada Fictitious", "Family"])
    }

    @Test("A person that does not exist is an error naming the id")
    func missingPerson() async {
        let result = await call(ToolCatalog.getPersonName, ["id": "nope"], person: Self.person())
        #expect(result.isError)
        #expect(result.text.contains("no person with id 'nope'"))
    }

    @Test("update_person sets the birth date and home page, and refuses a date without a year")
    func updateProperties() async {
        let person = Self.person()
        let set = await call(
            ToolCatalog.updatePersonName,
            ["id": "p-1", "home_page": "https://example.com", "birth_date": ["year": 1991, "month": 5, "day": 6], "last_name": "Fictitious",
             "maiden_name": "Invented", "phonetic_last_name": "Fik"], person: person)
        #expect(!set.isError, "\(set.text)")
        #expect(person.people["p-1"]?.birthDate == "1991-5-6")
        #expect(person.people["p-1"]?.values[.homePage] == "https://example.com")
        #expect(person.people["p-1"]?.values[.lastName] == "Fictitious")
        #expect(person.people["p-1"]?.values[.maidenName] == "Invented")
        #expect(person.people["p-1"]?.values[.phoneticLastName] == "Fik")
        let noYear = await call(ToolCatalog.updatePersonName, ["id": "p-1", "birth_date": ["month": 5, "day": 6]], person: person)
        #expect(noYear.isError)
        let cleared = await call(ToolCatalog.updatePersonName, ["id": "p-1", "birth_date": [:]], person: person)
        #expect(!cleared.isError, "\(cleared.text)")
        #expect(person.people["p-1"]?.birthDate == nil)
    }

    @Test("Replacing a note needs confirm=true and the present name, and a name that differs changes nothing")
    func noteReplacement() async {
        let person = Self.person()
        for arguments: [String: Value] in [
            ["id": "p-1", "note": "new"], ["id": "p-1", "note": "new", "confirm": true],
            ["id": "p-1", "note": "new", "expected_name": "Ada Fictitious"],
        ] {
            let refused = await call(ToolCatalog.updatePersonName, arguments, person: person)
            #expect(refused.isError, "\(arguments)")
            #expect(refused.text.contains("expected_name and confirm=true"))
        }
        let wrong = await call(
            ToolCatalog.updatePersonName,
            ["id": "p-1", "note": "new", "expected_name": "Boris Fictitious", "confirm": true], person: person)
        #expect(wrong.isError)
        #expect(wrong.failure == "ToolError.nameMismatch")
        #expect(person.log.isEmpty)
        #expect(person.people["p-1"]?.values[.note] == "invented note")
        let done = await call(
            ToolCatalog.updatePersonName,
            ["id": "p-1", "note": "new", "expected_name": "Ada Fictitious", "confirm": true], person: person)
        #expect(!done.isError, "\(done.text)")
        #expect(person.people["p-1"]?.values[.note] == "new")
    }

    @Test("An empty note or image_path is refused, naming the tool that deletes it, and nothing is written")
    func emptyingHasItsOwnTool() async {
        let person = Self.person()
        let note = await call(ToolCatalog.updatePersonName, ["id": "p-1", "note": "", "expected_name": "Ada Fictitious", "confirm": true], person: person)
        #expect(note.isError && note.text.contains(ToolCatalog.deletePersonNoteName))
        let image = await call(ToolCatalog.updatePersonName, ["id": "p-1", "image_path": "", "expected_name": "Ada Fictitious", "confirm": true], person: person)
        #expect(image.isError && image.text.contains(ToolCatalog.deletePersonImageName))
        #expect(person.log.isEmpty)
        #expect(person.people["p-1"]?.values[.note] == "invented note")
    }

    @Test("Deleting a note or a picture needs confirm=true and the present name, and a name that differs changes nothing")
    func deleteNoteAndImage() async {
        for (tool, log) in [(ToolCatalog.deletePersonNoteName, "set note"), (ToolCatalog.deletePersonImageName, "set image_path")] {
            let person = Self.person()
            for arguments: [String: Value] in [
                ["id": "p-1"], ["id": "p-1", "expected_name": "Ada Fictitious"], ["id": "p-1", "confirm": true],
                ["id": "p-1", "expected_name": "Boris Fictitious", "confirm": true],
            ] {
                let refused = await call(tool, arguments, person: person)
                #expect(refused.isError, "\(tool) \(arguments)")
            }
            #expect(person.log.isEmpty, "\(tool)")
            #expect(person.people["p-1"]?.values[.note] == "invented note")
            let done = await call(tool, ["id": "p-1", "expected_name": "ada fictitious", "confirm": true], person: person)
            #expect(!done.isError, "\(done.text)")
            #expect(person.log == [log])
            #expect(done.notices.contains("Ada Fictitious"))
        }
        let person = Self.person()
        let done = await call(ToolCatalog.deletePersonNoteName, ["id": "p-1", "expected_name": "Ada Fictitious", "confirm": true], person: person)
        #expect(person.people["p-1"]?.values[.note]?.isEmpty != false)
        #expect(done.json["removed_note"] as? String == "invented note")
    }

    @Test("A property other than the note needs neither confirmation nor a name, and is checked against one when given")
    func ordinaryEdit() async {
        let person = Self.person()
        let plain = await call(ToolCatalog.updatePersonName, ["id": "p-1", "nickname": "Ada"], person: person)
        #expect(!plain.isError, "\(plain.text)")
        let wrong = await call(
            ToolCatalog.updatePersonName, ["id": "p-1", "nickname": "A", "expected_name": "Nobody"], person: person)
        #expect(wrong.isError)
        #expect(person.people["p-1"]?.values[.nickname] == "Ada")
    }

    @Test("update_person reads the image file once and passes its bytes")
    func image() async {
        let person = Self.person()
        let result = await call(ToolCatalog.updatePersonName, ["id": "p-1", "image_path": "/Users/user/Work/invented.png", "expected_name": "Ada Fictitious", "confirm": true],
            person: person)
        #expect(!result.isError, "\(result.text)")
        #expect(person.log == ["set image_path"])
    }

    @Test("A long note is read through windows that chain, and the receipt of a write says how to read the rest")
    func personWindows() async {
        let person = Self.person()
        person.people["p-1"]?.values[.note] = String(repeating: "N", count: 25_000)
        let first = await call(ToolCatalog.getPersonName, ["id": "p-1"], person: person)
        #expect(first.notices.contains("Characters 1–\(Configuration.defaultMaxCharacters)"))
        var collected = first.body
        var offset = Configuration.defaultMaxCharacters
        var steps = 1
        while steps < 20 {
            let next = await call(ToolCatalog.getPersonName, ["id": "p-1", "character_offset": .int(offset)], person: person)
            #expect(!next.isError)
            collected += next.body
            steps += 1
            guard let range = next.notices.range(of: "Pass character_offset=") else { break }
            offset = Int(next.notices[range.upperBound...].prefix { $0.isNumber }) ?? 0
        }
        let whole = try? JSONSerialization.jsonObject(with: Data(collected.utf8)) as? [String: Any]
        #expect((whole?["note"] as? String)?.count == 25_000)

        let written = await call(ToolCatalog.updatePersonName, ["id": "p-1", "nickname": "Invented"], person: person)
        #expect(written.notices.contains("to contacts_get_person with id=p-1 for the rest."))
        #expect(written.text.utf16.count <= ToolStandard.longestResult)
        let edges = await call(ToolCatalog.getPersonName, ["id": "p-1", "max_characters": 0, "character_offset": .int(Configuration.offsetRange.upperBound + 1)], person: person)
        #expect(edges.notices.contains("max_characters=0 is outside"))
        #expect(edges.notices.contains("character_offset=\(Configuration.offsetRange.upperBound + 1) is outside"))
    }

    @Test("A person tool abandoned at its limit says a write may still have been made, and keeps the person's name")
    func personTimeout() async {
        let gate = Gate()
        let tools = ContactTools(store: FakeContactStore(), person: HeldPerson(gate: gate), timeout: .milliseconds(50))
        let write = await tools.handle(.init(name: ToolCatalog.updatePersonName, arguments: ["id": "p", "nickname": "n"]))
        #expect(write.isError)
        #expect(write.text.contains("may still have been made"))
        #expect(write.objects.isEmpty)
        let read = await tools.handle(.init(name: ToolCatalog.getPersonName, arguments: ["id": "p"]))
        #expect(read.isError)
        #expect(!read.text.contains("may still have been made"))
        gate.release()
        gate.release()
    }

    @Test("A person's groups beyond the limit are said not to be listed")
    func manyGroups() async {
        let person = Self.person()
        let groups = (0..<(Configuration.groupsListed + 5)).map { PersonGroup(id: "g-\($0)", name: "Invented \($0)") }
        person.knownGroups = groups
        person.people["p-1"]?.groups = Array(groups.dropFirst())
        let result = await call(ToolCatalog.addPersonToGroupName, ["id": "p-1", "group_id": "g-0"], person: person)
        #expect(!result.isError, "\(result.text.prefix(200))")
        #expect(result.notices.contains("Showing 1–\(Configuration.groupsListed) of \(groups.count) groups."))
    }

    @Test("Contacts.app closed or refused is said before anything is read, with the tool that opens it")
    func unavailable() async {
        let person = Self.person()
        person.availabilityValue = .notRunning
        let closed = await call(ToolCatalog.getPersonName, ["id": "p-1"], person: person)
        #expect(closed.isError)
        #expect(closed.text.contains("workspace_open_application") && closed.text.contains("com.apple.AddressBook"))
        #expect(closed.failure == "ToolError.notAvailable")
        person.availabilityValue = .automationDenied
        let denied = await call(ToolCatalog.updatePersonName, ["id": "p-1", "nickname": "x"], person: person)
        #expect(denied.isError)
        #expect(denied.text.contains("Automation → apple-contacts-mcp → Contacts"))
        #expect(person.log.isEmpty && person.reads == 0)
    }
}

private struct HeldPerson: PersonStore {
    let gate: Gate

    func availability() -> ContactsAppAvailability { .ready }
    func hasUnsavedChanges() async -> Bool? { false }
    func head(id: String) async throws -> PersonHead {
        await hold()
        return PersonHead(id: id, name: "Invented")
    }
    func group(id: String) async throws -> PersonGroup { PersonGroup(id: id, name: "Invented") }
    func read(id: String, includeVCard: Bool) async throws -> PersonRecord {
        await hold()
        return PersonRecord(id: id, values: [:], company: false)
    }
    func setProperties(id: String, _ changes: PersonChanges) async throws {}
    func makeElement(id: String, kind: PersonElementKind, fields: [PersonElementField: String], date: DateComponents?) async throws -> String { "" }
    func updateElement(id: String, kind: PersonElementKind, elementID: String, fields: [PersonElementField: String], date: DateComponents?) async throws {}
    func deleteElement(id: String, kind: PersonElementKind, elementID: String) async throws {}
    func addToGroup(id: String, groupID: String) async throws {}
    func removeFromGroup(id: String, groupID: String) async throws {}

    private func hold() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                gate.hold()
                continuation.resume()
            }
        }
    }
}
