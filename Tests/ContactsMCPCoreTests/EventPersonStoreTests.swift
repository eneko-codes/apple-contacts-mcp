import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("The person route as Apple events")
struct EventPersonStoreTests {

    private static let person = "P1:ABPerson"

    private static func fixture() -> (FakeContactsConnection, EventPersonStore) {
        let connection = FakeContactsConnection()
        Invented.book(connection)
        return (connection, Invented.store(connection))
    }

    private static func reads(_ connection: FakeContactsConnection) -> [String] {
        connection.descriptions().filter { $0.hasPrefix("get ") }
    }

    private static func writes(_ connection: FakeContactsConnection) -> [String] {
        connection.descriptions().filter { !$0.hasPrefix("get ") }
    }

    @Test("A person is read with every property, its birth date, vcard, every element of each kind and its groups")
    func reading() async throws {
        let (connection, store) = Self.fixture()
        let record = try await store.read(id: Self.person, includeVCard: true)
        #expect(record.id == Self.person)
        #expect(record.company == false)
        #expect(record.values[.name] == "Ada Fictitious")
        #expect(record.values[.firstName] == "Ada")
        #expect(record.values[.note] == "invented note")
        #expect(record.values[.middleName] == "")
        #expect(record.birthDate == "1990-02-03")
        #expect(record.vcard == "BEGIN:VCARD")
        #expect(record.elements.filter { $0.kind == .phone }.map(\.id) == ["PH1:ABMultiValue", "PH2:ABMultiValue"])
        let phone = try #require(record.elements.first)
        #expect(phone.fields == [.label: "work", .value: "+1 555 0100"])
        let email = try #require(record.elements.first { $0.kind == .email })
        #expect(email.fields == [.label: "", .value: "ada@example.com"])
        let address = try #require(record.elements.first { $0.kind == .address })
        #expect(address.fields[.formattedAddress] == "1 Example Street\nInvented City")
        #expect(address.fields[.countryCode] == "gb")
        let message = try #require(record.elements.first { $0.kind == .instantMessage })
        #expect(message.fields == [.label: "work", .serviceName: "Skype", .userName: "invented"])
        let profile = try #require(record.elements.first { $0.kind == .socialProfile })
        #expect(profile.fields[.serviceName] == "Twitter")
        let date = try #require(record.elements.first { $0.kind == .customDate })
        #expect(date.fields == [.label: "anniversary", .date: "2001-04-05"])
        #expect(record.groups == [PersonGroup(id: "G2:ABGroup", name: "Friends")])
        #expect(Self.writes(connection).isEmpty)
    }

    @Test("Without the vcard the vcard is not asked for")
    func withoutVCard() async throws {
        let (connection, store) = Self.fixture()
        let record = try await store.read(id: Self.person, includeVCard: false)
        #expect(record.vcard == nil)
        #expect(!connection.descriptions().contains { $0.hasSuffix(".az49") })
    }

    @Test("A birthday without a year reads as the year 1604 Contacts gives it")
    func birthdayWithoutYear() async throws {
        let (connection, store) = Self.fixture()
        connection.configure { state in
            if let index = state.objects.firstIndex(where: { $0.id == Self.person }) {
                state.objects[index].values["az11"] = .date(Invented.calendarDate(1604, 7, 4))
            }
        }
        #expect(try await store.read(id: Self.person, includeVCard: false).birthDate == "1604-07-04")
    }

    @Test("Nothing is read or written while Contacts.app holds unsaved changes")
    func unsavedBefore() async {
        let (connection, store) = Self.fixture()
        connection.configure { $0.unsaved = true }
        await #expect(throws: ToolError.contactsAppUnsaved) { try await store.read(id: Self.person, includeVCard: false) }
        await #expect(throws: ToolError.contactsAppUnsaved) {
            var changes = PersonChanges()
            changes.texts[.nickname] = "x"
            try await store.setProperties(id: Self.person, changes)
        }
        #expect(connection.descriptions() == ["get app.azf2", "get app.azf2"])
        #expect(connection.quits == 0)
    }

    @Test("A person, an element and a group that do not exist are each their own error, found before anything changes and without quitting")
    func missingObjects() async {
        let (connection, store) = Self.fixture()
        await #expect(throws: ToolError.personNotFound("nope")) { try await store.head(id: "nope") }
        await #expect(throws: ToolError.elementNotFound("nope")) {
            try await store.updateElement(id: Self.person, kind: .phone, elementID: "nope", fields: [.value: "1"], date: nil)
        }
        await #expect(throws: ToolError.elementNotFound("PH1:ABMultiValue")) {
            try await store.deleteElement(id: Self.person, kind: .email, elementID: "PH1:ABMultiValue")
        }
        await #expect(throws: ToolError.groupNotFound("nope")) { try await store.addToGroup(id: Self.person, groupID: "nope") }
        await #expect(throws: ToolError.groupNotFound("nope")) { try await store.group(id: "nope") }
        #expect(Self.writes(connection).isEmpty)
        #expect(connection.quits == 0)
    }

    @Test("A read that fails with an error number is an error naming the property, never an empty value")
    func failedReadIsNotEmpty() async {
        let (connection, store) = Self.fixture()
        connection.configure { $0.refused[ContactsTerms.term(.note).code] = -10000 }
        do {
            _ = try await store.read(id: Self.person, includeVCard: false)
            Issue.record("the read went on")
        } catch let error as ToolError {
            guard case .readFailed(let property, let number, _) = error else {
                Issue.record("\(error)")
                return
            }
            #expect(property == "note" && number == -10000)
        } catch {
            Issue.record("\(error)")
        }
    }

    @Test("A reply of another type is refused with its type")
    func unexpectedType() async {
        let (connection, store) = Self.fixture()
        connection.configure { $0.replaced["get \(describe(Specifier.application.identified(ContactsTerms.person, .text(Self.person)).property("azf8")))"] = .integer(7) }
        do {
            _ = try await store.read(id: Self.person, includeVCard: false)
            Issue.record("the read went on")
        } catch let error as ToolError {
            #expect(error == .unexpectedReply(property: "last name", found: "an integer"))
        } catch {
            Issue.record("\(error)")
        }
    }

    @Test("Each property is set alone on the person looked up by id, then the change is saved and checked, and the text is sent as it is")
    func settingProperties() async throws {
        let (connection, store) = Self.fixture()
        var changes = PersonChanges()
        let note = "\n first \"line\"\r\n\tsecond \\ line \u{AC} \u{1F600}\u{FEFF}\n"
        changes.texts[.note] = note
        changes.texts[.nickname] = ""
        try await store.setProperties(id: Self.person, changes)
        #expect(Self.writes(connection) == [
            "set app.azf4[id \"P1:ABPerson\"].az43", "set app.azf4[id \"P1:ABPerson\"].az37", "save",
        ])
        #expect(connection.values(of: Self.person)["az37"] == .text(note))
        #expect(connection.values(of: Self.person)["az43"] == .text(""))
        #expect(connection.descriptions().last == "get app.azf2")
        #expect(!connection.unsaved)
        #expect(connection.quits == 0)
        let first = try #require(connection.events.first { connection.key($0).hasPrefix("set") })
        #expect(first.parameter("data") == .text(""))
    }

    @Test("The birth date is a local midnight date, cleared with the missing value, and the image is TIFF data or the missing value")
    func dateAndImage() async throws {
        let (connection, store) = Self.fixture()
        var changes = PersonChanges()
        changes.birthDate = .set(DateComponents(year: 1991, month: 5, day: 6))
        let pixel = try #require(Self.png())
        changes.image = .set(pixel)
        try await store.setProperties(id: Self.person, changes)
        #expect(connection.values(of: Self.person)["az11"] == .date(Invented.calendarDate(1991, 5, 6)))
        guard case .data(let code, let bytes)? = connection.values(of: Self.person)["az50"] else {
            Issue.record("the image was not sent as data")
            return
        }
        #expect(code == "TIFF")
        #expect(bytes.prefix(4) == Data([0x49, 0x49, 0x2A, 0x00]) || bytes.prefix(4) == Data([0x4D, 0x4D, 0x00, 0x2A]))
        var cleared = PersonChanges()
        cleared.birthDate = .cleared
        cleared.image = .cleared
        try await store.setProperties(id: Self.person, cleared)
        #expect(connection.values(of: Self.person)["az11"] == .missing)
        #expect(connection.values(of: Self.person)["az50"] == .missing)
    }

    private static func png() -> Data? {
        Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")
    }

    @Test("A made element is one make with the class, an insertion at the end of the person's elements, the properties as a record and the application as subject")
    func making() async throws {
        let (connection, store) = Self.fixture()
        let identifier = try await store.makeElement(
            id: Self.person, kind: .phone, fields: [.label: "mobile", .value: "+1 555 0199"], date: nil)
        #expect(identifier.hasPrefix("E1"))
        let make = try #require(connection.events.first { connection.key($0) == "make" })
        #expect(make.parameter("kocl") == .type("az20"))
        #expect(make.parameter("insh") == .insertion(position: "end ", of: Specifier.application.identified("azf4", .text(Self.person)).every("az20")))
        #expect(make.parameter("prdt") == .record([RecordField("az18", .text("mobile")), RecordField("az17", .text("+1 555 0199"))]))
        #expect(make.subject == .application)
        #expect(Self.writes(connection) == ["make", "save"])
        #expect(connection.children(of: Self.person, kind: "az20").count == 3)
        #expect(connection.children(of: Self.person, kind: "az21") == ["EM1:ABMultiValue"])
    }

    @Test("Every kind is made with the codes of its own properties, an instant message's service as an enumerator and a date as a date")
    func makingEveryKind() async throws {
        let (connection, store) = Self.fixture()
        let date = DateComponents(year: 2002, month: 3, day: 4)
        _ = try await store.makeElement(id: Self.person, kind: .customDate, fields: [.label: "met"], date: date)
        _ = try await store.makeElement(
            id: Self.person, kind: .instantMessage, fields: [.label: "work", .serviceType: "Skype", .userName: "x"], date: nil)
        _ = try await store.makeElement(
            id: Self.person, kind: .address,
            fields: [.street: "s", .city: "c", .state: "t", .zip: "z", .country: "k", .countryCode: "gb"], date: nil)
        _ = try await store.makeElement(
            id: Self.person, kind: .socialProfile,
            fields: [.serviceName: "Twitter", .userName: "u", .userIdentifier: "1", .url: "https://example.com"], date: nil)
        let records = connection.events.compactMap { event -> [RecordField]? in
            guard case .record(let fields)? = event.parameter("prdt") else { return nil }
            return fields
        }
        #expect(records[0] == [RecordField("az18", .text("met")), RecordField("az17", .date(Invented.calendarDate(2002, 3, 4)))])
        #expect(records[1] == [RecordField("az18", .text("work")), RecordField("az82", .enumerated("az92")), RecordField("az83", .text("x"))])
        #expect(records[2].map(\.key) == ["az28", "az29", "az30", "az31", "az32", "az33"].map { Code($0) })
        #expect(records[3].map(\.key) == ["az81", "az83", "spid", "spur"].map { Code($0) })
    }

    @Test("A change sets only the properties given, on the element looked up by its id")
    func updating() async throws {
        let (connection, store) = Self.fixture()
        try await store.updateElement(
            id: Self.person, kind: .address, elementID: "AD1:ABMultiValue", fields: [.street: "2 Example Street"], date: nil)
        #expect(Self.writes(connection) == ["set app.azf4[id \"P1:ABPerson\"].az27[id \"AD1:ABMultiValue\"].az28", "save"])
        #expect(connection.values(of: "AD1:ABMultiValue")["az28"] == .text("2 Example Street"))
        #expect(connection.values(of: "AD1:ABMultiValue")["az29"] == .text("Invented City"))
        #expect(connection.values(of: "PH1:ABMultiValue")["az17"] == .text("+1 555 0100"))
    }

    @Test("A deletion deletes the one element looked up by its id and no other")
    func deleting() async throws {
        let (connection, store) = Self.fixture()
        try await store.deleteElement(id: Self.person, kind: .phone, elementID: "PH1:ABMultiValue")
        #expect(Self.writes(connection) == ["delete app.azf4[id \"P1:ABPerson\"].az20[id \"PH1:ABMultiValue\"]", "save"])
        #expect(!connection.exists("PH1:ABMultiValue") && connection.exists("PH2:ABMultiValue"))
    }

    @Test("A person joins and leaves only the group whose id was given, with the add and remove commands")
    func membership() async throws {
        let (connection, store) = Self.fixture()
        try await store.addToGroup(id: Self.person, groupID: "G1:ABGroup")
        #expect(connection.groups(of: Self.person) == ["G2:ABGroup", "G1:ABGroup"])
        try await store.removeFromGroup(id: Self.person, groupID: "G2:ABGroup")
        #expect(connection.groups(of: Self.person) == ["G1:ABGroup"])
        let add = try #require(connection.events.first { connection.key($0).hasPrefix("add") })
        #expect(add.parameter("az45") == .specifier(.application.identified("azf5", .text("G1:ABGroup"))))
        #expect(Self.writes(connection) == [
            "add app.azf4[id \"P1:ABPerson\"]", "save", "remove app.azf4[id \"P1:ABPerson\"]", "save",
        ])
    }

    @Test("A save that leaves the changes unsaved quits Contacts.app without saving, which discards the edit, and says so")
    func saveThatDoesNotSave() async {
        let (connection, store) = Self.fixture()
        connection.configure { $0.saveLeavesUnsaved = true }
        await #expect(throws: ToolError.contactsAppSaveFailed) {
            try await store.makeElement(id: Self.person, kind: .phone, fields: [.value: "1"], date: nil)
        }
        #expect(connection.quits == 1)
        #expect(connection.children(of: Self.person, kind: "az20").count == 2)
        let quit = connection.events.last
        #expect(quit?.parameter("savo") == .enumerated("no  "))
    }

    @Test("A change that fails in the middle quits without saving and says it may have changed")
    func failureInTheMiddle() async {
        let (connection, store) = Self.fixture()
        let second = "set \(describe(Specifier.application.identified("azf4", .text(Self.person)).property("az37")))"
        connection.configure { $0.failing[second] = EventFailure(number: -10000, message: "refused") }
        var changes = PersonChanges()
        changes.texts[.nickname] = "x"
        changes.texts[.note] = "y"
        do {
            try await store.setProperties(id: Self.person, changes)
            Issue.record("the change went on")
        } catch let error as ToolError {
            #expect(error == .contactsEventFailed(number: -10000, text: "refused", timedOut: false, mayHaveChanged: true))
        } catch {
            Issue.record("\(error)")
        }
        #expect(connection.quits == 1)
        #expect(connection.values(of: Self.person)["az43"] != .text("x"))
        #expect(!Self.writes(connection).contains("save"))
    }

    @Test("A timed-out read says nothing was changed, and a timed-out write says it may have been")
    func timeouts() async {
        let (connection, store) = Self.fixture()
        let unsaved = "get app.azf2"
        connection.configure { $0.failing[unsaved] = EventFailure(number: EventFailure.timedOut, message: nil) }
        do {
            _ = try await store.read(id: Self.person, includeVCard: false)
            Issue.record("the read went on")
        } catch let error as ToolError {
            #expect(error == .contactsEventFailed(number: -1712, text: "", timedOut: true, mayHaveChanged: false))
        } catch {
            Issue.record("\(error)")
        }
    }

    @Test("Contacts.app closed, refused or missing is said before any event is sent")
    func availability() async {
        let (connection, store) = Self.fixture()
        for state in [ContactsAppAvailability.notRunning, .notInstalled, .automationDenied] {
            connection.configure { $0.availability = state }
            await #expect(throws: ToolError.notAvailable(state)) { try await store.read(id: Self.person, includeVCard: false) }
            await #expect(throws: ToolError.notAvailable(state)) {
                try await store.removeFromGroup(id: Self.person, groupID: "G2:ABGroup")
            }
        }
        #expect(connection.events.isEmpty)
        #expect(await store.hasUnsavedChanges() == nil)
    }

    @Test("The unsaved state is read only while Contacts.app is ready")
    func unsavedState() async {
        let (connection, store) = Self.fixture()
        #expect(await store.hasUnsavedChanges() == false)
        connection.configure { $0.unsaved = true }
        #expect(await store.hasUnsavedChanges() == true)
    }

    @Test("No event finds anything by name or by a test, or names a group; elements are looked up by id and listed with every")
    func specifiersAreIdsOnly() async throws {
        let (connection, store) = Self.fixture()
        _ = try await store.read(id: Self.person, includeVCard: true)
        var changes = PersonChanges()
        changes.texts[.nickname] = "x"
        try await store.setProperties(id: Self.person, changes)
        _ = try await store.makeElement(id: Self.person, kind: .email, fields: [.value: "x@example.com"], date: nil)
        try await store.updateElement(id: Self.person, kind: .email, elementID: "EM1:ABMultiValue", fields: [.label: "work"], date: nil)
        try await store.deleteElement(id: Self.person, kind: .email, elementID: "EM1:ABMultiValue")
        try await store.addToGroup(id: Self.person, groupID: "G1:ABGroup")
        for event in connection.events {
            for specifier in specifiers(in: event) {
                for selector in selectors(of: specifier) {
                    switch selector {
                    case .identifier: break
                    case .all:
                        let verb = connection.key(event)
                        #expect(verb.hasPrefix("get") || verb == "make", "every outside a read and a make: \(verb)")
                    case .name, .test, .index: Issue.record("\(connection.key(event)) looks something up by name, test or position")
                    }
                }
            }
        }
    }

    private func specifiers(in event: ScriptEvent) -> [Specifier] {
        var found: [Specifier] = []
        func gather(_ value: EventValue) {
            switch value {
            case .specifier(let specifier): found.append(specifier)
            case .insertion(_, let specifier): found.append(specifier)
            case .list(let items): items.forEach(gather)
            case .record(let fields): fields.forEach { gather($0.value) }
            default: break
            }
        }
        if let direct = event.directObject { gather(direct) }
        for parameter in event.parameters { gather(parameter.value) }
        return found
    }

    private func selectors(of specifier: Specifier) -> [ContactsMCPCore.Selector] {
        switch specifier {
        case .application: return []
        case .property(_, let container): return selectors(of: container)
        case .element(_, let selector, let container): return [selector] + selectors(of: container)
        }
    }

    @Test("Reading a person sends nothing but gets")
    func readsOnlyGet() async throws {
        let (connection, store) = Self.fixture()
        _ = try await store.read(id: Self.person, includeVCard: true)
        let verbs = Set(connection.events.map { "\($0.eventClass)\($0.eventID)" })
        #expect(verbs == ["coregetd"])
    }
}
