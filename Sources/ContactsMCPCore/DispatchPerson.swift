import Foundation

extension ContactTools {

    func object(_ head: PersonHead) -> TouchedObject { TouchedObject(name: head.name, identifier: head.id) }

    func object(_ group: PersonGroup) -> TouchedObject { TouchedObject(name: group.name, identifier: group.id) }

    func object(_ element: PersonElement) -> TouchedObject { TouchedObject(name: element.name, identifier: element.id) }

    func requireAvailable() throws {
        let state = person.availability()
        guard !state.blocksCalls else { throw ToolError.notAvailable(state) }
    }

    private func hiddenAddressNotice(_ record: PersonRecord) -> [String] {
        guard record.elements.contains(where: { $0.kind == .address }) else { return [] }
        let unchecked =
            "Whether an address of this contact holds a subLocality or subAdministrativeArea could not be checked, and Contacts.app's dictionary cannot show them. This call set none of them."
        guard store.authorization().isUsable else { return [unchecked] }
        let identifier = record.id.split(separator: ":", maxSplits: 1).first.map(String.init) ?? record.id
        guard let contact = try? store.contact(identifier: identifier, unified: false) else { return [unchecked] }
        let held = contact.postalAddresses.filter {
            !$0.value.subLocality.isEmpty || !$0.value.subAdministrativeArea.isEmpty
        }
        guard !held.isEmpty else { return [] }
        return [
            "\(held.count) address\(held.count == 1 ? "" : "es") of this contact \(held.count == 1 ? "holds" : "hold") a subLocality or subAdministrativeArea, which Contacts.app's dictionary cannot show. They are not in this result, and this call set none of them."
        ]
    }

    private func personWindow(_ record: PersonRecord, notices: [String], resume: String, _ arguments: Arguments) -> String {
        let json = Format.json(Format.value(record))
        return ToolStandard.fitting(Configuration.defaultMaxCharacters) { size in
            let part = ToolStandard.window(of: json, characterOffset: 0, maxCharacters: size)
            var all = notices + arguments.notices
            if part.notice != nil {
                all.append(Self.resumeNotice(shown: part.text.count, total: json.count, resume: resume))
            }
            return ToolStandard.withNotices(all, part.text)
        }
    }

    func getPerson(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let window = try arguments.window()
        try requireAvailable()
        let record = try await person.read(id: id, includeVCard: true)
        concerning(object(record.head))
        let notices = hiddenAddressNotice(record)
        let text = Format.json(Format.value(record))
        let shown = ToolStandard.fitting(window.maxCharacters) { size in
            let part = ToolStandard.window(of: text, characterOffset: window.characterOffset, maxCharacters: size)
            return ToolStandard.withNotices(arguments.notices + notices + [part.notice].compactMap { $0 }, part.text)
        }
        return ToolReply(shown, objects: [object(record.head)])
    }

    private func readBack(_ id: String) async -> PersonRecord? {
        try? await person.read(id: id, includeVCard: false)
    }

    private func unconfirmed(
        _ head: PersonHead, saved: String, _ arguments: Arguments, extra: [String: Value] = [:]
    ) -> String {
        var fields: [String: Value] = ["person": ["id": .string(head.id), "name": .string(head.name)]]
        fields.merge(extra) { _, new in new }
        return ToolStandard.withNotices(
            arguments.notices + [
                "Saved: \(ToolStandard.echo(saved)) for \(quoted(head.name)). Reading the person back failed, so the change is not confirmed; read it with \(ToolCatalog.getPersonName) before repeating the call."
            ], Format.json(.object(fields)))
    }

    func updatePerson(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let changes = try arguments.personChanges(imageReader: imageReader)
        guard !changes.isEmpty else { throw ToolError.nothingToUpdate }
        let replaced = (changes.texts[.note] != nil ? ["note"] : []) + (changes.image == .unchanged ? [] : ["image_path"])
        if !replaced.isEmpty {
            guard arguments.has("expected_name"), try arguments.bool("confirm") else {
                throw ToolError.replacementNeedsName(what: replaced.joined(separator: ", "))
            }
        }
        let expected = arguments.has("expected_name") ? try arguments.expectedName() : nil
        try requireAvailable()
        let head = try await person.head(id: id)
        concerning(object(head))
        if let expected { try requireName(expected, is: head.name, kind: "person") }
        try await person.setProperties(id: id, changes)
        let saved = changes.names.joined(separator: ", ")
        guard let record = await readBack(id) else {
            return ToolReply(unconfirmed(head, saved: saved, arguments), objects: [object(head)])
        }
        func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        for (property, text) in changes.texts where blank(text) != blank(record.values[property] ?? "") {
            throw ToolError.writeNotApplied("\(property.rawValue) reads back as \(text.isEmpty ? "not empty" : "empty")")
        }
        switch changes.birthDate {
        case .set where record.birthDate == nil: throw ToolError.writeNotApplied("birth_date reads back as empty")
        case .cleared where record.birthDate != nil: throw ToolError.writeNotApplied("birth_date reads back as set")
        default: break
        }
        let text = personWindow(
            record, notices: ["Saved \(saved) of \(quoted(record.displayName)) (id \(record.id))."] + hiddenAddressNotice(record),
            resume: "\(ToolCatalog.getPersonName) with id=\(id)", arguments)
        return ToolReply(text, objects: [object(record.head)])
    }

    func deletePersonProperty(_ arguments: Arguments, note: Bool) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let expected = try arguments.expectedName()
        try arguments.confirmation(for: note ? "Deleting the note of a person" : "Deleting the picture of a person")
        try requireAvailable()
        let before = try await person.read(id: id, includeVCard: false)
        concerning(object(before.head))
        try requireName(expected, is: before.head.name, kind: "person")
        var changes = PersonChanges()
        if note { changes.texts[.note] = "" } else { changes.image = .cleared }
        try await person.setProperties(id: id, changes)
        let what = note ? "note" : "picture"
        guard let record = await readBack(id) else {
            return ToolReply(unconfirmed(before.head, saved: "deleted \(what)", arguments), objects: [object(before.head)])
        }
        if note, !(record.values[.note] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ToolError.writeNotApplied("the note reads back as not empty")
        }
        let done = "Deleted the \(what) of \(quoted(before.displayName)) (id \(before.id)). This server cannot undo it."
        var fields: [String: Value] = ["person": ["id": .string(before.id), "name": .string(before.displayName)]]
        if note { fields["removed_note"] = .string(before.values[.note] ?? "") }
        let json = Format.json(.object(fields))
        let text = ToolStandard.fitting(Configuration.deletedRecordCharacters) { size in
            let kept = String(json.prefix(size))
            return ToolStandard.withNotices(
                [done] + arguments.notices
                    + (kept.count < json.count ? [Notice.cutForGood(limit: kept.count, total: json.count)] : []), kept)
        }
        return ToolReply(text, objects: [object(before.head)])
    }

    private func elementReceipt(
        _ done: String, _ record: PersonRecord, _ element: PersonElement, notices: [String]
    ) -> String {
        let fields: [String: Value] = [
            "person": ["id": .string(record.id), "name": .string(record.displayName)],
            "kind": .string(element.kind.rawValue), "name": .string(element.name), "element": Format.value(element),
        ]
        return ToolStandard.withNotices(
            [done] + notices + (element.kind == .address ? hiddenAddressNotice(record) : []), Format.json(.object(fields)))
    }

    private func described(_ element: PersonElement) -> String {
        element.label.isEmpty ? "\(element.kind.dictionaryName)" : "\(element.kind.dictionaryName) \(quoted(element.label))"
    }

    func createPersonElement(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let kind = try arguments.personElementKind()
        let (fields, date) = try arguments.elementFields(kind, creating: true)
        try requireAvailable()
        let head = try await person.head(id: id)
        concerning(object(head))
        let newID = try await person.makeElement(id: id, kind: kind, fields: fields, date: date)
        guard let record = await readBack(id) else {
            return ToolReply(
                unconfirmed(head, saved: "\(kind.dictionaryName) \(newID)", arguments, extra: ["element_id": .string(newID)]),
                objects: [object(head)])
        }
        guard let element = record.elements.first(where: { $0.kind == kind && $0.id == newID }) else {
            throw ToolError.writeNotApplied(
                "the new \(kind.dictionaryName) \(ToolStandard.echo(newID)) is not among the person's \(kind.pluralName); it may have been saved under another id, so read the person with \(ToolCatalog.getPersonName) before repeating the call")
        }
        concerning(object(record.head), object(element))
        let done = "Added a \(described(element)) to \(quoted(record.displayName)) (element id \(element.id))."
        return ToolReply(
            elementReceipt(done, record, element, notices: arguments.notices),
            objects: [object(record.head), object(element)])
    }

    func updatePersonElement(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let kind = try arguments.personElementKind()
        let elementID = try arguments.requiredString("element_id")
        let (fields, date) = try arguments.elementFields(kind, creating: false)
        try requireAvailable()
        let head = try await person.head(id: id)
        concerning(object(head))
        try await person.updateElement(id: id, kind: kind, elementID: elementID, fields: fields, date: date)
        guard let record = await readBack(id) else {
            return ToolReply(unconfirmed(head, saved: "\(kind.dictionaryName) \(elementID)", arguments), objects: [object(head)])
        }
        guard let element = record.elements.first(where: { $0.kind == kind && $0.id == elementID }) else {
            throw ToolError.writeNotApplied("the \(kind.dictionaryName) \(ToolStandard.echo(elementID)) is no longer among the person's \(kind.pluralName)")
        }
        concerning(object(record.head), object(element))
        let done = "Changed the \(described(element)) of \(quoted(record.displayName)) (element id \(element.id))."
        return ToolReply(
            elementReceipt(done, record, element, notices: arguments.notices),
            objects: [object(record.head), object(element)])
    }

    func deletePersonElement(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let kind = try arguments.personElementKind()
        let elementID = try arguments.requiredString("element_id")
        let expected = try arguments.expectedName()
        try arguments.confirmation(for: "Deleting an element of a person")
        try requireAvailable()
        let before = try await person.read(id: id, includeVCard: false)
        concerning(object(before.head))
        guard let element = before.elements.first(where: { $0.kind == kind && $0.id == elementID }) else {
            throw ToolError.elementNotFound(elementID)
        }
        concerning(object(before.head), object(element))
        try requireName(expected, is: element.name, kind: "element")
        try await person.deleteElement(id: id, kind: kind, elementID: elementID)
        guard let record = await readBack(id) else {
            return ToolReply(
                unconfirmed(before.head, saved: "deleted \(kind.dictionaryName) \(elementID)", arguments),
                objects: [object(before.head), object(element)])
        }
        if record.elements.contains(where: { $0.kind == kind && $0.id == elementID }) {
            throw ToolError.writeNotApplied("the \(kind.dictionaryName) \(ToolStandard.echo(elementID)) is still among the person's \(kind.pluralName)")
        }
        let done = "Deleted the \(described(element)) of \(quoted(before.displayName)) (element id \(element.id)). This server cannot undo it."
        return ToolReply(
            elementReceipt(done, before, element, notices: arguments.notices),
            objects: [object(before.head), object(element)])
    }

    func changePersonMembership(_ arguments: Arguments, adding: Bool) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let groupID = try arguments.requiredString("group_id")
        let expected = adding ? nil : try arguments.expectedName()
        try requireAvailable()
        let head = try await person.head(id: id)
        concerning(object(head))
        let group = try await person.group(id: groupID)
        concerning(object(head), object(group))
        if let expected { try requireName(expected, is: head.name, kind: "person") }
        if adding {
            try await person.addToGroup(id: id, groupID: groupID)
        } else {
            try await person.removeFromGroup(id: id, groupID: groupID)
        }
        guard let record = await readBack(id) else {
            return ToolReply(
                unconfirmed(head, saved: "group \(quoted(group.name))", arguments),
                objects: [object(head), object(group)])
        }
        func key(_ identifier: String) -> String { identifier.split(separator: ":", maxSplits: 1).first.map(String.init) ?? identifier }
        let isMember = record.groups.contains { key($0.id) == key(groupID) }
        guard isMember == adding else {
            throw ToolError.writeNotApplied("the person is still \(isMember ? "" : "not ")in group \(ToolStandard.echo(groupID))")
        }
        let shown = record.groups.prefix(Configuration.groupsListed)
        let more =
            record.groups.count > shown.count
            ? ["Showing 1–\(shown.count) of \(record.groups.count) groups. \(ToolCatalog.getPersonName) returns them all."] : []
        let done =
            adding
            ? "Added \(quoted(record.displayName)) to the group \(quoted(group.name)), and read the person's groups back."
            : "Removed \(quoted(record.displayName)) from the group \(quoted(group.name)); the person is kept. The person's groups were read back."
        let fields: [String: Value] = [
            "person": ["id": .string(record.id), "name": .string(record.displayName)],
            "group": ["id": .string(group.id), "name": .string(group.name)],
            "groups": .array(shown.map { ["id": .string($0.id), "name": .string($0.name)] }),
        ]
        return ToolReply(
            ToolStandard.withNotices([done] + arguments.notices + more, Format.json(.object(fields))),
            objects: [object(record.head), object(group)])
    }
}
