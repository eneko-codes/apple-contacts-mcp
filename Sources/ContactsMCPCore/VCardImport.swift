import Foundation

public struct VCardImport: Sendable, Equatable {
    public var contacts: [ContactRecord]
    public var withoutTheirNote: [String]
    public var unreadCards: [Int]
    public var cardsInText: Int

    public init(contacts: [ContactRecord], withoutTheirNote: [String] = [], unreadCards: [Int] = [], cardsInText: Int? = nil) {
        self.contacts = contacts
        self.withoutTheirNote = withoutTheirNote
        self.unreadCards = unreadCards
        self.cardsInText = cardsInText ?? contacts.count + unreadCards.count
    }
}

enum VCardReport {

    static func cards(in text: String) -> [String] {
        var cards: [String] = []
        var open: [Substring]?
        for line in text.split(whereSeparator: \.isNewline) {
            switch String(line.reversed().drop { $0 == " " || $0 == "\t" }.reversed()).uppercased() {
            case "BEGIN:VCARD":
                if let unfinished = open { cards.append(unfinished.joined(separator: "\n")) }
                open = [line]
            case "END:VCARD":
                if var card = open {
                    card.append(line)
                    cards.append(card.joined(separator: "\n"))
                }
                open = nil
            default:
                open?.append(line)
            }
        }
        if let unfinished = open { cards.append(unfinished.joined(separator: "\n")) }
        return cards
    }

    static func notices(_ imported: VCardImport) -> [String] {
        var result: [String] = []
        if !imported.unreadCards.isEmpty {
            let positions = Format.few(imported.unreadCards.map(String.init), limit: Configuration.noticeItemsListed, quoted: false)
            result.append(
                "Card \(positions) of the \(imported.cardsInText) in the text could not be read by Contacts.framework, which gives no reason (a card with no name or no END:VCARD, for one): nothing was created for \(imported.unreadCards.count == 1 ? "it" : "them"). Every other card was read on its own and added."
            )
        }
        if !imported.withoutTheirNote.isEmpty {
            result.append(
                "These contacts were added without the NOTE of their card, which Contacts.framework cannot store without the notes entitlement: \(Format.few(imported.withoutTheirNote, limit: Configuration.noticeItemsListed, quoted: false)). \(ToolCatalog.updatePersonName) with note sets it."
            )
        }
        return result
    }
}
