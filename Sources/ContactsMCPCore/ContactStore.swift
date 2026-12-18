import Foundation

public protocol ContactStore: Sendable {
    func authorization() -> ContactsAuthorization
    func requestAccess() async throws -> ContactsAuthorization
    func defaults() -> ContactsDefaults
    func currentHistoryToken() -> Data?
    func defaultContainerIdentifier() -> String?

    func containers(_ filter: ContainerFilter) throws -> [ContainerRecord]
    func groups(_ filter: GroupFilter) throws -> [GroupRecord]
    func contacts(_ filter: ContactFilter, unifyResults: Bool, sortOrder: ContactSortOrder) throws -> [ContactRecord]
    func contact(identifier: String, unified: Bool) throws -> ContactRecord
    func meContact() throws -> ContactRecord?
    func image(identifier: String, thumbnail: Bool) throws -> Data?
    func vCard(identifiers: [String]) throws -> String
    func importVCard(_ text: String, containerIdentifier: String?, transactionAuthor: String?) throws -> VCardImport
    func changeHistory(_ request: ChangeHistoryRequest, upTo count: Int) throws -> ChangeHistory

    func createContact(_ edit: ContactEdit, containerIdentifier: String?, transactionAuthor: String?) throws -> ContactRecord
    func updateContact(identifier: String, _ edit: ContactEdit, transactionAuthor: String?) throws -> ContactRecord
    func deleteContact(identifier: String, transactionAuthor: String?) throws -> ContactRecord
    func createGroup(name: String, containerIdentifier: String?, transactionAuthor: String?) throws -> GroupRecord
    func updateGroup(identifier: String, name: String, transactionAuthor: String?) throws -> GroupRecord
    func deleteGroup(identifier: String, transactionAuthor: String?) throws -> GroupRecord
    func addMember(contactIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws
    func addSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws
    func removeSubgroup(subgroupIdentifier: String, groupIdentifier: String, transactionAuthor: String?) throws
}

public protocol PersonStore: Sendable {
    func availability() -> ContactsAppAvailability
    func hasUnsavedChanges() async -> Bool?
    func head(id: String) async throws -> PersonHead
    func group(id: String) async throws -> PersonGroup
    func read(id: String, includeVCard: Bool) async throws -> PersonRecord
    func setProperties(id: String, _ changes: PersonChanges) async throws
    func makeElement(id: String, kind: PersonElementKind, fields: [PersonElementField: String], date: DateComponents?) async throws -> String
    func updateElement(
        id: String, kind: PersonElementKind, elementID: String, fields: [PersonElementField: String], date: DateComponents?
    ) async throws
    func deleteElement(id: String, kind: PersonElementKind, elementID: String) async throws
    func addToGroup(id: String, groupID: String) async throws
    func removeFromGroup(id: String, groupID: String) async throws
}
