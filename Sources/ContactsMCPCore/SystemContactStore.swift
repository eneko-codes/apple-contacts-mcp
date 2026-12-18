import Contacts
import ContactsChangeHistory
import Foundation

public struct SystemContactStore: ContactStore {

    nonisolated(unsafe) static let shared = CNContactStore()

    public init() {}

    public func authorization() -> ContactsAuthorization {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: .authorized
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }

    public func requestAccess() async throws -> ContactsAuthorization {
        _ = try? await Self.shared.requestAccess(for: .contacts)
        return authorization()
    }

    public func defaults() -> ContactsDefaults {
        let defaults = CNContactsUserDefaults.shared()
        return ContactsDefaults(sortOrder: Self.name(of: defaults.sortOrder), countryCode: defaults.countryCode)
    }

    public func currentHistoryToken() -> Data? { Self.shared.currentHistoryToken }

    public func defaultContainerIdentifier() -> String? { Self.shared.defaultContainerIdentifier() }

    static func name(of order: CNContactSortOrder) -> String {
        switch order {
        case .none: "none"
        case .userDefault: "userDefault"
        case .givenName: "givenName"
        case .familyName: "familyName"
        @unknown default: "unknown"
        }
    }

    static func order(of sortOrder: ContactSortOrder) -> CNContactSortOrder {
        switch sortOrder {
        case .none: .none
        case .userDefault: .userDefault
        case .givenName: .givenName
        case .familyName: .familyName
        }
    }

    private static var summaryKeys: [CNKeyDescriptor] {
        [
            CNContactIdentifierKey, CNContactTypeKey, CNContactGivenNameKey, CNContactMiddleNameKey,
            CNContactFamilyNameKey, CNContactNicknameKey, CNContactOrganizationNameKey, CNContactJobTitleKey,
            CNContactPhoneNumbersKey, CNContactEmailAddressesKey,
        ].map { $0 as CNKeyDescriptor }
            + [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
    }

    private static var detailKeys: [CNKeyDescriptor] {
        summaryKeys + [
            CNContactNamePrefixKey, CNContactNameSuffixKey, CNContactPreviousFamilyNameKey,
            CNContactDepartmentNameKey, CNContactPhoneticGivenNameKey, CNContactPhoneticMiddleNameKey,
            CNContactPhoneticFamilyNameKey, CNContactPhoneticOrganizationNameKey, CNContactUrlAddressesKey,
            CNContactPostalAddressesKey, CNContactSocialProfilesKey, CNContactInstantMessageAddressesKey,
            CNContactRelationsKey, CNContactBirthdayKey, CNContactNonGregorianBirthdayKey, CNContactDatesKey,
            CNContactImageDataAvailableKey, CNContactThumbnailImageDataKey,
        ].map { $0 as CNKeyDescriptor }
    }

    private static var mutationKeys: [CNKeyDescriptor] {
        detailKeys + [CNContactImageDataKey as CNKeyDescriptor]
    }

    static func failure(_ error: any Error) -> ToolError {
        if let known = error as? ToolError { return known }
        if let contacts = error as? CNError, contacts.code == .recordDoesNotExist {
            return .storeFailure("the record does not exist (CNErrorDomain \(contacts.errorCode))")
        }
        let bridged = error as NSError
        if bridged.domain == NSCocoaErrorDomain, bridged.code == 134092 {
            return .contactHasNote(detail: "NSCocoaErrorDomain 134092", use: "")
        }
        return .storeFailure("\(bridged.domain) \(bridged.code): \(bridged.localizedDescription)")
    }

    private static func isMissing(_ error: any Error) -> Bool {
        (error as? CNError)?.code == .recordDoesNotExist
    }

    public func containers(_ filter: ContainerFilter) throws -> [ContainerRecord] {
        let predicate: NSPredicate? =
            switch filter {
            case .all: nil
            case .identifiers(let identifiers): CNContainer.predicateForContainers(withIdentifiers: identifiers)
            case .ofContact(let identifier): CNContainer.predicateForContainerOfContact(withIdentifier: identifier)
            case .ofGroup(let identifier): CNContainer.predicateForContainerOfGroup(withIdentifier: identifier)
            }
        let defaultIdentifier = Self.shared.defaultContainerIdentifier()
        do {
            return try Self.shared.containers(matching: predicate).map {
                ContainerRecord(
                    identifier: $0.identifier, name: $0.name, type: Self.name(of: $0.type),
                    isDefault: $0.identifier == defaultIdentifier)
            }
        } catch {
            throw Self.failure(error)
        }
    }

    static func name(of type: CNContainerType) -> String {
        switch type {
        case .unassigned: "unassigned"
        case .local: "local"
        case .exchange: "exchange"
        case .cardDAV: "cardDAV"
        @unknown default: "unknown"
        }
    }

    public func groups(_ filter: GroupFilter) throws -> [GroupRecord] {
        do {
            switch filter {
            case .all:
                return try Self.shared.containers(matching: nil).flatMap { container in
                    try Self.shared.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: container.identifier))
                        .map {
                            GroupRecord(
                                identifier: $0.identifier, name: $0.name, containerIdentifier: container.identifier,
                                containerName: container.name)
                        }
                }
            case .container(let identifier):
                let name = try Self.shared.containers(matching: CNContainer.predicateForContainers(withIdentifiers: [identifier])).first?.name
                return try Self.shared.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: identifier))
                    .map { GroupRecord(identifier: $0.identifier, name: $0.name, containerIdentifier: identifier, containerName: name) }
            case .identifiers(let identifiers):
                return try Self.shared.groups(matching: CNGroup.predicateForGroups(withIdentifiers: identifiers))
                    .map(Self.record)
            case .subgroups(let parent):
                return try Self.shared.groups(matching: CNGroup.predicateForSubgroupsInGroup(withIdentifier: parent))
                    .map(Self.record)
            }
        } catch {
            throw Self.failure(error)
        }
    }

    private static func record(_ group: CNGroup) throws -> GroupRecord {
        let container: CNContainer?
        do {
            container = try shared.containers(matching: CNContainer.predicateForContainerOfGroup(withIdentifier: group.identifier)).first
        } catch {
            throw failure(error)
        }
        return GroupRecord(
            identifier: group.identifier, name: group.name, containerIdentifier: container?.identifier,
            containerName: container?.name)
    }

    private func group(_ identifier: String) throws -> CNGroup {
        let found: [CNGroup]
        do {
            found = try Self.shared.groups(matching: CNGroup.predicateForGroups(withIdentifiers: [identifier]))
        } catch {
            throw Self.failure(error)
        }
        guard let group = found.first else { throw ToolError.groupNotFound(identifier) }
        return group
    }

    private func requireContainer(_ identifier: String?) throws {
        guard let identifier else { return }
        guard try !containers(.identifiers([identifier])).isEmpty else { throw ToolError.containerNotFound(identifier) }
    }

    private func fetch(_ filter: ContactFilter, keys: [CNKeyDescriptor], unify: Bool, sortOrder: CNContactSortOrder = .none)
        throws -> [CNContact]
    {
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.unifyResults = unify
        request.sortOrder = sortOrder
        request.predicate =
            switch filter {
            case .all: nil
            case .name(let name): CNContact.predicateForContacts(matchingName: name)
            case .emailAddress(let address): CNContact.predicateForContacts(matchingEmailAddress: address)
            case .phoneNumber(let number): CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: number))
            case .identifiers(let identifiers): CNContact.predicateForContacts(withIdentifiers: identifiers)
            case .group(let identifier): CNContact.predicateForContactsInGroup(withIdentifier: identifier)
            case .container(let identifier): CNContact.predicateForContactsInContainer(withIdentifier: identifier)
            }
        var found: [CNContact] = []
        do {
            try Self.shared.enumerateContacts(with: request) { contact, stop in
                if Task.isCancelled {
                    stop.pointee = true
                    return
                }
                found.append(contact)
            }
        } catch {
            throw Self.failure(error)
        }
        try Task.checkCancellation()
        return found
    }

    public func contacts(_ filter: ContactFilter, unifyResults: Bool, sortOrder: ContactSortOrder) throws -> [ContactRecord] {
        var found = try fetch(filter, keys: Self.summaryKeys, unify: unifyResults, sortOrder: Self.order(of: sortOrder))
        let comparator = CNContact.comparator(forNameSortOrder: Self.order(of: sortOrder))
        found.sort { left, right in
            let order = sortOrder == .none ? ComparisonResult.orderedSame : comparator(left, right)
            return order == .orderedSame ? left.identifier < right.identifier : order == .orderedAscending
        }
        return found.map(Self.summary)
    }

    private func stored(_ identifier: String, keys: [CNKeyDescriptor]) throws -> CNContact {
        guard let contact = try fetch(.identifiers([identifier]), keys: keys, unify: false).first else {
            throw ToolError.contactNotFound(identifier)
        }
        return contact
    }

    public func contact(identifier: String, unified: Bool) throws -> ContactRecord {
        if !unified { return Self.detail(try stored(identifier, keys: Self.detailKeys)) }
        do {
            return Self.detail(try Self.shared.unifiedContact(withIdentifier: identifier, keysToFetch: Self.detailKeys))
        } catch where Self.isMissing(error) {
            throw ToolError.contactNotFound(identifier)
        } catch {
            throw Self.failure(error)
        }
    }

    public func meContact() throws -> ContactRecord? {
        do {
            return Self.detail(try Self.shared.unifiedMeContactWithKeys(toFetch: Self.detailKeys))
        } catch where Self.isMissing(error) {
            return nil
        } catch {
            throw Self.failure(error)
        }
    }

    public func image(identifier: String, thumbnail: Bool) throws -> Data? {
        let key = thumbnail ? CNContactThumbnailImageDataKey : CNContactImageDataKey
        do {
            let contact = try Self.shared.unifiedContact(withIdentifier: identifier, keysToFetch: [key as CNKeyDescriptor])
            return thumbnail ? contact.thumbnailImageData : contact.imageData
        } catch where Self.isMissing(error) {
            throw ToolError.contactNotFound(identifier)
        } catch {
            throw Self.failure(error)
        }
    }

    public func vCard(identifiers: [String]) throws -> String {
        let found = try fetch(
            .identifiers(identifiers), keys: [CNContactVCardSerialization.descriptorForRequiredKeys()], unify: true)
        let byIdentifier = Dictionary(found.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = try identifiers.map { identifier in
            guard let contact = byIdentifier[identifier] else { throw ToolError.contactNotFound(identifier) }
            return contact
        }
        do {
            return String(decoding: try CNContactVCardSerialization.data(with: ordered), as: UTF8.self)
        } catch {
            throw Self.failure(error)
        }
    }

    public func importVCard(_ text: String, containerIdentifier: String?, transactionAuthor: String?) throws -> VCardImport {
        try requireContainer(containerIdentifier)
        let cards = VCardReport.cards(in: text)
        var parsed: [CNContact] = []
        var unread: [Int] = []
        for (index, card) in cards.enumerated() {
            let read: [CNContact]
            do {
                read = try CNContactVCardSerialization.contacts(with: Data(card.utf8))
            } catch {
                read = []
            }
            if read.isEmpty { unread.append(index + 1) }
            parsed += read
        }
        guard !parsed.isEmpty else { throw ToolError.badArgument(name: "vCard", reason: "it holds no card Contacts can read") }
        guard parsed.count <= Configuration.importedContactsLimit else {
            throw ToolError.badArgument(
                name: "vCard", reason: "it holds \(parsed.count) contacts; at most \(Configuration.importedContactsLimit) in one call")
        }
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        var noteDropped: [Bool] = []
        let mutable = parsed.map { contact -> CNMutableContact in
            let copy = contact.mutableCopy() as! CNMutableContact
            let hadNote = copy.isKeyAvailable(CNContactNoteKey) && !copy.note.isEmpty
            if hadNote { copy.note = "" }
            noteDropped.append(hadNote)
            return copy
        }
        for contact in mutable { request.add(contact, toContainerWithIdentifier: containerIdentifier) }
        try execute(request)
        let stored = try mutable.map { Self.detail(try self.stored($0.identifier, keys: Self.detailKeys)) }
        let names = zip(stored, noteDropped).filter(\.1).map { "\($0.0.identifier) (\($0.0.fullName ?? ""))" }
        return VCardImport(contacts: stored, withoutTheirNote: names, unreadCards: unread, cardsInText: cards.count)
    }

    public func changeHistory(_ request: ChangeHistoryRequest, upTo count: Int) throws -> ChangeHistory {
        let fetchRequest = CNChangeHistoryFetchRequest()
        fetchRequest.startingToken = request.startingToken
        fetchRequest.additionalContactKeyDescriptors = Self.summaryKeys
        fetchRequest.shouldUnifyResults = request.shouldUnifyResults
        fetchRequest.includeGroupChanges = request.includeGroupChanges
        fetchRequest.excludedTransactionAuthors = request.excludedTransactionAuthors.isEmpty ? nil : request.excludedTransactionAuthors
        var events: [ChangeEvent] = []
        var moreExist = false
        var token: NSData?
        var failure: NSError?
        let succeeded = ContactsEnumerateChangeHistory(Self.shared, fetchRequest, &token, &failure) { event, stop in
            if events.count == count {
                moreExist = true
                stop.pointee = true
                return
            }
            events.append(Self.changeEvent(event))
        }
        guard succeeded else { throw Self.failure(failure ?? NSError(domain: "ContactsChangeHistory", code: 0)) }
        return ChangeHistory(events: events, moreExist: moreExist, currentHistoryToken: token as Data?)
    }

    private static func changeEvent(_ event: CNChangeHistoryEvent) -> ChangeEvent {
        switch event {
        case is CNChangeHistoryDropEverythingEvent:
            return ChangeEvent(type: "dropEverything")
        case let event as CNChangeHistoryAddContactEvent:
            var result = ChangeEvent(type: "addContact")
            result.contact = summary(event.contact)
            result.containerIdentifier = event.containerIdentifier
            return result
        case let event as CNChangeHistoryUpdateContactEvent:
            var result = ChangeEvent(type: "updateContact")
            result.contact = summary(event.contact)
            return result
        case let event as CNChangeHistoryDeleteContactEvent:
            var result = ChangeEvent(type: "deleteContact")
            result.contactIdentifier = event.contactIdentifier
            return result
        case let event as CNChangeHistoryAddGroupEvent:
            var result = ChangeEvent(type: "addGroup")
            result.group = GroupRecord(
                identifier: event.group.identifier, name: event.group.name, containerIdentifier: event.containerIdentifier)
            result.containerIdentifier = event.containerIdentifier
            return result
        case let event as CNChangeHistoryUpdateGroupEvent:
            var result = ChangeEvent(type: "updateGroup")
            result.group = GroupRecord(identifier: event.group.identifier, name: event.group.name)
            return result
        case let event as CNChangeHistoryDeleteGroupEvent:
            var result = ChangeEvent(type: "deleteGroup")
            result.groupIdentifier = event.groupIdentifier
            return result
        case let event as CNChangeHistoryAddMemberToGroupEvent:
            var result = ChangeEvent(type: "addMemberToGroup")
            result.member = summary(event.member)
            result.group = GroupRecord(identifier: event.group.identifier, name: event.group.name)
            return result
        case let event as CNChangeHistoryRemoveMemberFromGroupEvent:
            var result = ChangeEvent(type: "removeMemberFromGroup")
            result.member = summary(event.member)
            result.group = GroupRecord(identifier: event.group.identifier, name: event.group.name)
            return result
        case let event as CNChangeHistoryAddSubgroupToGroupEvent:
            var result = ChangeEvent(type: "addSubgroupToGroup")
            result.subgroup = GroupRecord(identifier: event.subgroup.identifier, name: event.subgroup.name)
            result.group = GroupRecord(identifier: event.group.identifier, name: event.group.name)
            return result
        case let event as CNChangeHistoryRemoveSubgroupFromGroupEvent:
            var result = ChangeEvent(type: "removeSubgroupFromGroup")
            result.subgroup = GroupRecord(identifier: event.subgroup.identifier, name: event.subgroup.name)
            result.group = GroupRecord(identifier: event.group.identifier, name: event.group.name)
            return result
        default:
            return ChangeEvent(type: "unknown")
        }
    }

    private static func labeled<Source, Value: Sendable & Equatable>(
        _ items: [CNLabeledValue<Source>], _ convert: (Source) -> Value
    ) -> [LabeledValue<Value>] {
        items.map {
            LabeledValue(
                identifier: $0.identifier, label: $0.label,
                localizedLabel: $0.label.map { CNLabeledValue<NSString>.localizedString(forLabel: $0) },
                value: convert($0.value))
        }
    }

    private static func summary(_ contact: CNContact) -> ContactRecord {
        var record = ContactRecord(identifier: contact.identifier)
        record.contactType = contact.contactType == .organization ? .organization : .person
        record.fullName = CNContactFormatter.string(from: contact, style: .fullName)
        record.givenName = contact.givenName
        record.middleName = contact.middleName
        record.familyName = contact.familyName
        record.nickname = contact.nickname
        record.organizationName = contact.organizationName
        record.jobTitle = contact.jobTitle
        record.phoneNumbers = labeled(contact.phoneNumbers) { $0.stringValue }
        record.emailAddresses = labeled(contact.emailAddresses) { $0 as String }
        return record
    }

    private static func detail(_ contact: CNContact) -> ContactRecord {
        var record = summary(contact)
        record.namePrefix = contact.namePrefix
        record.nameSuffix = contact.nameSuffix
        record.previousFamilyName = contact.previousFamilyName
        record.departmentName = contact.departmentName
        record.phoneticGivenName = contact.phoneticGivenName
        record.phoneticMiddleName = contact.phoneticMiddleName
        record.phoneticFamilyName = contact.phoneticFamilyName
        record.phoneticOrganizationName = contact.phoneticOrganizationName
        record.urlAddresses = labeled(contact.urlAddresses) { $0 as String }
        record.contactRelations = labeled(contact.contactRelations) { $0.name }
        record.postalAddresses = labeled(contact.postalAddresses) {
            PostalAddressRecord(
                street: $0.street, subLocality: $0.subLocality, city: $0.city,
                subAdministrativeArea: $0.subAdministrativeArea, state: $0.state, postalCode: $0.postalCode,
                country: $0.country, isoCountryCode: $0.isoCountryCode)
        }
        record.socialProfiles = labeled(contact.socialProfiles) {
            SocialProfileRecord(
                urlString: $0.urlString, username: $0.username, userIdentifier: $0.userIdentifier, service: $0.service)
        }
        record.instantMessageAddresses = labeled(contact.instantMessageAddresses) {
            InstantMessageRecord(username: $0.username, service: $0.service)
        }
        record.birthday = contact.birthday
        record.nonGregorianBirthday = contact.nonGregorianBirthday
        record.dates = labeled(contact.dates) { $0 as DateComponents }
        record.imageDataAvailable = contact.imageDataAvailable
        return record
    }

    private func execute(_ request: CNSaveRequest) throws {
        do {
            try Self.shared.execute(request)
        } catch {
            throw Self.failure(error)
        }
    }

    static func apply(_ edit: ContactEdit, to contact: CNMutableContact) throws {
        if let type = edit.contactType { contact.contactType = type == .organization ? .organization : .person }
        if let value = edit.namePrefix { contact.namePrefix = value }
        if let value = edit.givenName { contact.givenName = value }
        if let value = edit.middleName { contact.middleName = value }
        if let value = edit.familyName { contact.familyName = value }
        if let value = edit.previousFamilyName { contact.previousFamilyName = value }
        if let value = edit.nameSuffix { contact.nameSuffix = value }
        if let value = edit.nickname { contact.nickname = value }
        if let value = edit.organizationName { contact.organizationName = value }
        if let value = edit.departmentName { contact.departmentName = value }
        if let value = edit.jobTitle { contact.jobTitle = value }
        if let value = edit.phoneticGivenName { contact.phoneticGivenName = value }
        if let value = edit.phoneticMiddleName { contact.phoneticMiddleName = value }
        if let value = edit.phoneticFamilyName { contact.phoneticFamilyName = value }
        if let value = edit.phoneticOrganizationName { contact.phoneticOrganizationName = value }
        if let items = edit.phoneNumbers {
            contact.phoneNumbers = try build(items, from: contact.phoneNumbers, name: "phoneNumbers") {
                CNPhoneNumber(stringValue: $0)
            }
        }
        if let items = edit.emailAddresses {
            contact.emailAddresses = try build(items, from: contact.emailAddresses, name: "emailAddresses") { $0 as NSString }
        }
        if let items = edit.urlAddresses {
            contact.urlAddresses = try build(items, from: contact.urlAddresses, name: "urlAddresses") { $0 as NSString }
        }
        if let items = edit.contactRelations {
            contact.contactRelations = try build(items, from: contact.contactRelations, name: "contactRelations") {
                CNContactRelation(name: $0)
            }
        }
        if let items = edit.postalAddresses {
            contact.postalAddresses = try build(items, from: contact.postalAddresses, name: "postalAddresses") { address in
                let postal = CNMutablePostalAddress()
                postal.street = address.street
                postal.subLocality = address.subLocality
                postal.city = address.city
                postal.subAdministrativeArea = address.subAdministrativeArea
                postal.state = address.state
                postal.postalCode = address.postalCode
                postal.country = address.country
                postal.isoCountryCode = address.isoCountryCode
                return postal as CNPostalAddress
            }
        }
        if let items = edit.socialProfiles {
            contact.socialProfiles = try build(items, from: contact.socialProfiles, name: "socialProfiles") {
                CNSocialProfile(
                    urlString: $0.urlString, username: $0.username, userIdentifier: $0.userIdentifier, service: $0.service)
            }
        }
        if let items = edit.instantMessageAddresses {
            contact.instantMessageAddresses = try build(
                items, from: contact.instantMessageAddresses, name: "instantMessageAddresses"
            ) { CNInstantMessageAddress(username: $0.username, service: $0.service) }
        }
        if let items = edit.dates {
            contact.dates = try build(items, from: contact.dates, name: "dates") { $0 as NSDateComponents }
        }
        switch edit.birthday {
        case .unchanged: break
        case .cleared: contact.birthday = nil
        case .set(let components): contact.birthday = components
        }
        switch edit.nonGregorianBirthday {
        case .unchanged: break
        case .cleared: contact.nonGregorianBirthday = nil
        case .set(let components): contact.nonGregorianBirthday = components
        }
        switch edit.imageData {
        case .unchanged: break
        case .cleared: contact.imageData = nil
        case .set(let data): contact.imageData = data
        }
    }

    private static func build<Source: NSCopying & NSSecureCoding, Value: Sendable & Equatable>(
        _ items: [LabeledValue<Value>], from existing: [CNLabeledValue<Source>], name: String,
        make: (Value) -> Source?
    ) throws -> [CNLabeledValue<Source>] {
        let entries = try ListEdits.resolve(
            items, existing: existing.map { (identifier: $0.identifier, label: $0.label) }, name: name)
        return try zip(items.indices, entries).map { index, entry in
            guard let source = make(entry.value) else {
                throw ToolError.badArgument(name: "\(name)[\(index)].value", reason: "Contacts cannot read it")
            }
            guard let identifier = entry.identifier, let current = existing.first(where: { $0.identifier == identifier })
            else { return CNLabeledValue(label: entry.label, value: source) }
            return current.settingLabel(entry.label, value: source)
        }
    }

    public func createContact(_ edit: ContactEdit, containerIdentifier: String?, transactionAuthor: String?) throws -> ContactRecord {
        try requireContainer(containerIdentifier)
        let contact = CNMutableContact()
        try Self.apply(edit, to: contact)
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        request.add(contact, toContainerWithIdentifier: containerIdentifier)
        try execute(request)
        return Self.detail(try stored(contact.identifier, keys: Self.detailKeys))
    }

    public func updateContact(identifier: String, _ edit: ContactEdit, transactionAuthor: String?) throws -> ContactRecord {
        let contact = try stored(identifier, keys: Self.mutationKeys).mutableCopy() as! CNMutableContact
        try Self.apply(edit, to: contact)
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        request.update(contact)
        try execute(request)
        return Self.detail(try stored(identifier, keys: Self.detailKeys))
    }

    public func deleteContact(identifier: String, transactionAuthor: String?) throws -> ContactRecord {
        let contact = try stored(identifier, keys: Self.mutationKeys)
        let record = Self.detail(contact)
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        request.delete(contact.mutableCopy() as! CNMutableContact)
        try execute(request)
        return record
    }

    public func createGroup(name: String, containerIdentifier: String?, transactionAuthor: String?) throws -> GroupRecord {
        try requireContainer(containerIdentifier)
        let group = CNMutableGroup()
        group.name = name
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        request.add(group, toContainerWithIdentifier: containerIdentifier)
        try execute(request)
        return try Self.record(try self.group(group.identifier))
    }

    public func updateGroup(identifier: String, name: String, transactionAuthor: String?) throws -> GroupRecord {
        let group = try self.group(identifier).mutableCopy() as! CNMutableGroup
        group.name = name
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        request.update(group)
        try execute(request)
        return try Self.record(try self.group(identifier))
    }

    public func deleteGroup(identifier: String, transactionAuthor: String?) throws -> GroupRecord {
        let group = try self.group(identifier)
        let record = try Self.record(group)
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        request.delete(group.mutableCopy() as! CNMutableGroup)
        try execute(request)
        return record
    }

    public func addMember(contactIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {
        let contact = try stored(contactIdentifier, keys: Self.mutationKeys)
        let group = try self.group(groupIdentifier)
        let request = CNSaveRequest()
        request.transactionAuthor = transactionAuthor
        request.addMember(contact, to: group)
        try execute(request)
        let members = try fetch(.group(groupIdentifier), keys: [CNContactIdentifierKey as CNKeyDescriptor], unify: false)
        guard members.contains(where: { $0.identifier == contactIdentifier }) else {
            throw ToolError.writeNotApplied("the contact is still not a member of group \(groupIdentifier)")
        }
    }

    public func addSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {
        try changeNesting(subgroupIdentifier, groupIdentifier, adding: true, transactionAuthor)
    }

    public func removeSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws {
        try changeNesting(subgroupIdentifier, groupIdentifier, adding: false, transactionAuthor)
    }

    private func changeNesting(_ subgroupIdentifier: String, _ groupIdentifier: String, adding: Bool, _ author: String?) throws {
        let subgroup = try group(subgroupIdentifier)
        let parent = try group(groupIdentifier)
        let request = CNSaveRequest()
        request.transactionAuthor = author
        if adding {
            request.addSubgroup(subgroup, to: parent)
        } else {
            request.removeSubgroup(subgroup, from: parent)
        }
        try execute(request)
        let nested = try groups(.subgroups(ofGroup: groupIdentifier)).contains { $0.identifier == subgroupIdentifier }
        guard nested == adding else {
            throw ToolError.writeNotApplied(
                "group \(subgroupIdentifier) is still \(nested ? "" : "not ")a subgroup of group \(groupIdentifier)")
        }
    }
}
