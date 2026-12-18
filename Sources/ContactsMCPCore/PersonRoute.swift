import Foundation

enum PersonRoute {

    static let properties: [String: String] = [
        "namePrefix": "title", "givenName": "first_name", "middleName": "middle_name", "familyName": "last_name",
        "previousFamilyName": "maiden_name", "nameSuffix": "suffix", "nickname": "nickname",
        "organizationName": "organization", "departmentName": "department", "jobTitle": "job_title",
        "phoneticGivenName": "phonetic_first_name", "phoneticMiddleName": "phonetic_middle_name",
        "phoneticFamilyName": "phonetic_last_name", "birthday": "birth_date", "imagePath": "image_path",
    ]

    static let elements: [String: PersonElementKind] = [
        "phoneNumbers": .phone, "emailAddresses": .email, "urlAddresses": .url, "postalAddresses": .address,
        "instantMessageAddresses": .instantMessage, "socialProfiles": .socialProfile, "contactRelations": .relatedName,
        "dates": .customDate,
    ]

    static let withoutRoute = ["contactType", "nonGregorianBirthday", "phoneticOrganizationName"]

    static let ignored = ["identifier", "transactionAuthor"]

    static func advice(forArguments names: [String]) -> String {
        let fields = names.filter { !ignored.contains($0) }.sorted()
        let lines = fields.map { name -> String in
            if let property = properties[name] {
                let year = name == "birthday" ? " (the dictionary's date needs a year)" : ""
                return "\(name): \(ToolCatalog.updatePersonName) with \(property)\(year)"
            }
            if let kind = elements[name] {
                return "\(name): \(ToolCatalog.createPersonElementName), \(ToolCatalog.updatePersonElementName) or \(ToolCatalog.deletePersonElementName) with element=\(kind.rawValue)"
            }
            return "\(name): no tool changes it while the contact has a note"
        }
        return lines.isEmpty ? ToolCatalog.updatePersonName : lines.joined(separator: "; ")
    }
}
