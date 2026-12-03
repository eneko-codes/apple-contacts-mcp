import Foundation
import Synchronization
import Testing

@testable import ContactsMCPCore

/// The Contacts.app bridge, driven by a runner that stands in for `osascript`: it records
/// every script it is handed and answers the way Contacts.app would. No script here ever
/// reaches Contacts.app, and every identifier and note is invented.
@Suite("Contacts.app scripting")
struct ContactsAppScriptingTests {

    /// Records the scripts and answers each with `answer`.
    private final class FakeRunner: Sendable {
        private let scripts = Mutex<[String]>([])
        private let answer: @Sendable (String) throws -> String

        init(answer: @escaping @Sendable (String) throws -> String) {
            self.answer = answer
        }

        var received: [String] { scripts.withLock { $0 } }

        func run(_ script: String) throws -> String {
            scripts.withLock { $0.append(script) }
            return try answer(script)
        }
    }

    private struct ScriptFailed: Error {}

    private static func bridge(
        _ runner: FakeRunner, consent: AutomationConsent = .granted
    ) -> ContactsAppScripting {
        ContactsAppScripting(run: { try runner.run($0) }, consent: { consent })
    }

    /// What `readAllScript` prints for these contacts: the identifiers, then one record per
    /// contact, with the same separators it uses and the newline osascript adds after a
    /// returned string.
    private static func output(_ entries: [(id: String, note: String)]) -> String {
        ([entries.map(\.id).joined(separator: "\u{1F}")] + entries.map { "\($0.id)\u{1F}\($0.note)" })
            .joined(separator: "\u{1E}") + "\n"
    }

    /// Where each of `steps` first occurs in `script`, failing when one is missing.
    private static func positions(of steps: [String], in script: String) throws -> [String.Index] {
        try steps.map { step in try #require(script.range(of: step), "\(step)").lowerBound }
    }

    // MARK: Reading every note

    @Test("Every note is read by whole-book list reads in one script, never one contact at a time")
    func readAllUsesWholeBookListReads() throws {
        let runner = FakeRunner { _ in Self.output([("id-a", "Invented note")]) }
        _ = Self.bridge(runner).readAll()

        #expect(runner.received.count == 1)
        let script = try #require(runner.received.first)
        // Only identifiers and notes are asked for, each of the whole book at once.
        #expect(script.contains("set theIdentifiers to id of every person"))
        #expect(script.contains("set theNotes to note of every person"))
        let wholeBookReads = script.components(separatedBy: " of every person").count - 1
        let identifierOrNoteReads =
            script.components(separatedBy: "id of every person").count - 1
            + script.components(separatedBy: "note of every person").count - 1
        #expect(wholeBookReads == identifierOrNoteReads)
        // Asking for every property makes Contacts.app serialise photos and all.
        #expect(!script.contains("properties"))
        // A per-contact read names one person, or walks the people of the book.
        #expect(!script.contains("person id"))
        #expect(!script.contains(" in every person"))
        #expect(!script.contains("of oneCard"))
        // Refuse unsaved changes, read, read the identifiers again, leave Contacts.app,
        // check nothing moved, and only then zip the lists already read.
        let steps = try Self.positions(
            of: [
                "if unsaved then error", "set theIdentifiers to id of every person",
                "set theNotes to note of every person",
                "set identifiersAfter to id of every person", "end tell",
                "if theIdentifiers is not identifiersAfter", "repeat with", "end repeat",
            ], in: script)
        #expect(steps == steps.sorted())
    }

    @Test("Each identifier comes back with its own note, a missing one as empty")
    func readAllPairsIdentifiersWithNotes() {
        let runner = FakeRunner { _ in
            Self.output([
                ("id-a", "Invented line one\nInvented line two"),
                ("id-b", ""),
                ("id-c", "Old mobile: +1 212 555 0123"),
            ])
        }
        #expect(
            Self.bridge(runner).readAll() == [
                "id-a": "Invented line one\nInvented line two",
                "id-b": "",
                "id-c": "Old mobile: +1 212 555 0123",
            ])
    }

    @Test("A note ending in a blank line keeps it")
    func readAllKeepsTrailingBlankLines() {
        let runner = FakeRunner { _ in Self.output([("id-a", "Invented note\n")]) }
        #expect(Self.bridge(runner).readAll() == ["id-a": "Invented note\n"])
    }

    @Test("An address book with no contacts reads as no notes, not as a failure")
    func readAllOfAnEmptyBook() {
        let runner = FakeRunner { _ in "\n" }
        #expect(Self.bridge(runner).readAll() == [:])
    }

    @Test("A failed script, or output not in the script's shape, reads as unavailable")
    func readAllFailuresAreNil() {
        let failing = FakeRunner { _ in throw ScriptFailed() }
        #expect(Self.bridge(failing).readAll() == nil)

        let malformed: [String] = [
            // No identifier list, or a record with no separator.
            "id-a without a separator\n",
            // A record for an identifier the list does not hold.
            "id-a\u{1E}id-z\u{1F}Invented note\n",
            // Fewer records than identifiers.
            "id-a\u{1F}id-b\u{1E}id-a\u{1F}Invented note\n",
            // A record holding a second unit separator.
            "id-a\u{1E}id-a\u{1F}Invented\u{1F}note\n",
            // The same identifier twice.
            "id-a\u{1F}id-a\u{1E}id-a\u{1F}one\u{1E}id-a\u{1F}two\n",
        ]
        for output in malformed {
            let runner = FakeRunner { _ in output }
            #expect(Self.bridge(runner).readAll() == nil, "\(output.debugDescription)")
        }
    }

    /// A note holding a record or unit separator would otherwise end its record early or
    /// split it in three, and pair the rest of the book with the wrong notes.
    @Test("Separators inside a note are replaced in the script before they can move a boundary")
    func readAllNeutralisesSeparatorsInNotes() throws {
        let script = ContactsAppScripting.readAllScript
        let steps = try Self.positions(
            of: [
                "if theNote is missing value then set theNote to \"\"",
                "set theNote to my withoutSeparators(theNote, recordSeparator, fieldSeparator)",
                "set end of entries to (item entryNumber of theIdentifiers) & fieldSeparator & theNote",
                "on withoutSeparators(theText, recordSeparator, fieldSeparator)",
                "set AppleScript's text item delimiters to {recordSeparator, fieldSeparator}",
                "set AppleScript's text item delimiters to \" \"",
            ], in: script)
        #expect(steps == steps.sorted())

        // What osascript prints for a note that held "one␞two␟three" once the script has
        // replaced both separators: the neighbours keep their own notes.
        let runner = FakeRunner { _ in
            Self.output([("id-a", "Invented one two three"), ("id-b", "Invented note")])
        }
        #expect(
            Self.bridge(runner).readAll() == [
                "id-a": "Invented one two three", "id-b": "Invented note",
            ])
        // Had the separators reached the output, the parse refuses rather than mispairs.
        let raw = FakeRunner { _ in
            "id-a\u{1F}id-b\u{1E}id-a\u{1F}one\u{1E}two\u{1F}three\u{1E}id-b\u{1F}Invented note\n"
        }
        #expect(Self.bridge(raw).readAll() == nil)
    }

    @Test("A read that saw the address book change gives up rather than mispair notes")
    func readAllChecksTheOrderHeld() throws {
        let script = ContactsAppScripting.readAllScript
        let steps = try Self.positions(
            of: [
                "set theIdentifiers to id of every person", "set theNotes to note of every person",
                "set identifiersAfter to id of every person",
                "if theIdentifiers is not identifiersAfter",
                "error \(AppleScriptString.literal(ContactsAppScripting.addressBookChangedMarker))",
                "repeat with",
            ], in: script)
        #expect(steps == steps.sorted())
    }

    @Test("Denied Automation runs no script; consent not yet asked runs it, raising the dialog")
    func readAllConsent() {
        let denied = FakeRunner { _ in Self.output([("id-a", "Invented note")]) }
        #expect(Self.bridge(denied, consent: .denied).readAll() == nil)
        #expect(denied.received.isEmpty)

        for consent in [AutomationConsent.notDetermined, .unknown, .granted] {
            let runner = FakeRunner { _ in Self.output([("id-a", "Invented note")]) }
            #expect(Self.bridge(runner, consent: consent).readAll() == ["id-a": "Invented note"])
            #expect(runner.received.count == 1)
        }
    }

    // MARK: Writes

    /// The gate before a change and the check after the save are what keep a write that
    /// Contacts.app accepted but never saved from being reported as made.
    @Test("Every write refuses unsaved changes first and checks its own save afterwards")
    func writesAreGated() throws {
        let runner = FakeRunner { _ in "" }
        let bridge = Self.bridge(runner)
        try bridge.write("Invented note", id: "id-a")
        var changes = ContactChanges()
        changes.jobTitle = .set("Invented title")
        try bridge.update(id: "id-a", changes: changes)
        try bridge.changeMembership(contactID: "id-a", groupNamed: "Invented Kin", adding: true)

        #expect(runner.received.count == 3)
        for script in runner.received {
            // The gate, then the change, then the save, then the check that it saved.
            let lines = script.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            let gate = try #require(lines.firstIndex { $0.hasPrefix("if unsaved then error") })
            let change = try #require(
                lines.firstIndex { $0.hasPrefix("set note of") || $0.hasPrefix("set job title of") || $0.hasPrefix("add thePerson") })
            let save = try #require(lines.firstIndex(of: "save"))
            let check = try #require(lines.firstIndex(of: "if unsaved then"))
            let quit = try #require(lines.firstIndex(of: "quit saving no"))
            #expect(gate < change && change < save && save < check && check < quit)
            #expect(lines.filter { $0 == "save" }.count == 1)
        }
    }
}
