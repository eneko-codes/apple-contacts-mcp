import Foundation

public final class Arguments {
    private let values: [String: Value]

    public private(set) var notices: [String] = []

    public init(_ values: [String: Value]?) {
        self.values = values ?? [:]
    }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    func has(_ name: String) -> Bool { given(name) != nil }

    func requireNotBlank(_ name: String) throws {
        guard let raw = given(name) else { return }
        let blank = raw.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
            || raw.arrayValue?.allSatisfy({ $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }) == true
        if blank { throw ToolError.badArgument(name: name, reason: "it is empty") }
    }

    private static func text(_ raw: Value, _ name: String) throws -> String {
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func requiredString(_ name: String) throws -> String {
        guard let raw = given(name) else { throw ToolError.missingArgument(name) }
        let trimmed = try Self.text(raw, name)
        guard !trimmed.isEmpty else { throw ToolError.badArgument(name: name, reason: "it is empty") }
        return trimmed
    }

    public func optionalString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        let trimmed = try Self.text(raw, name)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func verbatimString(_ name: String) throws -> String {
        guard let raw = given(name) else { throw ToolError.missingArgument(name) }
        guard let text = raw.stringValue else { throw ToolError.badArgument(name: name, reason: "text was expected") }
        guard !text.isEmpty else { throw ToolError.badArgument(name: name, reason: "it is empty") }
        return text
    }

    public func editedString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        return try Self.text(raw, name)
    }

    public func bool(_ name: String, default fallback: Bool = false) throws -> Bool {
        guard let raw = given(name) else { return fallback }
        guard let flag = raw.boolValue else {
            throw ToolError.badArgument(name: name, reason: "true or false was expected")
        }
        return flag
    }

    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let raw = given(name) else { return fallback }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }

    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (limit: Int, offset: Int) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: Configuration.offsetRange)
        )
    }

    public func window() throws -> (characterOffset: Int, maxCharacters: Int) {
        (
            try int("character_offset", default: 0, in: Configuration.offsetRange),
            try int("max_characters", default: Configuration.defaultMaxCharacters, in: Configuration.maxCharactersRange)
        )
    }

    public func stringArray(_ name: String) throws -> [String]? {
        guard let raw = given(name) else { return nil }
        guard let entries = raw.arrayValue, entries.allSatisfy({ $0.stringValue != nil }) else {
            throw ToolError.badArgument(name: name, reason: "an array of text was expected")
        }
        return entries.compactMap(\.stringValue)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    public func optionalName(_ name: String, in names: [String]) throws -> String? {
        guard let text = try optionalString(name) else { return nil }
        guard names.contains(text) else {
            throw ToolError.badArgument(
                name: name, reason: "\"\(ToolStandard.echo(text))\" is not one of \(names.joined(separator: ", "))")
        }
        return text
    }

    public func transactionAuthor() throws -> String? {
        guard let author = try optionalString("transactionAuthor") else { return nil }
        guard author.count <= Configuration.transactionAuthorWidth else {
            throw ToolError.badArgument(
                name: "transactionAuthor", reason: "it is longer than \(Configuration.transactionAuthorWidth) characters")
        }
        return author
    }

    public func expectedName(_ name: String = "expected_name") throws -> String {
        guard let raw = given(name) else { throw ToolError.missingArgument(name) }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        return text
    }

    public func confirmation(for action: String) throws {
        guard try bool("confirm") else { throw ToolError.confirmationRequired(action: action) }
    }

    public func dateComponentsEdit(_ name: String, nonGregorian: Bool) throws -> FieldEdit<DateComponents> {
        guard let raw = given(name) else { return .unchanged }
        guard let fields = raw.objectValue else {
            throw ToolError.badArgument(name: name, reason: "an object was expected")
        }
        if fields.isEmpty { return .cleared }
        return .set(try Self.dateComponents(raw, name, nonGregorian: nonGregorian))
    }

    static let nonGregorianCalendars: [String: Calendar.Identifier] = [
        "chinese": .chinese, "hebrew": .hebrew, "islamic": .islamic,
    ]

    static func dateComponents(_ raw: Value, _ name: String, nonGregorian: Bool) throws -> DateComponents {
        let keys = ["calendar", "era", "year", "month", "day", "isLeapMonth"]
        guard let fields = raw.objectValue else {
            throw ToolError.badArgument(name: name, reason: "an object was expected")
        }
        if let stray = fields.keys.sorted().first(where: { !keys.contains($0) }) {
            throw ToolError.badArgument(
                name: name, reason: "'\(ToolStandard.echo(stray))' is not one of its keys: \(keys.joined(separator: ", "))")
        }
        func whole(_ key: String, in range: ClosedRange<Int>) throws -> Int? {
            guard let value = fields[key], !value.isNull else { return nil }
            guard let number = value.intValue, range.contains(number) else {
                throw ToolError.badArgument(
                    name: "\(name).\(key)", reason: "a whole number from \(range.lowerBound) to \(range.upperBound) was expected")
            }
            return number
        }
        let calendarName = try fields["calendar"].flatMap { $0.isNull ? nil : $0 }.map { value -> String in
            guard let text = value.stringValue else {
                throw ToolError.badArgument(name: "\(name).calendar", reason: "text was expected")
            }
            return text
        }
        var components = DateComponents()
        if nonGregorian {
            guard let calendarName, let identifier = nonGregorianCalendars[calendarName] else {
                throw ToolError.badArgument(
                    name: "\(name).calendar", reason: "pass one of \(nonGregorianCalendars.keys.sorted().joined(separator: ", "))")
            }
            components.calendar = Calendar(identifier: identifier)
            guard let year = try whole("year", in: 1...100_000), let month = try whole("month", in: 1...13),
                let day = try whole("day", in: 1...31)
            else {
                throw ToolError.badArgument(name: name, reason: "year, month and day are all needed")
            }
            components.year = year
            components.month = month
            components.day = day
            components.era = try whole("era", in: 0...1000)
            if let leap = fields["isLeapMonth"], !leap.isNull {
                guard let flag = leap.boolValue else {
                    throw ToolError.badArgument(name: "\(name).isLeapMonth", reason: "true or false was expected")
                }
                components.isLeapMonth = flag
            }
            return components
        }
        guard calendarName == nil || calendarName == "gregorian" else {
            throw ToolError.badArgument(name: "\(name).calendar", reason: "only gregorian, or nothing, is allowed here")
        }
        guard fields["era"] == nil, fields["isLeapMonth"] == nil else {
            throw ToolError.badArgument(name: name, reason: "era and isLeapMonth apply to non-Gregorian dates only")
        }
        guard let month = try whole("month", in: 1...12), let day = try whole("day", in: 1...31) else {
            throw ToolError.badArgument(name: name, reason: "month and day are needed; year is optional")
        }
        let year = try whole("year", in: 1...9999)
        let reference = Calendar(identifier: .gregorian)
        let probe = DateComponents(year: year ?? 2000, month: month, day: day)
        guard let date = reference.date(from: probe), reference.dateComponents([.year, .month, .day], from: date) == probe
        else {
            throw ToolError.badArgument(name: name, reason: "\(year.map { "\($0)-" } ?? "")\(month)-\(day) is not a day that exists")
        }
        components.month = month
        components.day = day
        components.year = year
        return components
    }

    private func labeledEntries(_ name: String) throws -> [(index: Int, fields: [String: Value])]? {
        guard let raw = given(name) else { return nil }
        guard let items = raw.arrayValue else { throw ToolError.badArgument(name: name, reason: "an array was expected") }
        return try items.enumerated().map { index, item in
            guard let fields = item.objectValue else {
                throw ToolError.badArgument(name: "\(name)[\(index)]", reason: "an object was expected")
            }
            let keys = ["identifier", "label", "localizedLabel", "value"]
            if let stray = fields.keys.sorted().first(where: { !keys.contains($0) }) {
                throw ToolError.badArgument(
                    name: "\(name)[\(index)]",
                    reason: "'\(ToolStandard.echo(stray))' is not one of its keys: \(keys.joined(separator: ", "))")
            }
            return (index, fields)
        }
    }

    private static func labelAndIdentifier(_ fields: [String: Value], _ path: String) throws -> (String?, String?) {
        func optionalText(_ key: String) throws -> String? {
            guard let value = fields[key], !value.isNull else { return nil }
            guard let text = value.stringValue else {
                throw ToolError.badArgument(name: "\(path).\(key)", reason: "text was expected")
            }
            return text
        }
        let identifier = try optionalText("identifier")
        return (identifier?.isEmpty == true ? nil : identifier, try optionalText("label"))
    }

    public func labeledTexts(_ name: String) throws -> [LabeledValue<String>]? {
        try labeledEntries(name)?.map { index, fields in
            let path = "\(name)[\(index)]"
            let (identifier, label) = try Self.labelAndIdentifier(fields, path)
            guard let text = fields["value"]?.stringValue,
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw ToolError.badArgument(name: "\(path).value", reason: "non-empty text was expected") }
            return LabeledValue(identifier: identifier, label: label, value: text)
        }
    }

    public func labeledAddresses(_ name: String) throws -> [LabeledValue<PostalAddressRecord>]? {
        let keys = ["street", "subLocality", "city", "subAdministrativeArea", "state", "postalCode", "country", "isoCountryCode"]
        return try labeledEntries(name)?.map { index, fields in
            let path = "\(name)[\(index)]"
            let (identifier, label) = try Self.labelAndIdentifier(fields, path)
            let parts = try Self.textObject(fields["value"], "\(path).value", keys: keys)
            let address = PostalAddressRecord(
                street: parts["street"] ?? "", subLocality: parts["subLocality"] ?? "", city: parts["city"] ?? "",
                subAdministrativeArea: parts["subAdministrativeArea"] ?? "", state: parts["state"] ?? "",
                postalCode: parts["postalCode"] ?? "", country: parts["country"] ?? "",
                isoCountryCode: parts["isoCountryCode"] ?? "")
            guard address != PostalAddressRecord() else {
                throw ToolError.badArgument(name: "\(path).value", reason: "every part of the address is empty")
            }
            return LabeledValue(identifier: identifier, label: label, value: address)
        }
    }

    public func labeledSocialProfiles(_ name: String) throws -> [LabeledValue<SocialProfileRecord>]? {
        let keys = ["urlString", "username", "userIdentifier", "service"]
        return try labeledEntries(name)?.map { index, fields in
            let path = "\(name)[\(index)]"
            let (identifier, label) = try Self.labelAndIdentifier(fields, path)
            let parts = try Self.textObject(fields["value"], "\(path).value", keys: keys)
            let profile = SocialProfileRecord(
                urlString: parts["urlString"] ?? "", username: parts["username"] ?? "",
                userIdentifier: parts["userIdentifier"] ?? "", service: parts["service"] ?? "")
            guard profile != SocialProfileRecord() else {
                throw ToolError.badArgument(name: "\(path).value", reason: "every part of the profile is empty")
            }
            return LabeledValue(identifier: identifier, label: label, value: profile)
        }
    }

    public func labeledInstantMessages(_ name: String) throws -> [LabeledValue<InstantMessageRecord>]? {
        try labeledEntries(name)?.map { index, fields in
            let path = "\(name)[\(index)]"
            let (identifier, label) = try Self.labelAndIdentifier(fields, path)
            let parts = try Self.textObject(fields["value"], "\(path).value", keys: ["username", "service"])
            guard let username = parts["username"], !username.isEmpty else {
                throw ToolError.badArgument(name: "\(path).value.username", reason: "non-empty text was expected")
            }
            return LabeledValue(
                identifier: identifier, label: label,
                value: InstantMessageRecord(username: username, service: parts["service"] ?? ""))
        }
    }

    public func labeledDates(_ name: String) throws -> [LabeledValue<DateComponents>]? {
        try labeledEntries(name)?.map { index, fields in
            let path = "\(name)[\(index)]"
            let (identifier, label) = try Self.labelAndIdentifier(fields, path)
            guard let value = fields["value"] else { throw ToolError.missingArgument("\(path).value") }
            return LabeledValue(
                identifier: identifier, label: label,
                value: try Self.dateComponents(value, "\(path).value", nonGregorian: false))
        }
    }

    private static func textObject(_ raw: Value?, _ name: String, keys: [String]) throws -> [String: String] {
        guard let fields = raw?.objectValue else { throw ToolError.badArgument(name: name, reason: "an object was expected") }
        if let stray = fields.keys.sorted().first(where: { !keys.contains($0) }) {
            throw ToolError.badArgument(
                name: name, reason: "'\(ToolStandard.echo(stray))' is not one of its keys: \(keys.joined(separator: ", "))")
        }
        var result: [String: String] = [:]
        for (key, value) in fields where !value.isNull {
            guard let text = value.stringValue else {
                throw ToolError.badArgument(name: "\(name).\(key)", reason: "text was expected")
            }
            result[key] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    static var contactPropertyNames: [(argument: String, keyPath: WritableKeyPath<ContactEdit, String?>)] { [
        ("namePrefix", \.namePrefix), ("givenName", \.givenName), ("middleName", \.middleName),
        ("familyName", \.familyName), ("previousFamilyName", \.previousFamilyName), ("nameSuffix", \.nameSuffix),
        ("nickname", \.nickname), ("organizationName", \.organizationName), ("departmentName", \.departmentName),
        ("jobTitle", \.jobTitle), ("phoneticGivenName", \.phoneticGivenName),
        ("phoneticMiddleName", \.phoneticMiddleName), ("phoneticFamilyName", \.phoneticFamilyName),
        ("phoneticOrganizationName", \.phoneticOrganizationName),
    ] }

    public func contactEdit(imageReader: (String, String) throws -> Data) throws -> ContactEdit {
        var edit = ContactEdit()
        for (argument, keyPath) in Self.contactPropertyNames {
            edit[keyPath: keyPath] = try editedString(argument)
        }
        if let name = try optionalName("contactType", in: ContactType.allCases.map(\.rawValue)) {
            edit.contactType = ContactType(rawValue: name)
        }
        edit.phoneNumbers = try labeledTexts("phoneNumbers")
        edit.emailAddresses = try labeledTexts("emailAddresses")
        edit.urlAddresses = try labeledTexts("urlAddresses")
        edit.contactRelations = try labeledTexts("contactRelations")
        edit.postalAddresses = try labeledAddresses("postalAddresses")
        edit.socialProfiles = try labeledSocialProfiles("socialProfiles")
        edit.instantMessageAddresses = try labeledInstantMessages("instantMessageAddresses")
        edit.dates = try labeledDates("dates")
        edit.birthday = try dateComponentsEdit("birthday", nonGregorian: false)
        edit.nonGregorianBirthday = try dateComponentsEdit("nonGregorianBirthday", nonGregorian: true)
        if let path = try editedString("imagePath") {
            guard !path.isEmpty else {
                throw ToolError.removalHasATool(what: "An empty imagePath", tool: ToolCatalog.deletePersonImageName)
            }
            edit.imageData = .set(try imageReader(path, "imagePath"))
        }
        return edit
    }

    public func personChanges(imageReader: (String, String) throws -> Data) throws -> PersonChanges {
        var changes = PersonChanges()
        for property in PersonProperty.writable {
            if property == .note {
                guard let raw = given("note") else { continue }
                guard let text = raw.stringValue else { throw ToolError.badArgument(name: "note", reason: "text was expected") }
                guard !text.isEmpty else {
                    throw ToolError.removalHasATool(what: "An empty note", tool: ToolCatalog.deletePersonNoteName)
                }
                changes.texts[.note] = text
            } else if let text = try editedString(property.rawValue) {
                changes.texts[property] = text
            }
        }
        changes.birthDate = try wholeYearDate("birth_date")
        if let path = try editedString("image_path") {
            guard !path.isEmpty else {
                throw ToolError.removalHasATool(what: "An empty image_path", tool: ToolCatalog.deletePersonImageName)
            }
            changes.image = .set(try imageReader(path, "image_path"))
        }
        return changes
    }

    private func wholeYearDate(_ name: String) throws -> FieldEdit<DateComponents> {
        let edit = try dateComponentsEdit(name, nonGregorian: false)
        if case .set(let components) = edit, components.year == nil {
            throw ToolError.badArgument(name: "\(name).year", reason: "Contacts.app's dictionary holds a date with its year: pass one")
        }
        return edit
    }

    public func personElementKind() throws -> PersonElementKind {
        let names = PersonElementKind.allCases.map(\.rawValue)
        guard let name = try optionalName("element", in: names), let kind = PersonElementKind(rawValue: name) else {
            throw ToolError.missingArgument("element")
        }
        return kind
    }

    static let elementArguments: [(name: String, field: PersonElementField)] = [
        ("label", .label), ("value", .value), ("date", .date), ("street", .street), ("city", .city), ("state", .state),
        ("zip", .zip), ("country", .country), ("country_code", .countryCode), ("service_type", .serviceType),
        ("user_name", .userName), ("service_name", .serviceName), ("user_identifier", .userIdentifier), ("url", .url),
    ]

    static let absentAddressParts = ["subLocality", "subAdministrativeArea"]

    public func elementFields(_ kind: PersonElementKind, creating: Bool) throws -> (fields: [PersonElementField: String], date: DateComponents?) {
        for part in Self.absentAddressParts where has(part) {
            throw ToolError.badArgument(
                name: part,
                reason: "Contacts.app's dictionary has no such part of an address, so it cannot be set here and no existing address is changed by this call; contacts_update_contact sets it on a contact that has no note")
        }
        var fields: [PersonElementField: String] = [:]
        var date: DateComponents?
        for (name, field) in Self.elementArguments where has(name) {
            guard kind.writableFields.contains(field) else {
                throw ToolError.badArgument(
                    name: name,
                    reason: "the dictionary's \(kind.dictionaryName) has no \(field.dictionaryName) to set; it takes \(kind.writableFields.map(\.rawValue).joined(separator: ", "))")
            }
            if field == .date {
                guard let raw = given(name) else { continue }
                let components = try Self.dateComponents(raw, name, nonGregorian: false)
                guard components.year != nil else {
                    throw ToolError.badArgument(name: "date.year", reason: "Contacts.app's dictionary holds a date with its year: pass one")
                }
                date = components
            } else if field == .serviceType {
                guard let type = try optionalString(name), instantMessageServiceTypes.contains(type) else {
                    throw ToolError.badArgument(name: name, reason: "pass one of \(instantMessageServiceTypes.joined(separator: ", "))")
                }
                fields[field] = type
            } else if let text = try editedString(name) {
                fields[field] = text
            }
        }
        if creating {
            for required in kind.requiredOnCreate {
                let present = required == .date ? date != nil : !(fields[required] ?? "").isEmpty
                guard present else {
                    throw ToolError.badArgument(
                        name: Self.elementArguments.first { $0.field == required }?.name ?? required.rawValue,
                        reason: "a new \(kind.dictionaryName) needs it")
                }
            }
            if fields.values.allSatisfy(\.isEmpty), date == nil {
                throw ToolError.nothingToUpdate
            }
        } else if fields.isEmpty, date == nil {
            throw ToolError.nothingToUpdate
        }
        return (fields, date)
    }
}
