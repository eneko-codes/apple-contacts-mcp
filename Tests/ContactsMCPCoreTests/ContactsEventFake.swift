import Foundation
import Synchronization

@testable import ContactsMCPCore

func describe(_ value: EventValue) -> String {
    switch value {
    case .text(let text): return "\"\(text)\""
    case .integer(let number): return "\(number)"
    case .real(let number): return "\(number)"
    case .boolean(let flag): return "\(flag)"
    case .enumerated(let code): return "\(code)"
    case .date(let moment): return "date \(Int(moment.timeIntervalSince1970))"
    case .specifier(let specifier): return describe(specifier)
    case .type(let code): return "type \(code)"
    case .file(let path): return "file \(path)"
    case .list(let items): return "{" + items.map(describe).joined(separator: ", ") + "}"
    case .record(let fields): return "{" + fields.map { "\($0.key): \(describe($0.value))" }.joined(separator: ", ") + "}"
    case .insertion(let position, let specifier): return "\(position) of \(describe(specifier))"
    case .missing: return "missing"
    case .data(let code, let bytes): return "\(bytes.count) bytes of \(code)"
    }
}

func describe(_ specifier: Specifier) -> String {
    switch specifier {
    case .application:
        return "app"
    case .property(let code, let container):
        return "\(describe(container)).\(code)"
    case .element(let kind, let selector, let container):
        let chosen: String
        switch selector {
        case .index(let position): chosen = "[\(position)]"
        case .all: chosen = "[*]"
        case .name(let name): chosen = "[\"\(name)\"]"
        case .identifier(let value): chosen = "[id \(describe(value))]"
        case .test: chosen = "[whose]"
        }
        return "\(describe(container)).\(kind)\(chosen)"
    }
}

final class FakeContactsConnection: ContactsConnection, @unchecked Sendable {

    struct Object: Equatable {
        var kind: Code
        var id: String
        var parent: String?
        var values: [Code: EventValue]
    }

    struct Snapshot: Equatable {
        var objects: [Object]
        var membership: [String: [String]]
    }

    struct State {
        var availability = ContactsAppAvailability.ready
        var events: [ScriptEvent] = []
        var objects: [Object] = []
        var membership: [String: [String]] = [:]
        var unsaved = false
        var saveLeavesUnsaved = false
        var committed = Snapshot(objects: [], membership: [:])
        var quits = 0
        var counter = 0
        var refused: [Code: Int] = [:]
        var replaced: [String: EventValue] = [:]
        var failing: [String: EventFailure] = [:]
    }

    private let state = Mutex(State())

    var events: [ScriptEvent] { state.withLock { $0.events } }

    func availability() -> ContactsAppAvailability { state.withLock { $0.availability } }

    func configure(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }

    func descriptions() -> [String] { events.map(key) }

    var quits: Int { state.withLock { $0.quits } }
    var unsaved: Bool { state.withLock { $0.unsaved } }

    func key(_ event: ScriptEvent) -> String {
        let verb: String
        switch "\(event.eventClass)\(event.eventID)" {
        case "coregetd": verb = "get"
        case "coresetd": verb = "set"
        case "corecrel": verb = "make"
        case "coredelo": verb = "delete"
        case "coresave": verb = "save"
        case "aevtquit": verb = "quit"
        case "az00az44": verb = "add"
        case "az00az46": verb = "remove"
        default: verb = "\(event.eventClass)\(event.eventID)"
        }
        guard let direct = event.directObject else { return verb }
        return "\(verb) \(describe(direct))"
    }

    func send(_ event: ScriptEvent, timeout: Duration) async throws -> EventValue {
        let outcome: Result<EventValue, EventFailure> = state.withLock { state in
            state.events.append(event)
            let name = key(event)
            if let failure = state.failing[name] { return .failure(failure) }
            if let value = state.replaced[name] { return .success(value) }
            do { return .success(try Self.answer(event, &state)) } catch let failure as EventFailure { return .failure(failure) } catch {
                return .failure(EventFailure(number: -1, message: nil))
            }
        }
        return try outcome.get()
    }

    @discardableResult
    func add(_ kind: Code, id: String, in parent: String? = nil, _ values: [Code: EventValue] = [:]) -> String {
        state.withLock { state in
            var held = values
            held["ID  "] = .text(id)
            state.objects.append(Object(kind: kind, id: id, parent: parent, values: held))
            state.committed = Snapshot(objects: state.objects, membership: state.membership)
            return id
        }
    }

    func join(person: String, group: String) {
        state.withLock { state in
            state.membership[person, default: []].append(group)
            state.committed = Snapshot(objects: state.objects, membership: state.membership)
        }
    }

    func values(of id: String) -> [Code: EventValue] {
        state.withLock { $0.objects.first { $0.id == id }?.values ?? [:] }
    }

    func exists(_ id: String) -> Bool { state.withLock { state in state.objects.contains { $0.id == id } } }

    func groups(of person: String) -> [String] { state.withLock { $0.membership[person] ?? [] } }

    func children(of person: String, kind: Code) -> [String] {
        state.withLock { $0.objects.filter { $0.parent == person && $0.kind == kind }.map(\.id) }
    }

    struct Failure: Error {}

    private static let noSuchObject = EventFailure(number: EventFailure.noSuchObject, message: nil)

    private static func reference(_ object: Object, _ state: State) -> EventValue {
        if let parent = object.parent {
            return .specifier(.application.identified(ContactsTerms.person, .text(parent)).identified(object.kind, .text(object.id)))
        }
        return .specifier(.application.identified(object.kind, .text(object.id)))
    }

    private static func answer(_ event: ScriptEvent, _ state: inout State) throws -> EventValue {
        switch "\(event.eventClass)\(event.eventID)" {
        case "coregetd": return try get(event, state)
        case "coresetd": return try set(event, &state)
        case "corecrel": return try make(event, &state)
        case "coredelo": return try delete(event, &state)
        case "coresave":
            state.unsaved = state.saveLeavesUnsaved
            if !state.saveLeavesUnsaved { state.committed = Snapshot(objects: state.objects, membership: state.membership) }
            return .missing
        case "aevtquit":
            state.quits += 1
            if event.parameter("savo") == .enumerated("no  ") {
                state.objects = state.committed.objects
                state.membership = state.committed.membership
                state.unsaved = false
            }
            return .missing
        case "az00az44": return try membership(event, &state, adding: true)
        case "az00az46": return try membership(event, &state, adding: false)
        default: throw EventFailure(number: -1708, message: nil)
        }
    }

    private enum Resolved {
        case application
        case one(Object)
        case many([Object])
        case value(EventValue)
        case values([EventValue])
    }

    private static func resolve(_ specifier: Specifier, _ state: State) throws -> Resolved {
        switch specifier {
        case .application:
            return .application
        case .element(let kind, let selector, let container):
            let owner = try resolve(container, state)
            var candidates: [Object]
            switch owner {
            case .application:
                candidates = state.objects.filter { $0.kind == kind && $0.parent == nil }
            case .one(let parent):
                if kind == ContactsTerms.group, parent.kind == ContactsTerms.person {
                    candidates = (state.membership[parent.id] ?? []).compactMap { id in state.objects.first { $0.id == id } }
                } else {
                    candidates = state.objects.filter { $0.parent == parent.id && $0.kind == kind }
                }
            default:
                throw noSuchObject
            }
            switch selector {
            case .all:
                return .many(candidates)
            case .identifier(let identifier):
                guard case .text(let id) = identifier, let found = candidates.first(where: { $0.id == id }) else {
                    throw noSuchObject
                }
                return .one(found)
            case .index, .name, .test:
                throw EventFailure(number: -1708, message: "this fake knows only ids and every")
            }
        case .property(let code, let container):
            if case .property = container { throw noSuchObject }
            if let number = state.refused[code] { throw EventFailure(number: number, message: nil) }
            let owner = try resolve(container, state)
            switch owner {
            case .application:
                guard code == ContactsTerms.unsaved.code else { throw noSuchObject }
                return .value(.boolean(state.unsaved))
            case .one(let object): return .value(object.values[code] ?? .missing)
            case .many(let objects): return .values(objects.map { $0.values[code] ?? .missing })
            default: throw noSuchObject
            }
        }
    }

    private static func get(_ event: ScriptEvent, _ state: State) throws -> EventValue {
        guard case .specifier(let target)? = event.directObject else { throw EventFailure(number: -1708, message: nil) }
        switch try resolve(target, state) {
        case .application: return .missing
        case .one(let object): return reference(object, state)
        case .many(let objects): return .list(objects.map { reference($0, state) })
        case .value(let value): return value
        case .values(let values): return .list(values)
        }
    }

    private static func set(_ event: ScriptEvent, _ state: inout State) throws -> EventValue {
        guard case .specifier(.property(let code, let container))? = event.directObject,
            let value = event.parameter("data")
        else { throw EventFailure(number: -1708, message: nil) }
        guard case .one(let object) = try resolve(container, state),
            let index = state.objects.firstIndex(where: { $0.id == object.id })
        else { throw noSuchObject }
        state.objects[index].values[code] = value
        state.unsaved = true
        return .missing
    }

    private static func make(_ event: ScriptEvent, _ state: inout State) throws -> EventValue {
        guard case .type(let kind)? = event.parameter("kocl"), case .insertion(_, let place)? = event.parameter("insh"),
            case .element(_, _, let container) = place, event.subject == .application
        else { throw EventFailure(number: -10000, message: "make needs the new class, a place and the application as subject") }
        guard case .one(let owner) = try resolve(container, state) else { throw noSuchObject }
        state.counter += 1
        var values: [Code: EventValue] = [:]
        if case .record(let fields)? = event.parameter("prdt") { for field in fields { values[field.key] = field.value } }
        let identifier = "E\(state.counter):ABMultiValue"
        values["ID  "] = .text(identifier)
        let object = Object(kind: kind, id: identifier, parent: owner.id, values: values)
        state.objects.append(object)
        state.unsaved = true
        return reference(object, state)
    }

    private static func delete(_ event: ScriptEvent, _ state: inout State) throws -> EventValue {
        guard case .specifier(let target)? = event.directObject, case .one(let object) = try resolve(target, state)
        else { throw EventFailure(number: -1708, message: nil) }
        state.objects.removeAll { $0.id == object.id }
        state.unsaved = true
        return .missing
    }

    private static func membership(_ event: ScriptEvent, _ state: inout State, adding: Bool) throws -> EventValue {
        guard case .specifier(let personTarget)? = event.directObject, case .one(let person) = try resolve(personTarget, state),
            case .specifier(let groupTarget)? = event.parameter(adding ? "az45" : "az47"),
            case .one(let group) = try resolve(groupTarget, state)
        else { throw EventFailure(number: -1708, message: nil) }
        var held = state.membership[person.id] ?? []
        if adding {
            if !held.contains(group.id) { held.append(group.id) }
        } else {
            held.removeAll { $0 == group.id }
        }
        state.membership[person.id] = held
        state.unsaved = true
        return reference(person, state)
    }
}

enum Invented {
    static let moment = Date(timeIntervalSince1970: 1_700_000_000)

    static func calendarDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day))!
    }

    static func book(_ connection: FakeContactsConnection) {
        connection.add(ContactsTerms.group, id: "G1:ABGroup", ["pnam": .text("Family")])
        connection.add(ContactsTerms.group, id: "G2:ABGroup", ["pnam": .text("Friends")])
        var values: [Code: EventValue] = [
            "pnam": .text("Ada Fictitious"), "az51": .boolean(false), "az38": .text("ACME Ltd"),
            "azf7": .text("Ada"), "azf8": .text("Fictitious"), "az37": .text("invented note"),
            "az11": .date(calendarDate(1990, 2, 3)), "az49": .text("BEGIN:VCARD"),
        ]
        for property in PersonProperty.allCases where values[ContactsTerms.term(property).code] == nil {
            values[ContactsTerms.term(property).code] = .missing
        }
        connection.add(ContactsTerms.person, id: "P1:ABPerson", values)
        connection.add(
            ContactsTerms.phone, id: "PH1:ABMultiValue", in: "P1:ABPerson",
            ["az18": .text("work"), "az17": .text("+1 555 0100")])
        connection.add(
            ContactsTerms.phone, id: "PH2:ABMultiValue", in: "P1:ABPerson",
            ["az18": .text("home"), "az17": .text("+1 555 0101")])
        connection.add(
            ContactsTerms.email, id: "EM1:ABMultiValue", in: "P1:ABPerson",
            ["az18": .missing, "az17": .text("ada@example.com")])
        connection.add(
            ContactsTerms.address, id: "AD1:ABMultiValue", in: "P1:ABPerson",
            [
                "az18": .text("home"), "az28": .text("1 Example Street"), "az29": .text("Invented City"),
                "az30": .missing, "az31": .text("Z1"), "az32": .text("Invented"), "az33": .text("gb"),
                "az65": .text("1 Example Street\nInvented City"),
            ])
        connection.add(
            ContactsTerms.instantMessage, id: "IM1:ABMultiValue", in: "P1:ABPerson",
            ["az18": .text("work"), "az81": .text("Skype"), "az83": .text("invented")])
        connection.add(
            ContactsTerms.socialProfile, id: "SP1:ABMultiValue", in: "P1:ABPerson",
            ["az81": .text("Twitter"), "az83": .text("invented"), "spid": .missing, "spur": .text("https://example.com/u")])
        connection.add(
            ContactsTerms.relatedName, id: "RN1:ABMultiValue", in: "P1:ABPerson",
            ["az18": .text("sister"), "az17": .text("Invented Sibling")])
        connection.add(
            ContactsTerms.customDate, id: "CD1:ABMultiValue", in: "P1:ABPerson",
            ["az18": .text("anniversary"), "az17": .date(calendarDate(2001, 4, 5))])
        connection.add(
            ContactsTerms.url, id: "UR1:ABMultiValue", in: "P1:ABPerson",
            ["az18": .text("homepage"), "az17": .text("https://example.com")])
        connection.join(person: "P1:ABPerson", group: "G2:ABGroup")
    }

    static func store(_ connection: FakeContactsConnection) -> EventPersonStore {
        EventPersonStore(connection: connection, eventTimeout: .seconds(1))
    }
}
