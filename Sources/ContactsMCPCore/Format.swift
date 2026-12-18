import Foundation

public enum Format {

    static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text
    }

    static func text(_ text: String?) -> Value { text.map(Value.string) ?? .null }

    static func base64(_ data: Data?) -> Value { data.map { .string($0.base64EncodedString()) } ?? .null }

    static func value(_ components: DateComponents?) -> Value {
        guard let components else { return .null }
        var fields: [String: Value] = [:]
        if let calendar = components.calendar { fields["calendar"] = .string(calendarName(calendar.identifier)) }
        if let era = components.era { fields["era"] = .int(era) }
        if let year = components.year { fields["year"] = .int(year) }
        if let month = components.month { fields["month"] = .int(month) }
        if let day = components.day { fields["day"] = .int(day) }
        if let leap = components.isLeapMonth { fields["isLeapMonth"] = .bool(leap) }
        return .object(fields)
    }

    static func calendarName(_ identifier: Calendar.Identifier) -> String {
        switch identifier {
        case .gregorian: "gregorian"
        case .chinese: "chinese"
        case .hebrew: "hebrew"
        case .islamic: "islamic"
        default: "\(identifier)"
        }
    }

    private static func labeled<Value: Sendable & Equatable>(
        _ item: LabeledValue<Value>, _ render: (Value) -> ContactsMCPCore.Value
    ) -> ContactsMCPCore.Value {
        [
            "identifier": text(item.identifier), "label": text(item.label),
            "localizedLabel": text(item.localizedLabel), "value": render(item.value),
        ]
    }

    static func value(_ address: PostalAddressRecord) -> Value {
        [
            "street": .string(address.street), "subLocality": .string(address.subLocality),
            "city": .string(address.city), "subAdministrativeArea": .string(address.subAdministrativeArea),
            "state": .string(address.state), "postalCode": .string(address.postalCode),
            "country": .string(address.country), "isoCountryCode": .string(address.isoCountryCode),
        ]
    }

    static func value(_ profile: SocialProfileRecord) -> Value {
        [
            "urlString": .string(profile.urlString), "username": .string(profile.username),
            "userIdentifier": .string(profile.userIdentifier), "service": .string(profile.service),
        ]
    }

    static func value(_ message: InstantMessageRecord) -> Value {
        ["username": .string(message.username), "service": .string(message.service)]
    }

    static func texts(_ items: [LabeledValue<String>]) -> Value {
        .array(items.map { labeled($0) { .string($0) } })
    }

    static func value(_ contact: ContactRecord) -> Value {
        [
            "identifier": .string(contact.identifier), "displayName": .string(contact.displayName),
            "contactType": .string(contact.contactType.rawValue), "namePrefix": .string(contact.namePrefix),
            "givenName": .string(contact.givenName), "middleName": .string(contact.middleName),
            "familyName": .string(contact.familyName), "previousFamilyName": .string(contact.previousFamilyName),
            "nameSuffix": .string(contact.nameSuffix), "nickname": .string(contact.nickname),
            "organizationName": .string(contact.organizationName), "departmentName": .string(contact.departmentName),
            "jobTitle": .string(contact.jobTitle), "phoneticGivenName": .string(contact.phoneticGivenName),
            "phoneticMiddleName": .string(contact.phoneticMiddleName),
            "phoneticFamilyName": .string(contact.phoneticFamilyName),
            "phoneticOrganizationName": .string(contact.phoneticOrganizationName),
            "phoneNumbers": texts(contact.phoneNumbers), "emailAddresses": texts(contact.emailAddresses),
            "urlAddresses": texts(contact.urlAddresses), "contactRelations": texts(contact.contactRelations),
            "postalAddresses": .array(contact.postalAddresses.map { labeled($0, value) }),
            "socialProfiles": .array(contact.socialProfiles.map { labeled($0, value) }),
            "instantMessageAddresses": .array(contact.instantMessageAddresses.map { labeled($0, value) }),
            "birthday": value(contact.birthday), "nonGregorianBirthday": value(contact.nonGregorianBirthday),
            "dates": .array(contact.dates.map { labeled($0) { value($0) } }),
            "imageDataAvailable": .bool(contact.imageDataAvailable),
        ]
    }

    private static func clip(_ text: String) -> Value { .string(ToolError.clipped(text, to: Configuration.rowFieldWidth)) }

    private static func clipped(_ items: [LabeledValue<String>]) -> Value {
        .array(items.map { labeled($0) { clip($0) } })
    }

    static func row(_ contact: ContactRecord) -> Value {
        [
            "identifier": .string(contact.identifier), "displayName": clip(contact.displayName),
            "contactType": .string(contact.contactType.rawValue), "givenName": clip(contact.givenName),
            "familyName": clip(contact.familyName), "nickname": clip(contact.nickname),
            "organizationName": clip(contact.organizationName), "jobTitle": clip(contact.jobTitle),
            "phoneNumbers": clipped(contact.phoneNumbers), "emailAddresses": clipped(contact.emailAddresses),
        ]
    }

    static func compactRow(_ contact: ContactRecord) -> Value {
        [
            "identifier": .string(contact.identifier), "displayName": clip(contact.displayName),
            "contactType": .string(contact.contactType.rawValue),
        ]
    }

    static func cuts(_ contact: ContactRecord) -> Bool {
        let texts = [
            contact.displayName, contact.givenName, contact.familyName, contact.nickname, contact.organizationName,
            contact.jobTitle,
        ] + (contact.phoneNumbers + contact.emailAddresses).map(\.value)
        return texts.contains { $0.count > Configuration.rowFieldWidth }
    }

    static func clipNotice(_ contacts: [ContactRecord]) -> [String] {
        contacts.contains(where: cuts)
            ? [Notice.clipped(field: "A name, organization, job title, phone number or email address", width: Configuration.rowFieldWidth, tool: ToolCatalog.getName)]
            : []
    }

    static func value(_ container: ContainerRecord) -> Value {
        [
            "identifier": .string(container.identifier), "name": .string(container.name),
            "type": .string(container.type), "isDefault": .bool(container.isDefault),
        ]
    }

    static func value(_ group: GroupRecord) -> Value {
        [
            "identifier": .string(group.identifier), "name": .string(group.name),
            "containerIdentifier": text(group.containerIdentifier), "containerName": text(group.containerName),
        ]
    }

    static func value(_ event: ChangeEvent) -> Value {
        var fields: [String: Value] = ["type": .string(event.type)]
        if let contact = event.contact { fields["contact"] = row(contact) }
        if let identifier = event.contactIdentifier { fields["contactIdentifier"] = .string(identifier) }
        if let group = event.group { fields["group"] = value(group) }
        if let identifier = event.groupIdentifier { fields["groupIdentifier"] = .string(identifier) }
        if let identifier = event.containerIdentifier {
            fields["containerIdentifier"] = .string(identifier)
            fields["containerName"] = text(event.containerName)
        }
        if let member = event.member { fields["member"] = row(member) }
        if let subgroup = event.subgroup { fields["subgroup"] = value(subgroup) }
        return .object(fields)
    }

    static func value(_ person: PersonRecord) -> Value {
        var fields: [String: Value] = [
            "id": .string(person.id), "company": .bool(person.company), "birth_date": text(person.birthDate),
            "vcard": text(person.vcard),
            "groups": .array(person.groups.map { ["id": .string($0.id), "name": .string($0.name)] }),
        ]
        for property in PersonProperty.allCases {
            fields[property.rawValue] = person.values[property].map(Value.string) ?? .null
        }
        fields["name"] = .string(person.displayName)
        for kind in PersonElementKind.allCases {
            fields[kind.pluralName.replacingOccurrences(of: " ", with: "_")] = .array(
                person.elements.filter { $0.kind == kind }.map(value))
        }
        return .object(fields)
    }

    static func value(_ element: PersonElement) -> Value {
        var fields: [String: Value] = ["id": .string(element.id)]
        for (field, text) in element.fields { fields[field.rawValue] = .string(text) }
        return .object(fields)
    }

    static func few(_ names: [String], limit: Int, quoted: Bool = true) -> String {
        let shown = names.prefix(limit).map { quoted ? "'\(ToolStandard.echo($0))'" : ToolError.clipped($0, to: Configuration.rowFieldWidth) }
            .joined(separator: ", ")
        return names.count > limit ? "\(shown) and \(names.count - limit) more" : shown
    }
}
