import Foundation

public struct EventPersonStore: PersonStore {
    let session: ContactsSession

    public init(
        connection: any ContactsConnection = SystemContactsConnection(),
        eventTimeout: Duration = Configuration.eventTimeout
    ) {
        session = ContactsSession(connection: connection, eventTimeout: eventTimeout)
    }

    public func availability() -> ContactsAppAvailability {
        session.connection.availability()
    }

    @discardableResult
    func perform<Result>(writes: Bool, _ body: () async throws -> Result) async throws -> Result {
        let state = availability()
        guard !state.blocksCalls else { throw ToolError.notAvailable(state) }
        do {
            return try await body()
        } catch let failure as EventFailure {
            let now = availability()
            if now.blocksCalls { throw ToolError.notAvailable(now) }
            throw session.failure(failure, writes: writes)
        }
    }

    public func hasUnsavedChanges() async -> Bool? {
        guard availability() == .ready else { return nil }
        return try? await isUnsaved()
    }

    func isUnsaved() async throws -> Bool {
        let reply = try await session.read(ContactsTerms.unsaved, of: .application)
        return try Reading(ContactsTerms.unsaved).boolean(reply)
    }

    func requireNothingUnsaved() async throws {
        if try await isUnsaved() { throw ToolError.contactsAppUnsaved }
    }

    func text(_ term: PropertyTerm, of target: Specifier) async throws -> String {
        try Reading(term).text(try await session.read(term, of: target))
    }

    func exists(_ target: Specifier, byReading term: PropertyTerm) async throws -> Bool {
        do {
            _ = try await session.get(target.property(term.code))
            return true
        } catch let failure as EventFailure where failure.isLookupMiss {
            return false
        }
    }

    func locatePerson(_ id: String) async throws -> Specifier {
        let target = Specifier.application.identified(ContactsTerms.person, .text(id))
        guard try await exists(target, byReading: ContactsTerms.entryID) else { throw ToolError.personNotFound(id) }
        return target
    }

    func locateElement(_ kind: PersonElementKind, _ elementID: String, of person: Specifier) async throws -> Specifier {
        let target = person.identified(ContactsTerms.elementClass(kind), .text(elementID))
        guard try await exists(target, byReading: ContactsTerms.entryID) else {
            throw ToolError.elementNotFound(elementID)
        }
        return target
    }

    func locateGroup(_ id: String) async throws -> Specifier {
        let target = Specifier.application.identified(ContactsTerms.group, .text(id))
        guard try await exists(target, byReading: ContactsTerms.groupName) else { throw ToolError.groupNotFound(id) }
        return target
    }

    public func head(id: String) async throws -> PersonHead {
        try await perform(writes: false) {
            try await requireNothingUnsaved()
            let target = try await locatePerson(id)
            return try await head(of: target)
        }
    }

    func head(of target: Specifier) async throws -> PersonHead {
        let identifier = try await text(ContactsTerms.entryID, of: target)
        guard !identifier.isEmpty else { throw ToolError.emptyIdentifier(what: "id of a person") }
        let name = try await text(ContactsTerms.personName, of: target)
        let organization = try await text(ContactsTerms.term(.organization), of: target)
        return PersonHead(id: identifier, name: PersonHead.displayName(name: name, organization: organization))
    }

    public func group(id: String) async throws -> PersonGroup {
        try await perform(writes: false) {
            let target = try await locateGroup(id)
            return PersonGroup(id: try await text(ContactsTerms.entryID, of: target), name: try await text(ContactsTerms.groupName, of: target))
        }
    }

    static func isoDate(_ moment: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: moment)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func shown(_ value: EventValue, _ term: PropertyTerm) throws -> String {
        let reading = Reading(term)
        if case .date = term.kind { return try reading.optionalDate(value).map { Self.isoDate($0) } ?? "" }
        return try reading.text(value)
    }

    public func read(id: String, includeVCard: Bool) async throws -> PersonRecord {
        try await perform(writes: false) {
            try await requireNothingUnsaved()
            let target = try await locatePerson(id)
            return try await record(of: target, includeVCard: includeVCard)
        }
    }

    func record(of target: Specifier, includeVCard: Bool) async throws -> PersonRecord {
        let identifier = try await text(ContactsTerms.entryID, of: target)
        guard !identifier.isEmpty else { throw ToolError.emptyIdentifier(what: "id of a person") }
        let company = try Reading(ContactsTerms.personCompany).boolean(
            try await session.read(ContactsTerms.personCompany, of: target))
        var values: [PersonProperty: String] = [:]
        for property in PersonProperty.allCases {
            values[property] = try await text(ContactsTerms.term(property), of: target)
        }
        let birth = try Reading(ContactsTerms.personBirthDate).optionalDate(
            try await session.read(ContactsTerms.personBirthDate, of: target))
        let vcard = includeVCard ? try await text(ContactsTerms.personVCard, of: target) : ""
        var record = PersonRecord(
            id: identifier, values: values, company: company, birthDate: birth.map { Self.isoDate($0) },
            vcard: vcard.isEmpty ? nil : vcard)
        for kind in PersonElementKind.allCases {
            let reply = try await listing(target.every(ContactsTerms.elementClass(kind)))
            for element in try session.specifiers(of: reply) {
                let elementID = try await text(ContactsTerms.entryID, of: element)
                guard !elementID.isEmpty else { throw ToolError.emptyIdentifier(what: "id of a \(kind.dictionaryName)") }
                var fields: [PersonElementField: String] = [:]
                for field in kind.readableFields {
                    let term = ContactsTerms.term(field, of: kind)
                    fields[field] = try shown(try await session.read(term, of: element), term)
                }
                record.elements.append(PersonElement(kind: kind, id: elementID, fields: fields))
            }
        }
        let reply = try await listing(target.every(ContactsTerms.group))
        for group in try session.specifiers(of: reply) {
            record.groups.append(
                PersonGroup(
                    id: try await text(ContactsTerms.entryID, of: group),
                    name: try await text(ContactsTerms.groupName, of: group)))
        }
        return record
    }

    func listing(_ elements: Specifier) async throws -> EventValue {
        do {
            return try await session.get(elements)
        } catch let failure as EventFailure where failure.isLookupMiss {
            return .missing
        }
    }

    func discard() async {
        _ = try? await session.send(ContactsTerms.Commands.quit.event([("saving", .enumerated(ContactsTerms.savingNo))]))
    }

    @discardableResult
    func committing<Result>(_ changes: () async throws -> Result) async throws -> Result {
        do {
            let result = try await changes()
            try await session.send(ContactsTerms.Commands.save.event())
            if try await isUnsaved() { throw ToolError.contactsAppSaveFailed }
            return result
        } catch {
            await discard()
            throw error
        }
    }

    static func date(_ components: DateComponents, calendar: Calendar = .current) -> Date? {
        var midnight = DateComponents(year: components.year ?? 1, month: components.month ?? 1, day: components.day ?? 1)
        midnight.hour = 0
        midnight.minute = 0
        midnight.second = 0
        return calendar.date(from: midnight)
    }

    func dateValue(_ components: DateComponents) throws -> EventValue {
        guard let moment = Self.date(components) else {
            throw ToolError.badArgument(name: "date", reason: "it is not a day that exists")
        }
        return .date(moment)
    }

    public func setProperties(id: String, _ changes: PersonChanges) async throws {
        var picture: EventValue?
        switch changes.image {
        case .unchanged: break
        case .cleared: picture = .missing
        case .set(let data): picture = .data(ContactsTerms.tiffPicture, try ContactPhoto.tiff(from: data))
        }
        var birth: EventValue?
        switch changes.birthDate {
        case .unchanged: break
        case .cleared: birth = .missing
        case .set(let components): birth = try dateValue(components)
        }
        try await perform(writes: true) {
            try await requireNothingUnsaved()
            let target = try await locatePerson(id)
            try await committing {
                for property in PersonProperty.writable {
                    guard let text = changes.texts[property] else { continue }
                    try await session.set(ContactsTerms.term(property), of: target, to: .text(text))
                }
                if let birth { try await session.set(ContactsTerms.personBirthDate, of: target, to: birth) }
                if let picture { try await session.set(ContactsTerms.personImage, of: target, to: picture) }
            }
        }
    }

    func properties(_ fields: [PersonElementField: String], kind: PersonElementKind, date: DateComponents?) throws -> [RecordField] {
        var entries: [RecordField] = []
        for field in kind.writableFields {
            let term = ContactsTerms.term(field, of: kind)
            if field == .date {
                if let date { entries.append(RecordField(term.code, try dateValue(date))) }
            } else if field == .serviceType {
                if let type = fields[field], let code = ContactsTerms.code(ofInstantMessageService: type) {
                    entries.append(RecordField(term.code, .enumerated(code)))
                }
            } else if let value = fields[field] {
                entries.append(RecordField(term.code, .text(value)))
            }
        }
        return entries
    }

    public func makeElement(
        id: String, kind: PersonElementKind, fields: [PersonElementField: String], date: DateComponents?
    ) async throws -> String {
        let entries = try properties(fields, kind: kind, date: date)
        let element = ContactsTerms.elementClass(kind)
        return try await perform(writes: true) {
            try await requireNothingUnsaved()
            let target = try await locatePerson(id)
            return try await committing {
                let reply = try await session.send(
                    ContactsTerms.Commands.make.event(
                        [
                            ("new", .type(element)),
                            ("at", .insertion(position: ContactsTerms.endOfContainer, of: target.every(element))),
                            ("with properties", .record(entries)),
                        ], subject: .application))
                guard case .specifier(let made) = reply else {
                    throw ToolError.madeWithoutIdentifier(what: kind.dictionaryName)
                }
                let identifier = try await text(ContactsTerms.entryID, of: made)
                guard !identifier.isEmpty else { throw ToolError.madeWithoutIdentifier(what: kind.dictionaryName) }
                return identifier
            }
        }
    }

    public func updateElement(
        id: String, kind: PersonElementKind, elementID: String, fields: [PersonElementField: String],
        date: DateComponents?
    ) async throws {
        let entries = try properties(fields, kind: kind, date: date)
        try await perform(writes: true) {
            try await requireNothingUnsaved()
            let person = try await locatePerson(id)
            let element = try await locateElement(kind, elementID, of: person)
            try await committing {
                for entry in entries {
                    try await session.send(
                        ContactsTerms.Commands.set.event(
                            direct: .specifier(element.property(entry.key)), [("to", entry.value)]))
                }
            }
        }
    }

    public func deleteElement(id: String, kind: PersonElementKind, elementID: String) async throws {
        try await perform(writes: true) {
            try await requireNothingUnsaved()
            let person = try await locatePerson(id)
            let element = try await locateElement(kind, elementID, of: person)
            try await committing {
                try await session.send(ContactsTerms.Commands.delete.event(direct: .specifier(element)))
            }
        }
    }

    public func addToGroup(id: String, groupID: String) async throws {
        try await perform(writes: true) {
            try await requireNothingUnsaved()
            let person = try await locatePerson(id)
            let group = try await locateGroup(groupID)
            try await committing {
                try await session.send(
                    ContactsTerms.Commands.add.event(direct: .specifier(person), [("to", .specifier(group))]))
            }
        }
    }

    public func removeFromGroup(id: String, groupID: String) async throws {
        try await perform(writes: true) {
            try await requireNothingUnsaved()
            let person = try await locatePerson(id)
            let group = try await locateGroup(groupID)
            try await committing {
                try await session.send(
                    ContactsTerms.Commands.remove.event(direct: .specifier(person), [("from", .specifier(group))]))
            }
        }
    }
}
