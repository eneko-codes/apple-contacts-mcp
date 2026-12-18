import Foundation

enum ListEdits {

    struct Entry<Value: Sendable & Equatable>: Sendable, Equatable {
        var identifier: String?
        var label: String?
        var value: Value
    }

    static func resolve<Value: Sendable & Equatable>(
        _ items: [LabeledValue<Value>], existing: [(identifier: String, label: String?)], name: String
    ) throws -> [Entry<Value>] {
        var named: Set<String> = []
        return try items.enumerated().map { index, item in
            let requested = item.label.map { $0.isEmpty ? nil : $0 }
            guard let identifier = item.identifier else {
                return Entry(identifier: nil, label: requested ?? nil, value: item.value)
            }
            guard let current = existing.first(where: { $0.identifier == identifier }) else {
                throw ToolError.badArgument(
                    name: "\(name)[\(index)].identifier", reason: "the contact has no entry with that identifier")
            }
            guard named.insert(identifier).inserted else {
                throw ToolError.badArgument(
                    name: "\(name)[\(index)].identifier", reason: "the list names that entry twice")
            }
            return Entry(identifier: identifier, label: requested ?? current.label, value: item.value)
        }
    }

    static func notices(edit: ContactEdit, before: ContactRecord, after: ContactRecord) -> [String] {
        var result: [String] = []
        func compare<Value>(_ name: String, _ given: [LabeledValue<Value>]?, _ old: [LabeledValue<Value>], _ new: [LabeledValue<Value>]) {
            guard given != nil else { return }
            let kept = Set(new.compactMap(\.identifier))
            let removed = old.compactMap { entry -> String? in
                guard let identifier = entry.identifier, !kept.contains(identifier) else { return nil }
                return "\(entry.localizedLabel ?? entry.label ?? "no label") (\(identifier))"
            }
            let tail = removed.isEmpty
                ? "none removed."
                : "removed, because the list did not name them by identifier: \(Format.few(removed, limit: Configuration.noticeItemsListed, quoted: false))."
            result.append("\(name) was replaced as a whole: \(old.count) before, \(new.count) after; \(tail)")
        }
        compare("phoneNumbers", edit.phoneNumbers, before.phoneNumbers, after.phoneNumbers)
        compare("emailAddresses", edit.emailAddresses, before.emailAddresses, after.emailAddresses)
        compare("urlAddresses", edit.urlAddresses, before.urlAddresses, after.urlAddresses)
        compare("contactRelations", edit.contactRelations, before.contactRelations, after.contactRelations)
        compare("postalAddresses", edit.postalAddresses, before.postalAddresses, after.postalAddresses)
        compare("socialProfiles", edit.socialProfiles, before.socialProfiles, after.socialProfiles)
        compare(
            "instantMessageAddresses", edit.instantMessageAddresses, before.instantMessageAddresses,
            after.instantMessageAddresses)
        compare("dates", edit.dates, before.dates, after.dates)
        return result
    }
}
