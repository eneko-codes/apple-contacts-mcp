import Foundation
import Synchronization

public struct ToolReply: Sendable {
    public var text: String
    public var objects: [TouchedObject]
    public var count: Int?
    public var images: [ToolOutput.Block]

    public init(_ text: String, objects: [TouchedObject], count: Int? = nil, images: [ToolOutput.Block] = []) {
        self.text = text
        self.objects = objects
        self.count = count
        self.images = images
    }
}

final class Subject: Sendable {
    private let held = Mutex<[TouchedObject]>([])
    var objects: [TouchedObject] { held.withLock { $0 } }
    func set(_ objects: [TouchedObject]) { held.withLock { $0 = objects } }
}

public struct ContactTools: ToolHandler {
    @TaskLocal static var subject: Subject?

    let store: any ContactStore
    let person: any PersonStore
    let folders: ChosenFolders
    let imageReader: @Sendable (String, String) throws -> Data
    private let timeout: Duration

    public init(
        store: any ContactStore,
        person: (any PersonStore)? = nil,
        folders: ChosenFolders = .shared,
        imageReader: (@Sendable (String, String) throws -> Data)? = nil,
        timeout: Duration = Configuration.callTimeout
    ) {
        self.store = store
        self.person = person ?? EventPersonStore()
        self.folders = folders
        self.imageReader =
            imageReader ?? { path, argument in
                try ContactPhoto.contents(ofImageAt: path, argument: argument, folders: folders)
            }
        self.timeout = timeout
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let subject = Subject()
        let trail = FinderAlias.Trail()
        let outcome = await Self.$subject.withValue(subject) {
            await FinderAlias.$trail.withValue(trail) {
                await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                    await Deadline.run(within: timeout) {
                        do {
                            return Result<ToolReply, any Error>.success(try await run(parameters))
                        } catch {
                            return .failure(error)
                        }
                    }
                }
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(
                content: [.text(ToolStandard.withNotices(trail.notices, reply.text))] + reply.images, objects: reply.objects,
                count: reply.count)
        case .failure(let error)?:
            return failure(
                error, tool: parameters.name, arguments: parameters.arguments ?? [:], since: started,
                objects: subject.objects, notices: trail.notices)
        case nil:
            let writes = ToolCatalog.all().first { $0.name == parameters.name }?.annotations.readOnlyHint != true
            return failure(
                ToolError.timedOut(seconds: Int(timeout.components.seconds), wrote: writes), tool: parameters.name,
                arguments: parameters.arguments ?? [:], since: started, objects: subject.objects, notices: trail.notices)
        }
    }

    private func failure(
        _ error: any Error, tool: String, arguments: [String: Value], since started: ContinuousClock.Instant,
        objects: [TouchedObject], notices: [String]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        var known = (error as? ToolError) ?? SystemContactStore.failure(error)
        if case .contactHasNote(let detail, _) = known {
            known = .contactHasNote(detail: detail, use: Self.noteAlternative(for: tool, arguments: arguments))
        }
        return ToolOutput(failure: Diagnostics.kind(of: known), text: ToolStandard.withNotices(notices, known.message), objects: objects)
    }

    static func noteAlternative(for tool: String, arguments: [String: Value]) -> String {
        switch tool {
        case ToolCatalog.addMemberName:
            "\(ToolCatalog.addPersonToGroupName) and \(ToolCatalog.removePersonFromGroupName)"
        case ToolCatalog.deleteName:
            "Contacts.app by hand"
        case ToolCatalog.createName, ToolCatalog.importVCardName:
            "\(ToolCatalog.updatePersonName) to set the note afterwards, on a contact created without it"
        default:
            "the person tools, field by field: \(PersonRoute.advice(forArguments: Array(arguments.keys)))"
        }
    }

    private func run(_ parameters: ToolCall) async throws -> ToolReply {
        guard let tool = ToolCatalog.all().first(where: { $0.name == parameters.name }) else {
            throw ToolError.unknownTool(parameters.name)
        }
        let taken = (tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys.sorted()
        if let stray = (parameters.arguments ?? [:]).keys.sorted().first(where: { !taken.contains($0) }) {
            throw ToolError.unknownArgument(name: stray, tool: tool.name, taken: taken)
        }
        let arguments = Arguments(parameters.arguments)

        switch parameters.name {
        case ToolCatalog.statusName: return await status()
        case ToolCatalog.getPersonName: return try await getPerson(arguments)
        case ToolCatalog.updatePersonName: return try await updatePerson(arguments)
        case ToolCatalog.createPersonElementName: return try await createPersonElement(arguments)
        case ToolCatalog.updatePersonElementName: return try await updatePersonElement(arguments)
        case ToolCatalog.deletePersonElementName: return try await deletePersonElement(arguments)
        case ToolCatalog.deletePersonNoteName: return try await deletePersonProperty(arguments, note: true)
        case ToolCatalog.deletePersonImageName: return try await deletePersonProperty(arguments, note: false)
        case ToolCatalog.addPersonToGroupName: return try await changePersonMembership(arguments, adding: true)
        case ToolCatalog.removePersonFromGroupName: return try await changePersonMembership(arguments, adding: false)
        default: break
        }

        let action = try prepare(parameters.name, arguments, names: parameters.arguments ?? [:])
        try await requireAccess()
        return try action()
    }

    typealias Action = () throws -> ToolReply

    private func prepare(_ name: String, _ arguments: Arguments, names: [String: Value]) throws -> Action {
        switch name {
        case ToolCatalog.getImageName: return try getImage(arguments)
        case ToolCatalog.listContainersName: return try listContainers(arguments)
        case ToolCatalog.listGroupsName: return try listGroups(arguments)
        case ToolCatalog.searchName: return try search(arguments)
        case ToolCatalog.getName: return try get(arguments)
        case ToolCatalog.getMeName: return try getMe(arguments)
        case ToolCatalog.exportVCardName: return try exportVCard(arguments)
        case ToolCatalog.importVCardName: return try importVCard(arguments)
        case ToolCatalog.changeHistoryName: return try changeHistory(arguments)
        case ToolCatalog.createName: return try create(arguments)
        case ToolCatalog.updateName: return try update(arguments, names: names)
        case ToolCatalog.deleteName: return try delete(arguments)
        case ToolCatalog.createGroupName: return try createGroup(arguments)
        case ToolCatalog.renameGroupName: return try renameGroup(arguments)
        case ToolCatalog.deleteGroupName: return try deleteGroup(arguments)
        case ToolCatalog.addMemberName: return try addMember(arguments)
        case ToolCatalog.addSubgroupName: return try changeNesting(arguments, adding: true)
        case ToolCatalog.removeSubgroupName: return try changeNesting(arguments, adding: false)
        default: throw ToolError.unknownTool(name)
        }
    }

    private func requireAccess() async throws {
        var authorization = store.authorization()
        if authorization == .notDetermined { authorization = try await store.requestAccess() }
        guard authorization.isUsable else { throw ToolError.notAuthorized(authorization) }
    }

    func concerning(_ objects: TouchedObject...) {
        Self.subject?.set(objects)
    }

    func quoted(_ name: String) -> String { "'\(ToolStandard.echo(name))'" }

    func object(_ contact: ContactRecord) -> TouchedObject {
        TouchedObject(name: contact.displayName, identifier: contact.identifier)
    }

    func object(_ group: GroupRecord) -> TouchedObject { TouchedObject(name: group.name, identifier: group.identifier) }

    func object(_ container: ContainerRecord) -> TouchedObject {
        TouchedObject(name: container.name, identifier: container.identifier)
    }

    func requireName(_ expected: String, is present: String, kind: String) throws {
        let trimmed = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard trimmed(expected).caseInsensitiveCompare(trimmed(present)) == .orderedSame else {
            throw ToolError.nameMismatch(kind: kind, expected: expected, present: present)
        }
    }

    private func windowed(
        _ text: String, _ arguments: Arguments, _ window: (characterOffset: Int, maxCharacters: Int),
        before: [String] = []
    ) -> String {
        return ToolStandard.fitting(window.maxCharacters) { size in
            let part = ToolStandard.window(of: text, characterOffset: window.characterOffset, maxCharacters: size)
            return ToolStandard.withNotices(arguments.notices + before + [part.notice].compactMap { $0 }, part.text)
        }
    }

    static func resumeNotice(shown: Int, total: Int, resume: String) -> String {
        "Characters 1–\(shown) of \(total). Pass character_offset=\(shown) to \(resume) for the rest."
    }

    private func receipt(
        _ done: String, _ record: ContactRecord, _ arguments: Arguments, extra: [String] = []
    ) -> String {
        let json = Format.json(Format.value(record))
        let resume = "\(ToolCatalog.getName) with identifier=\(record.identifier) and unified=false"
        return ToolStandard.fitting(Configuration.defaultMaxCharacters) { size in
            let part = ToolStandard.window(of: json, characterOffset: 0, maxCharacters: size)
            var notices = [done] + arguments.notices + extra
            if part.notice != nil {
                notices.append(Self.resumeNotice(shown: part.text.count, total: json.count, resume: resume))
            }
            return ToolStandard.withNotices(notices, part.text)
        }
    }

    private func status() async -> ToolReply {
        let authorization = store.authorization()
        let defaults = store.defaults()
        let state = person.availability()
        let limits: Value = [
            "contactsPerPage": .int(Configuration.defaultContactLimit),
            "containersPerPage": .int(Configuration.defaultContainerLimit),
            "groupsPerPage": .int(Configuration.defaultGroupLimit),
            "changeHistoryEventsPerPage": .int(Configuration.defaultHistoryLimit),
            "recordCharacters": .int(Configuration.defaultMaxCharacters),
            "exportedContactsAtMost": .int(Configuration.exportedContactsRange.upperBound),
            "importedContactsAtMost": .int(Configuration.importedContactsLimit),
            "callTimeoutSeconds": .int(Int(Configuration.callTimeout.components.seconds)),
        ]
        let application: String
        let automation: String
        switch state {
        case .ready: (application, automation) = ("running", "PERMITTED")
        case .consentNotGranted: (application, automation) = ("running", "NOT REQUESTED YET")
        case .automationDenied: (application, automation) = ("running", "DENIED")
        case .notRunning: (application, automation) = ("not running", "unknown until Contacts.app is running")
        case .notInstalled: (application, automation) = ("not installed", "unknown: there is no Contacts.app to control")
        }
        let unsaved = await person.hasUnsavedChanges()
        let value: Value = [
            "authorizationStatus": .string(authorization.name),
            "sortOrder": .string(defaults.sortOrder),
            "countryCode": .string(defaults.countryCode),
            "currentHistoryToken": authorization.isUsable ? Format.base64(store.currentHistoryToken()) : .null,
            "contactsApp": .string(application),
            "contactsAppAutomation": .string(automation),
            "contactsAppHasUnsavedChanges": unsaved.map(Value.bool) ?? .null,
            "binary": .string(Self.binaryPath),
            "folders": .string("\(folders.summary) contacts_choose_folder lets the person choose one."),
            "limits": limits,
        ]
        var remedy: [String] = []
        if !authorization.isUsable { remedy.append(ToolError.authorizationMessage(authorization)) }
        if state != .ready { remedy.append(ToolError.availabilityMessage(state)) }
        return ToolReply(ToolStandard.withNotices(remedy, Format.json(value)), objects: [])
    }

    private func exactlyOne(_ arguments: Arguments, among names: [String]) throws {
        for name in names { try arguments.requireNotBlank(name) }
        let given = names.filter { arguments.has($0) }
        guard given.count <= 1 else {
            throw ToolError.badArgument(
                name: given[1], reason: "Contacts takes one predicate: pass only one of \(names.joined(separator: ", "))")
        }
    }

    private func listContainers(_ arguments: Arguments) throws -> Action {
        let page = try arguments.page(defaultLimit: Configuration.defaultContainerLimit, limits: Configuration.containerLimitRange)
        try exactlyOne(arguments, among: ["identifiers", "contactIdentifier", "groupIdentifier"])
        let filter: ContainerFilter =
            if let identifiers = try arguments.stringArray("identifiers") { .identifiers(identifiers) }
            else if let identifier = try arguments.optionalString("contactIdentifier") { .ofContact(identifier) }
            else if let identifier = try arguments.optionalString("groupIdentifier") { .ofGroup(identifier) }
            else { .all }
        return {
            let containers = try store.containers(filter).sorted {
                ($0.name.lowercased(), $0.identifier) < ($1.name.lowercased(), $1.identifier)
            }
            let text = ToolStandard.page(
                of: containers, limit: page.limit, offset: page.offset, things: "containers", notices: arguments.notices
            ) { rows in
                Format.json(["containers": .array(rows.map(Format.value))])
            }
            return ToolReply(text, objects: containers.dropFirst(page.offset).prefix(page.limit).map(object))
        }
    }

    private func listGroups(_ arguments: Arguments) throws -> Action {
        let page = try arguments.page(defaultLimit: Configuration.defaultGroupLimit, limits: Configuration.groupLimitRange)
        try exactlyOne(arguments, among: ["identifiers", "containerIdentifier", "parentGroupIdentifier"])
        let filter: GroupFilter =
            if let identifiers = try arguments.stringArray("identifiers") { .identifiers(identifiers) }
            else if let identifier = try arguments.optionalString("containerIdentifier") { .container(identifier) }
            else if let identifier = try arguments.optionalString("parentGroupIdentifier") { .subgroups(ofGroup: identifier) }
            else { .all }
        return {
            let groups = try store.groups(filter).sorted {
                ($0.name.lowercased(), $0.identifier) < ($1.name.lowercased(), $1.identifier)
            }
            let text = ToolStandard.page(
                of: groups, limit: page.limit, offset: page.offset, things: "groups", notices: arguments.notices
            ) { rows in
                Format.json(["groups": .array(rows.map(Format.value))])
            }
            return ToolReply(text, objects: groups.dropFirst(page.offset).prefix(page.limit).map(object))
        }
    }

    private func search(_ arguments: Arguments) throws -> Action {
        let page = try arguments.page(defaultLimit: Configuration.defaultContactLimit, limits: Configuration.contactLimitRange)
        let predicates = ["name", "emailAddress", "phoneNumber", "identifiers", "groupIdentifier", "containerIdentifier"]
        try exactlyOne(arguments, among: predicates)
        let filter: ContactFilter =
            if let name = try arguments.optionalString("name") { .name(name) }
            else if let address = try arguments.optionalString("emailAddress") { .emailAddress(address) }
            else if let number = try arguments.optionalString("phoneNumber") { .phoneNumber(number) }
            else if let identifiers = try arguments.stringArray("identifiers") { .identifiers(identifiers) }
            else if let identifier = try arguments.optionalString("groupIdentifier") { .group(identifier) }
            else if let identifier = try arguments.optionalString("containerIdentifier") { .container(identifier) }
            else { .all }
        let sortName = try arguments.optionalName("sortOrder", in: ContactSortOrder.allCases.map(\.rawValue))
        let sortOrder = sortName.flatMap(ContactSortOrder.init(rawValue:)) ?? .userDefault
        let unify = try arguments.bool("unifyResults", default: true)
        return {
            let contacts = try store.contacts(filter, unifyResults: unify, sortOrder: sortOrder)
            let shown = Array(contacts.dropFirst(page.offset).prefix(page.limit))
            let text = ToolStandard.page(
                of: contacts, limit: page.limit, offset: page.offset, things: "contacts",
                notices: arguments.notices + Format.clipNotice(shown)
            ) { rows in
                Format.json(["contacts": .array(rows.map(Format.row))])
            }
            return ToolReply(text, objects: shown.map(object))
        }
    }

    private func get(_ arguments: Arguments) throws -> Action {
        let identifier = try arguments.requiredString("identifier")
        let unified = try arguments.bool("unified", default: true)
        let window = try arguments.window()
        return {
            let record = try store.contact(identifier: identifier, unified: unified)
            return ToolReply(
                windowed(
                    Format.json(Format.value(record)), arguments, window,
                    before: ["The note is not included. Read it with \(ToolCatalog.getPersonName)."]),
                objects: [object(record)])
        }
    }

    private func getMe(_ arguments: Arguments) throws -> Action {
        let window = try arguments.window()
        return {
            guard let record = try store.meContact() else {
                return ToolReply(
                    ToolStandard.withNotices(
                        ["No contact is set as My Card in Contacts.app."], Format.json(["contact": .null])),
                    objects: [])
            }
            return ToolReply(windowed(Format.json(Format.value(record)), arguments, window), objects: [object(record)])
        }
    }

    private func getImage(_ arguments: Arguments) throws -> Action {
        let identifier = try arguments.requiredString("identifier")
        let thumbnail = try arguments.bool("thumbnail")
        return {
            let record = try store.contact(identifier: identifier, unified: true)
            concerning(object(record))
            let label = "\(quoted(record.displayName)) (identifier \(record.identifier))"
            guard let data = try store.image(identifier: identifier, thumbnail: thumbnail) else {
                return ToolReply("The contact \(label) has no \(thumbnail ? "thumbnailImageData" : "imageData").", objects: [object(record)])
            }
            guard let jpeg = ContactPhoto.reduced(data) else {
                throw ToolError.storeFailure(
                    "the stored image could not be decoded or reduced to \(ContactPhoto.longestBytes) bytes")
            }
            return ToolReply(
                "The \(thumbnail ? "thumbnailImageData" : "imageData") of \(label), redrawn as JPEG, at most \(ContactPhoto.longestSide) pixels on its long side.",
                objects: [object(record)], images: [.image(data: jpeg.base64EncodedString(), mimeType: "image/jpeg")])
        }
    }

    private func exportVCard(_ arguments: Arguments) throws -> Action {
        guard let identifiers = try arguments.stringArray("identifiers"), !identifiers.isEmpty else {
            throw ToolError.missingArgument("identifiers")
        }
        guard Configuration.exportedContactsRange.contains(identifiers.count) else {
            throw ToolError.badArgument(
                name: "identifiers",
                reason: "\(identifiers.count) given; pass \(Configuration.exportedContactsRange.lowerBound) to \(Configuration.exportedContactsRange.upperBound)")
        }
        let window = try arguments.window()
        return {
            let card = try store.vCard(identifiers: identifiers)
            let contacts = try store.contacts(.identifiers(identifiers), unifyResults: true, sortOrder: .none)
            let named = Format.few(
                contacts.map { "\($0.displayName) (\($0.identifier))" }, limit: Configuration.noticeItemsListed, quoted: false)
            return ToolReply(
                windowed(card, arguments, window, before: ["Contacts in this vCard: \(named)."]),
                objects: contacts.map(object))
        }
    }

    private func importVCard(_ arguments: Arguments) throws -> Action {
        let cards = try arguments.verbatimString("vCard")
        guard cards.count <= Configuration.vCardCharactersLimit else {
            throw ToolError.badArgument(
                name: "vCard", reason: "\(cards.count) characters; at most \(Configuration.vCardCharactersLimit)")
        }
        let cardCount = VCardReport.cards(in: cards).count
        guard cardCount <= Configuration.importedContactsLimit else {
            throw ToolError.badArgument(
                name: "vCard", reason: "it holds \(cardCount) cards; at most \(Configuration.importedContactsLimit) in one call")
        }
        let container = try arguments.optionalString("containerIdentifier")
        let author = try arguments.transactionAuthor()
        return {
            let imported = try store.importVCard(cards, containerIdentifier: container, transactionAuthor: author)
            let text = ToolStandard.withNotices(
                arguments.notices + VCardReport.notices(imported) + Format.clipNotice(imported.contacts),
                Format.json(["added": .array(imported.contacts.map(Format.compactRow))]))
            return ToolReply(text, objects: imported.contacts.map(object))
        }
    }

    private func changeHistory(_ arguments: Arguments) throws -> Action {
        let page = try arguments.page(defaultLimit: Configuration.defaultHistoryLimit, limits: Configuration.historyLimitRange)
        var request = ChangeHistoryRequest()
        if let token = try arguments.optionalString("startingToken") {
            guard let data = Data(base64Encoded: token) else {
                throw ToolError.badArgument(name: "startingToken", reason: "it is not a token this server gave")
            }
            request.startingToken = data
        }
        request.includeGroupChanges = try arguments.bool("includeGroupChanges")
        request.shouldUnifyResults = try arguments.bool("shouldUnifyResults", default: true)
        request.excludedTransactionAuthors = try arguments.stringArray("excludedTransactionAuthors") ?? []
        return { [request] in
            let history = try store.changeHistory(request, upTo: page.offset + page.limit)
            let events = Array(history.events.dropFirst(page.offset))
            let token = Format.base64(history.currentHistoryToken)
            let containers = Dictionary(
                try store.containers(.all).map { ($0.identifier, $0.name) }, uniquingKeysWith: { first, _ in first })
            var shown: [ChangeEvent] = []
            let text = ToolStandard.fitting(page.limit) { size in
                shown = Array(events.prefix(size)).map { event in
                    var named = event
                    named.containerName = event.containerIdentifier.flatMap { containers[$0] }
                    return named
                }
                let more = history.moreExist || shown.count < events.count
                let position = Notice.page(
                    offset: page.offset, count: shown.count, total: more ? nil : page.offset + events.count,
                    things: "events")
                let deleted = shown.contains { $0.type == "deleteContact" || $0.type == "deleteGroup" }
                return ToolStandard.withNotices(
                    arguments.notices + [position].compactMap { $0 }
                        + (request.startingToken == nil
                            ? ["Without startingToken the history starts with a dropEverything event and an addContact event for every contact. Pass currentHistoryToken as startingToken to read only what changes afterwards."] : [])
                        + (more ? ["Pass currentHistoryToken as startingToken only after reading every page: a token taken from an earlier page skips the events never read."] : [])
                        + (deleted ? ["A deleteContact or deleteGroup event carries only the identifier of what was deleted: Contacts keeps no name for it."] : [])
                        + Format.clipNotice(shown.flatMap { [$0.contact, $0.member].compactMap { $0 } }),
                    Format.json(["currentHistoryToken": token, "events": .array(shown.map(Format.value))]))
            }
            let touched = shown.flatMap { event -> [TouchedObject] in
                [event.contact.map(object), event.member.map(object), event.group.map(object), event.subgroup.map(object)]
                    .compactMap { $0 }
            }
            return ToolReply(text, objects: touched, count: shown.count)
        }
    }

    private func create(_ arguments: Arguments) throws -> Action {
        let edit = try arguments.contactEdit(imageReader: imageReader)
        guard !edit.isEmpty else { throw ToolError.nothingToUpdate }
        let container = try arguments.optionalString("containerIdentifier")
        let author = try arguments.transactionAuthor()
        return {
            let record = try store.createContact(edit, containerIdentifier: container, transactionAuthor: author)
            return ToolReply(
                receipt("Created the contact \(quoted(record.displayName)) (identifier \(record.identifier)).", record, arguments),
                objects: [object(record)])
        }
    }

    static let replacingArguments = [
        "phoneNumbers", "emailAddresses", "urlAddresses", "contactRelations", "postalAddresses", "socialProfiles",
        "instantMessageAddresses", "dates", "imagePath",
    ]

    private func update(_ arguments: Arguments, names: [String: Value]) throws -> Action {
        let identifier = try arguments.requiredString("identifier")
        let edit = try arguments.contactEdit(imageReader: imageReader)
        guard !edit.isEmpty else { throw ToolError.nothingToUpdate }
        let replaced = Self.replacingArguments.filter { arguments.has($0) }
        if !replaced.isEmpty {
            guard arguments.has("expected_name"), try arguments.bool("confirm") else {
                throw ToolError.replacementNeedsName(what: replaced.joined(separator: ", "))
            }
        }
        let expected = arguments.has("expected_name") ? try arguments.expectedName() : nil
        let author = try arguments.transactionAuthor()
        let changed =
            names.keys.filter { !["identifier", "transactionAuthor", "expected_name", "confirm"].contains($0) && arguments.has($0) }
            .sorted()
        return {
            let before: ContactRecord?
            if expected == nil && replaced.isEmpty {
                before = try? store.contact(identifier: identifier, unified: false)
            } else {
                before = try store.contact(identifier: identifier, unified: false)
            }
            if let before { concerning(object(before)) }
            if let expected, let before { try requireName(expected, is: before.displayName, kind: "contact") }
            if let before {
                let dropped = ListEdits.dropped(edit: edit, before: before)
                if !dropped.isEmpty {
                    throw ToolError.removalHasATool(
                        what:
                            "Leaving out entries (\(dropped.joined(separator: "; "))); name each entry to keep by its identifier. Leaving them out",
                        tool: ToolCatalog.deletePersonElementName)
                }
            }
            let record = try store.updateContact(identifier: identifier, edit, transactionAuthor: author)
            let replacedNotices = before.map { ListEdits.notices(edit: edit, before: $0, after: record) } ?? []
            let done =
                "Changed \(changed.joined(separator: ", ")) of the contact \(quoted(record.displayName)) (identifier \(record.identifier))."
            return ToolReply(receipt(done, record, arguments, extra: replacedNotices), objects: [object(record)])
        }
    }

    private func delete(_ arguments: Arguments) throws -> Action {
        let identifier = try arguments.requiredString("identifier")
        let expected = try arguments.expectedName()
        try arguments.confirmation(for: "Deleting a contact")
        let author = try arguments.transactionAuthor()
        return {
            let present = try store.contact(identifier: identifier, unified: false)
            concerning(object(present))
            try requireName(expected, is: present.displayName, kind: "contact")
            let record = try store.deleteContact(identifier: identifier, transactionAuthor: author)
            let done = "Deleted the contact \(quoted(record.displayName)) (identifier \(record.identifier)). This server cannot undo it."
            let json = Format.json(["removed": Format.value(record)])
            guard json.count > Configuration.deletedRecordCharacters || json.utf16.count > Configuration.deletedRecordCharacters
            else { return ToolReply(ToolStandard.withNotices([done], json), objects: [object(record)]) }
            let text = ToolStandard.fitting(Configuration.deletedRecordCharacters) { size in
                let kept = String(json.prefix(size))
                return ToolStandard.withNotices([done, Notice.cutForGood(limit: kept.count, total: json.count)], kept)
            }
            return ToolReply(text, objects: [object(record)])
        }
    }

    private func createGroup(_ arguments: Arguments) throws -> Action {
        let name = try arguments.requiredString("name")
        let container = try arguments.optionalString("containerIdentifier")
        let author = try arguments.transactionAuthor()
        return {
            let group = try store.createGroup(name: name, containerIdentifier: container, transactionAuthor: author)
            let place = group.containerName.map { " in \(quoted($0))" } ?? ""
            return ToolReply(
                ToolStandard.withNotices(
                    ["Created the group \(quoted(group.name))\(place) (identifier \(group.identifier))."],
                    Format.json(["group": Format.value(group)])),
                objects: [object(group)])
        }
    }

    private func renameGroup(_ arguments: Arguments) throws -> Action {
        let identifier = try arguments.requiredString("identifier")
        let expected = try arguments.expectedName()
        let name = try arguments.requiredString("name")
        let author = try arguments.transactionAuthor()
        return {
            let before = try existingGroup(identifier)
            concerning(object(before))
            try requireName(expected, is: before.name, kind: "group")
            let group = try store.updateGroup(identifier: identifier, name: name, transactionAuthor: author)
            return ToolReply(
                ToolStandard.withNotices(
                    ["Renamed the group \(quoted(before.name)) to \(quoted(group.name)) (identifier \(group.identifier))."],
                    Format.json(["group": Format.value(group)])),
                objects: [object(group)])
        }
    }

    private func existingGroup(_ identifier: String) throws -> GroupRecord {
        guard let group = try store.groups(.identifiers([identifier])).first else {
            throw ToolError.groupNotFound(identifier)
        }
        return group
    }

    private func deleteGroup(_ arguments: Arguments) throws -> Action {
        let identifier = try arguments.requiredString("identifier")
        let expected = try arguments.expectedName()
        try arguments.confirmation(for: "Deleting a group")
        let author = try arguments.transactionAuthor()
        return {
            let present = try existingGroup(identifier)
            concerning(object(present))
            try requireName(expected, is: present.name, kind: "group")
            let group = try store.deleteGroup(identifier: identifier, transactionAuthor: author)
            return ToolReply(
                ToolStandard.withNotices(
                    ["Deleted the group \(quoted(group.name)) (identifier \(group.identifier)); its contacts are kept."],
                    Format.json(["removed": Format.value(group)])),
                objects: [object(group)])
        }
    }

    private func addMember(_ arguments: Arguments) throws -> Action {
        let contactIdentifier = try arguments.requiredString("contactIdentifier")
        let groupIdentifier = try arguments.requiredString("groupIdentifier")
        let author = try arguments.transactionAuthor()
        return {
            let before = try store.contact(identifier: contactIdentifier, unified: false)
            let named = try existingGroup(groupIdentifier)
            concerning(object(before), object(named))
            try store.addMember(contactIdentifier: contactIdentifier, groupIdentifier: groupIdentifier, transactionAuthor: author)
            let group = try store.groups(.identifiers([groupIdentifier])).first ?? named
            let contact = try store.contact(identifier: contactIdentifier, unified: false)
            return ToolReply(
                ToolStandard.withNotices(
                    ["Added the contact \(quoted(contact.displayName)) to the group \(quoted(group.name)); the group's members were read back to check it."]
                        + Format.clipNotice([contact]),
                    Format.json(["group": Format.value(group), "contact": Format.row(contact)])),
                objects: [object(group), object(contact)])
        }
    }

    private func changeNesting(_ arguments: Arguments, adding: Bool) throws -> Action {
        let subgroupIdentifier = try arguments.requiredString("subgroupIdentifier")
        let groupIdentifier = try arguments.requiredString("groupIdentifier")
        let expected = adding ? nil : try arguments.expectedName()
        guard subgroupIdentifier != groupIdentifier else {
            throw ToolError.badArgument(name: "subgroupIdentifier", reason: "a group cannot be its own subgroup")
        }
        let author = try arguments.transactionAuthor()
        return {
            let before = try existingGroup(subgroupIdentifier)
            let parent = try existingGroup(groupIdentifier)
            concerning(object(before), object(parent))
            if let expected { try requireName(expected, is: before.name, kind: "subgroup") }
            if adding {
                try store.addSubgroup(subgroupIdentifier: subgroupIdentifier, groupIdentifier: groupIdentifier, transactionAuthor: author)
            } else {
                try store.removeSubgroup(subgroupIdentifier: subgroupIdentifier, groupIdentifier: groupIdentifier, transactionAuthor: author)
            }
            let groups = try store.groups(.identifiers([subgroupIdentifier, groupIdentifier]))
            let subgroup = groups.first { $0.identifier == subgroupIdentifier } ?? before
            let group = groups.first { $0.identifier == groupIdentifier } ?? parent
            let done =
                adding
                ? "Made the group \(quoted(subgroup.name)) a subgroup of \(quoted(group.name))."
                : "Took the group \(quoted(subgroup.name)) out of \(quoted(group.name)); the group itself is kept."
            return ToolReply(
                ToolStandard.withNotices(
                    [done], Format.json(["subgroup": Format.value(subgroup), "group": Format.value(group)])),
                objects: [object(subgroup), object(group)])
        }
    }

    static var binaryPath: String {
        CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path } ?? "(unknown)"
    }
}
