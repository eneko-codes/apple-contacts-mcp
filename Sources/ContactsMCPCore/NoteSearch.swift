import Foundation

/// Matches a search query against the notes of the address book, one line at a time.
///
/// Retired phone numbers, emails and addresses are kept as lines of a card's note, so a
/// search has to find a card by one of those lines. Text is compared ignoring case and
/// diacritics. A query written like a phone number — digits, with nothing else but the
/// spaces and signs a number is written with — and holding at least `minimumDigits`
/// digits is also compared by its digits alone against the digits alone of each line, so
/// "2125550123" finds a line that reads "+1 (212) 555-0123".
enum NoteSearch {

    /// Below this, comparing digits alone would match nearly any note that holds a date.
    static let minimumDigits = 5

    /// What a phone number may be written with besides its digits.
    private static let phoneSigns = CharacterSet(charactersIn: " +-().")

    /// Each contact whose note matches, keyed by its identifier, with the first line of
    /// the note that matched.
    static func matches(_ query: String, in notes: [String: String]) -> [String: String] {
        notes.compactMapValues { matchingLine(query, in: $0) }
    }

    /// The first line of `note` that matches `query`, or nil when none does.
    static func matchingLine(_ query: String, in note: String) -> String? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let queryDigits = digits(of: text)
        let comparesDigits =
            queryDigits.count >= minimumDigits
            && text.unicodeScalars.allSatisfy {
                CharacterSet.decimalDigits.contains($0) || phoneSigns.contains($0)
            }
        for line in note.components(separatedBy: .newlines) {
            if line.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                return line
            }
            if comparesDigits, digits(of: line).contains(queryDigits) { return line }
        }
        return nil
    }

    private static func digits(of text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter(CharacterSet.decimalDigits.contains)))
    }
}
