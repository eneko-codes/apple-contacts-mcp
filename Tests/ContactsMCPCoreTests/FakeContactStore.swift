import Foundation

@testable import ContactsMCPCore

final class FakeContactStore: ContactStore, @unchecked Sendable {
    var status: ContactsAuthorization = .authorized
    var contacts: [ContactRecord]
    var groupRecords: [GroupRecord]
    var containerRecords: [ContainerRecord]
    var membership: [String: Set<String>] = [:]
    var nesting: [String: Set<String>] = [:]
    var identifiersWithNote: Set<String> = []
    var images: [String: Data] = [:]
    var events: [ChangeEvent] = []
    var token = Data("token-1".utf8)
    var writes: [String] = []
    var accessRequests = 0
    var contactReadsFail = false
    private var counter = 0

    init(
        contacts: [ContactRecord] = [], groups: [GroupRecord] = [],
        containers: [ContainerRecord] = [ContainerRecord(identifier: "container-1", name: "Invented Account", type: "local", isDefault: true)]
    ) {
        self.contacts = contacts
        self.groupRecords = groups
        self.containerRecords = containers
    }

    func authorization() -> ContactsAuthorization { status }
    func requestAccess() async throws -> ContactsAuthorization {
        accessRequests += 1
        return status
    }
    func defaults() -> ContactsDefaults { ContactsDefaults(sortOrder: "givenName", countryCode: "us") }
    func currentHistoryToken() -> Data? { token }
    func defaultContainerIdentifier() -> String? { containerRecords.first { $0.isDefault }?.identifier }

    func containers(_ filter: ContainerFilter) throws -> [ContainerRecord] {
        switch filter {
        case .all: containerRecords
        case .identifiers(let identifiers): containerRecords.filter { identifiers.contains($0.identifier) }
        case .ofContact, .ofGroup: containerRecords
        }
    }

    func groups(_ filter: GroupFilter) throws -> [GroupRecord] {
        switch filter {
        case .all: groupRecords
        case .identifiers(let identifiers): groupRecords.filter { identifiers.contains($0.identifier) }
        case .container(let identifier): groupRecords.filter { $0.containerIdentifier == identifier }
        case .subgroups(let parent): groupRecords.filter { nesting[parent]?.contains($0.identifier) == true }
        }
    }

    func contacts(_ filter: ContactFilter, unifyResults: Bool, sortOrder: ContactSortOrder) throws -> [ContactRecord] {
        let matching: [ContactRecord]
        switch filter {
        case .all: matching = contacts
        case .name(let name): matching = contacts.filter { ($0.fullName ?? "").localizedCaseInsensitiveContains(name) }
        case .emailAddress(let address): matching = contacts.filter { $0.emailAddresses.contains { $0.value == address } }
        case .phoneNumber(let number): matching = contacts.filter { $0.phoneNumbers.contains { $0.value == number } }
        case .identifiers(let identifiers): matching = contacts.filter { identifiers.contains($0.identifier) }
        case .group(let identifier): matching = contacts.filter { membership[identifier]?.contains($0.identifier) == true }
        case .container: matching = contacts
        }
        return matching.sorted { ($0.givenName, $0.identifier) < ($1.givenName, $1.identifier) }
    }

    func contact(identifier: String, unified: Bool) throws -> ContactRecord {
        if contactReadsFail { throw ToolError.timedOut(seconds: 1, wrote: false) }
        guard let found = contacts.first(where: { $0.identifier == identifier }) else {
            throw ToolError.contactNotFound(identifier)
        }
        return found
    }

    func meContact() throws -> ContactRecord? { contacts.first { $0.identifier == "me" } }

    func image(identifier: String, thumbnail: Bool) throws -> Data? {
        _ = try contact(identifier: identifier, unified: true)
        return images[identifier]
    }

    func vCard(identifiers: [String]) throws -> String {
        try identifiers.map { "BEGIN:VCARD\nFN:\(try contact(identifier: $0, unified: true).fullName ?? "")\nEND:VCARD" }
            .joined(separator: "\n")
    }

    func importVCard(_ text: String, containerIdentifier: String?, transactionAuthor: String?) throws -> VCardImport {
        var added: [ContactRecord] = []
        var withoutNote: [String] = []
        var unread: [Int] = []
        let cards = VCardReport.cards(in: text)
        for (index, card) in cards.enumerated() {
            let lines = card.split(whereSeparator: \.isNewline).map(String.init)
            guard lines.last?.uppercased() == "END:VCARD",
                let name = lines.first(where: { $0.hasPrefix("FN:") }).map({ String($0.dropFirst(3)) })
            else {
                unread.append(index + 1)
                continue
            }
            counter += 1
            var record = ContactRecord(identifier: "imported-\(counter)")
            record.fullName = name
            record.givenName = name
            contacts.append(record)
            added.append(record)
            if lines.contains(where: { $0.hasPrefix("NOTE:") }) { withoutNote.append("\(record.identifier) (\(name))") }
        }
        guard !added.isEmpty else { throw ToolError.badArgument(name: "vCard", reason: "it holds no card Contacts can read") }
        writes.append("import")
        return VCardImport(contacts: added, withoutTheirNote: withoutNote, unreadCards: unread, cardsInText: cards.count)
    }

    func changeHistory(_ request: ChangeHistoryRequest, upTo count: Int) throws -> ChangeHistory {
        ChangeHistory(events: Array(events.prefix(count)), moreExist: events.count > count, currentHistoryToken: token)
    }

    private func merged<Value: Sendable & Equatable>(
        _ items: [LabeledValue<Value>], _ existing: [LabeledValue<Value>], name: String
    ) throws -> [LabeledValue<Value>] {
        let entries = try ListEdits.resolve(items, existing: existing.map { (identifier: $0.identifier ?? "", label: $0.label) }, name: name)
        return entries.map { entry in
            counter += 1
            return LabeledValue(identifier: entry.identifier ?? "new-\(counter)", label: entry.label, value: entry.value)
        }
    }

    private func apply(_ edit: ContactEdit, to record: inout ContactRecord) throws {
        if let value = edit.contactType { record.contactType = value }
        if let value = edit.namePrefix { record.namePrefix = value }
        if let value = edit.givenName { record.givenName = value }
        if let value = edit.middleName { record.middleName = value }
        if let value = edit.familyName { record.familyName = value }
        if let value = edit.previousFamilyName { record.previousFamilyName = value }
        if let value = edit.nameSuffix { record.nameSuffix = value }
        if let value = edit.nickname { record.nickname = value }
        if let value = edit.organizationName { record.organizationName = value }
        if let value = edit.departmentName { record.departmentName = value }
        if let value = edit.jobTitle { record.jobTitle = value }
        if let value = edit.phoneticGivenName { record.phoneticGivenName = value }
        if let value = edit.phoneticMiddleName { record.phoneticMiddleName = value }
        if let value = edit.phoneticFamilyName { record.phoneticFamilyName = value }
        if let value = edit.phoneticOrganizationName { record.phoneticOrganizationName = value }
        if let value = edit.phoneNumbers { record.phoneNumbers = try merged(value, record.phoneNumbers, name: "phoneNumbers") }
        if let value = edit.emailAddresses { record.emailAddresses = try merged(value, record.emailAddresses, name: "emailAddresses") }
        if let value = edit.urlAddresses { record.urlAddresses = try merged(value, record.urlAddresses, name: "urlAddresses") }
        if let value = edit.contactRelations { record.contactRelations = try merged(value, record.contactRelations, name: "contactRelations") }
        if let value = edit.postalAddresses { record.postalAddresses = try merged(value, record.postalAddresses, name: "postalAddresses") }
        if let value = edit.socialProfiles { record.socialProfiles = try merged(value, record.socialProfiles, name: "socialProfiles") }
        if let value = edit.instantMessageAddresses { record.instantMessageAddresses = try merged(value, record.instantMessageAddresses, name: "instantMessageAddresses") }
        if let value = edit.dates { record.dates = try merged(value, record.dates, name: "dates") }
        switch edit.birthday {
        case .unchanged: break
        case .cleared: record.birthday = nil
        case .set(let value): record.birthday = value
        }
        switch edit.nonGregorianBirthday {
        case .unchanged: break
        case .cleared: record.nonGregorianBirthday = nil
        case .set(let value): record.nonGregorianBirthday = value
        }
        record.fullName = [record.givenName, record.familyName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    func createContact(_ edit: ContactEdit, containerIdentifier: String?, transactionAuthor: String?) throws -> ContactRecord {
        if let containerIdentifier, !containerRecords.contains(where: { $0.identifier == containerIdentifier }) {
            throw ToolError.containerNotFound(containerIdentifier)
        }
        counter += 1
        var record = ContactRecord(identifier: "created-\(counter)")
        try apply(edit, to: &record)
        writes.append("create")
        contacts.append(record)
        return record
    }

    func updateContact(identifier: String, _ edit: ContactEdit, transactionAuthor: String?) throws -> ContactRecord {
        guard let index = contacts.firstIndex(where: { $0.identifier == identifier }) else {
            throw ToolError.contactNotFound(identifier)
        }
        if identifiersWithNote.contains(identifier) { throw ToolError.contactHasNote(detail: "NSCocoaErrorDomain 134092", use: "") }
        var updated = contacts[index]
        try apply(edit, to: &updated)
        writes.append("update")
        contacts[index] = updated
        return updated
    }

    func deleteContact(identifier: String, transactionAuthor: String?) throws -> ContactRecord {
        let record = try contact(identifier: identifier, unified: false)
        writes.append("delete")
        contacts.removeAll { $0.identifier == identifier }
        return record
    }

    func createGroup(name: String, containerIdentifier: String?, transactionAuthor: String?) throws -> GroupRecord {
        writes.append("createGroup")
        counter += 1
        let group = GroupRecord(identifier: "group-new-\(counter)", name: name, containerIdentifier: containerIdentifier ?? defaultContainerIdentifier())
        groupRecords.append(group)
        return group
    }

    private func groupIndex(_ identifier: String) throws -> Int {
        guard let index = groupRecords.firstIndex(where: { $0.identifier == identifier }) else {
            throw ToolError.groupNotFound(identifier)
        }
        return index
    }

    func updateGroup(identifier: String, name: String, transactionAuthor: String?) throws -> GroupRecord {
        let index = try groupIndex(identifier)
        groupRecords[index].name = name
        return groupRecords[index]
    }

    func deleteGroup(identifier: String, transactionAuthor: String?) throws -> GroupRecord {
        let index = try groupIndex(identifier)
        writes.append("deleteGroup")
        return groupRecords.remove(at: index)
    }

    func addMember(contactIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {
        _ = try contact(identifier: contactIdentifier, unified: false)
        _ = try groupIndex(groupIdentifier)
        if identifiersWithNote.contains(contactIdentifier) { throw ToolError.contactHasNote(detail: "NSCocoaErrorDomain 134092", use: "") }
        writes.append("addMember")
        membership[groupIdentifier, default: []].insert(contactIdentifier)
    }

    func addSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {
        _ = try groupIndex(subgroupIdentifier)
        _ = try groupIndex(groupIdentifier)
        nesting[groupIdentifier, default: []].insert(subgroupIdentifier)
    }

    func removeSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {
        _ = try groupIndex(subgroupIdentifier)
        _ = try groupIndex(groupIdentifier)
        nesting[groupIdentifier]?.remove(subgroupIdentifier)
    }
}

final class FakePersonStore: PersonStore, @unchecked Sendable {
    var availabilityValue: ContactsAppAvailability = .ready
    var unsaved = false
    var failReadsAfterWrite = false
    var people: [String: PersonRecord] = [:]
    var log: [String] = []
    var knownGroups: [PersonGroup] = []
    var reads = 0
    private var counter = 0

    func availability() -> ContactsAppAvailability { availabilityValue }
    func hasUnsavedChanges() async -> Bool? { availabilityValue == .ready ? unsaved : nil }

    func head(id: String) async throws -> PersonHead {
        guard let person = people[id] else { throw ToolError.personNotFound(id) }
        return person.head
    }

    func group(id: String) async throws -> PersonGroup {
        guard let group = knownGroups.first(where: { $0.id == id }) else { throw ToolError.groupNotFound(id) }
        return group
    }

    func read(id: String, includeVCard: Bool) async throws -> PersonRecord {
        reads += 1
        if failReadsAfterWrite, !log.isEmpty { throw ToolError.timedOut(seconds: 60, wrote: false) }
        guard let person = people[id] else { throw ToolError.personNotFound(id) }
        return person
    }

    private func person(_ id: String) throws -> PersonRecord {
        guard let person = people[id] else { throw ToolError.personNotFound(id) }
        return person
    }

    func setProperties(id: String, _ changes: PersonChanges) async throws {
        var record = try person(id)
        log.append("set \(changes.names.joined(separator: ","))")
        for (property, text) in changes.texts { record.values[property] = text }
        switch changes.birthDate {
        case .unchanged: break
        case .cleared: record.birthDate = nil
        case .set(let date): record.birthDate = "\(date.year!)-\(date.month!)-\(date.day!)"
        }
        people[id] = record
    }

    func makeElement(id: String, kind: PersonElementKind, fields: [PersonElementField: String], date: DateComponents?) async throws -> String {
        var record = try person(id)
        counter += 1
        let identifier = "element-\(counter)"
        var stored = fields
        if let date { stored[.date] = "\(date.year!)-\(date.month!)-\(date.day!)" }
        record.elements.append(PersonElement(kind: kind, id: identifier, fields: stored))
        log.append("make \(kind.rawValue)")
        people[id] = record
        return identifier
    }

    func updateElement(
        id: String, kind: PersonElementKind, elementID: String, fields: [PersonElementField: String], date: DateComponents?
    ) async throws {
        var record = try person(id)
        guard let index = record.elements.firstIndex(where: { $0.kind == kind && $0.id == elementID }) else {
            throw ToolError.elementNotFound(elementID)
        }
        log.append("update \(kind.rawValue) \(elementID)")
        for (field, text) in fields { record.elements[index].fields[field] = text }
        if let date { record.elements[index].fields[.date] = "\(date.year!)-\(date.month!)-\(date.day!)" }
        people[id] = record
    }

    func deleteElement(id: String, kind: PersonElementKind, elementID: String) async throws {
        var record = try person(id)
        guard record.elements.contains(where: { $0.kind == kind && $0.id == elementID }) else {
            throw ToolError.elementNotFound(elementID)
        }
        log.append("delete \(kind.rawValue) \(elementID)")
        record.elements.removeAll { $0.kind == kind && $0.id == elementID }
        people[id] = record
    }

    func addToGroup(id: String, groupID: String) async throws {
        var record = try person(id)
        guard let group = knownGroups.first(where: { $0.id == groupID }) else { throw ToolError.groupNotFound(groupID) }
        log.append("add \(groupID)")
        if !record.groups.contains(group) { record.groups.append(group) }
        people[id] = record
    }

    func removeFromGroup(id: String, groupID: String) async throws {
        var record = try person(id)
        guard knownGroups.contains(where: { $0.id == groupID }) else { throw ToolError.groupNotFound(groupID) }
        log.append("remove \(groupID)")
        record.groups.removeAll { $0.id == groupID }
        people[id] = record
    }
}

struct ToolResult: Sendable {
    var text: String
    var isError: Bool
    var content: [ToolOutput.Block] = []
    var objects: [TouchedObject] = []
    var failure: String?

    var json: [String: Any] {
        let start = text.hasPrefix("{") ? text.startIndex : (text.range(of: "\n\n{")?.lowerBound).map { text.index($0, offsetBy: 2) }
        guard let start, let data = String(text[start...]).data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    var notices: String {
        guard !text.hasPrefix("{"), let end = text.range(of: "\n\n") else { return "" }
        return String(text[..<end.lowerBound])
    }

    var body: String {
        guard !notices.isEmpty else { return text }
        return String(text.dropFirst(notices.count + 2))
    }
}

func call(
    _ name: String, _ arguments: [String: Value] = [:], store: FakeContactStore = FakeContactStore(),
    person: FakePersonStore = FakePersonStore(), timeout: Duration = Configuration.callTimeout
) async -> ToolResult {
    let tools = ContactTools(
        store: store, person: person, imageReader: { _, _ in Data("image".utf8) }, timeout: timeout)
    let result = await tools.handle(.init(name: name, arguments: arguments))
    return ToolResult(
        text: result.text, isError: result.isError, content: result.content, objects: result.objects,
        failure: result.failure)
}

final class Gate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    func hold() { semaphore.wait() }
    func release() { semaphore.signal() }
}

enum Fixtures {
    static func contact(_ identifier: String, given: String, family: String = "Fictitious", note: Bool = false) -> ContactRecord {
        var record = ContactRecord(identifier: identifier)
        record.givenName = given
        record.familyName = family
        record.fullName = "\(given) \(family)"
        record.phoneNumbers = [LabeledValue(identifier: "phone-\(identifier)", label: "_$!<Mobile>!$_", value: "+1 555 0100")]
        record.emailAddresses = [LabeledValue(identifier: "mail-\(identifier)", label: nil, value: "\(given.lowercased())@example.com")]
        return record
    }

    static let group = GroupRecord(identifier: "group-a", name: "Family", containerIdentifier: "container-1")
    static let sameNameGroup = GroupRecord(identifier: "group-b", name: "Family", containerIdentifier: "container-2")
}
