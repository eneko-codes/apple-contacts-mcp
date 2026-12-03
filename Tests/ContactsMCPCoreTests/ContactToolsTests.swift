import Foundation
import Testing

@testable import ContactsMCPCore

/// Drives the tool layer end to end against `FakeContactStore`. No test in this file
/// touches Contacts.framework, so the suite runs with no permissions and no address
/// book — which is the point.
@Suite("Tool dispatch")
struct ContactToolsTests {

    private func call(
        _ name: String, _ arguments: [String: Value] = [:],
        store: FakeContactStore = FakeContactStore(contacts: Fixtures.sample),
        configuration: Configuration = Configuration()
    ) async -> (text: String, isError: Bool) {
        let result = await ContactTools(store: store, configuration: configuration)
            .handle(.init(name: name, arguments: arguments))
        guard case .text(let text) = result.content.first else {
            return ("(no text content)", true)
        }
        return (text, result.isError)
    }

    // MARK: Catalogue

    @Test("Every tool has a unique name and a description")
    func catalogueIsWellFormed() {
        let names = ToolCatalog.all().map(\.name)
        #expect(names.count == Set(names).count)
        for tool in ToolCatalog.all() {
            #expect(tool.description?.isEmpty == false, "\(tool.name) has no description")
            #expect(tool.title?.isEmpty == false, "\(tool.name) has no title")
        }
    }

    /// A client treats an unannotated tool as write-capable and destructive. Reads
    /// must say otherwise, and the only destructive tool must admit it.
    @Test("Annotations match what each tool actually does")
    func annotationsAreHonest() {
        // Spelled out rather than derived from the naming convention: that convention
        // has its own test, and a new tool should have to declare here what it does
        // rather than inherit an answer from the shape of its name.
        let reads = [
            "contacts_status", "contacts_search", "contacts_list", "contacts_list_lists",
            "contacts_get",
        ]
        for tool in ToolCatalog.all() {
            if reads.contains(tool.name) {
                #expect(tool.annotations.readOnlyHint == true, "\(tool.name)")
            } else {
                #expect(tool.annotations.readOnlyHint == false, "\(tool.name)")
            }
            #expect(tool.annotations.destructiveHint == (tool.name == "contacts_delete"))
        }
    }

    @Test("Every tool name starts with the app")
    func namingConventionHolds() {
        for tool in ToolCatalog.all() {
            #expect(tool.name.hasPrefix("contacts_"), "\(tool.name)")
        }
    }

    /// Claude Desktop's schema sanitiser drops any property whose `type` is a union
    /// such as `["array", "null"]`, replacing the whole subtree with `{}`. The model
    /// then sees an untyped field and serialises an array to a string, which
    /// `Arguments` rejects. Text fields hid the problem because an untyped string is
    /// still sent as a string. Nothing downstream can catch this, so it is caught here.
    @Test("No property declares its type as a union")
    func schemasDeclareScalarTypes() {
        func walk(_ value: Value, path: String) {
            guard let node = value.objectValue else { return }
            if let declared = node["type"] {
                #expect(
                    declared.stringValue != nil,
                    "\(path): type must be a single string, not a union")
            }
            for (key, child) in node["properties"]?.objectValue ?? [:] {
                walk(child, path: "\(path).\(key)")
            }
            if let items = node["items"] { walk(items, path: "\(path)[]") }
            for (index, branch) in (node["anyOf"]?.arrayValue ?? []).enumerated() {
                walk(branch, path: "\(path)|anyOf[\(index)]")
            }
        }
        for tool in ToolCatalog.all() { walk(tool.inputSchema, path: tool.name) }
    }

    // MARK: Permissions

    @Test("A denied permission names the switch and where to find it")
    func deniedPermissionExplainsItself() async {
        let store = FakeContactStore(status: .denied, contacts: Fixtures.sample)
        let result = await call("contacts_search", ["query": .string("Aurora")], store: store)
        #expect(result.isError)
        #expect(result.text.contains("System Settings"))
        #expect(result.text.contains("apple-contacts-mcp"))
    }

    @Test("An undetermined permission is requested once, not reported as failure")
    func undeterminedTriggersRequest() async {
        let store = FakeContactStore(status: .notDetermined, contacts: Fixtures.sample)
        let result = await call("contacts_search", ["query": .string("Aurora")], store: store)
        #expect(store.accessRequests == 1)
        #expect(!result.isError)
    }

    @Test("contacts_status reports without needing permission")
    func statusWorksWhileDenied() async {
        let store = FakeContactStore(status: .denied)
        let result = await call("contacts_status", store: store)
        #expect(!result.isError)
        #expect(result.text.contains("DENIED"))
    }

    /// The tool you reach for when the others are refusing to work must not itself be
    /// the thing that changes the permission. It reports; it does not request. Every
    /// other tool requests on first use, which is what the next test pins.
    @Test("contacts_status never triggers the consent dialog")
    func statusDoesNotRequestAccess() async {
        let store = FakeContactStore(status: .notDetermined)
        let result = await call("contacts_status", store: store)
        #expect(store.accessRequests == 0)
        #expect(store.status == .notDetermined)
        // And it says which tool will ask, because "not requested yet" on its own leaves
        // the reader waiting for a dialog that this tool is never going to raise.
        #expect(result.text.contains("contacts_search"))
    }

    // MARK: Search

    @Test("Search prints one line per hit, each carrying its id")
    func searchListsHits() async {
        let result = await call("contacts_search", ["query": .string("Fictitious")])
        #expect(!result.isError)
        #expect(result.text.contains("id=id-aurora"))
        #expect(result.text.contains("id=id-basilio"))
        #expect(!result.text.contains("id=id-cecilia"))
    }

    /// A page that stops short must say so; otherwise it reads as the whole answer.
    @Test("A truncated page announces, before the rows, what it withheld")
    func truncationIsAnnounced() async {
        let result = await call(
            "contacts_search", ["query": .string("Fictitious"), "limit": .int(1)])
        #expect(result.text.hasPrefix("Showing 1–1 of 2 contacts. Pass offset=1 for the next page.\n\n"))
        #expect(result.text.contains("id=id-aurora"))
        #expect(!result.text.contains("id=id-basilio"))
    }

    @Test("No matches says so instead of returning an empty list")
    func emptySearchIsExplicit() async {
        let result = await call("contacts_search", ["query": .string("nobody")])
        #expect(!result.isError)
        #expect(result.text.contains("No contacts match"))
    }

    // MARK: Search in notes

    /// A card whose retired number and address live only in its note. Invented, like
    /// every other fixture.
    private static let notedStore = FakeContactStore(
        contacts: Fixtures.sample + [
            Fixtures.detail(
                id: "id-dolores", displayName: "Dolores Inventada",
                note: "Old: 7 Example Street, Example City\nOld mobile: +1 212 555 0144")
        ])

    @Test("A query that matches only a line of a note finds the contact, with that line")
    func searchFindsANoteLine() async {
        let result = await call(
            "contacts_search", ["query": .string("example street")], store: Self.notedStore)
        #expect(!result.isError)
        #expect(result.text.contains("id=id-dolores"))
        #expect(result.text.contains("\n  note: Old: 7 Example Street, Example City"))
        #expect(!result.text.contains("id=id-aurora"))
    }

    @Test("A query of digits alone finds a number written with spaces in a note")
    func searchMatchesNoteDigits() async {
        let result = await call(
            "contacts_search", ["query": .string("2125550144")], store: Self.notedStore)
        #expect(!result.isError)
        #expect(result.text.contains("id=id-dolores"))
        #expect(result.text.contains("\n  note: Old mobile: +1 212 555 0144"))
    }

    @Test("With the notes unavailable the search says so and matches no note")
    func searchWithoutNotesSaysSo() async {
        let store = FakeContactStore(
            automation: .denied, contacts: Self.notedStore.contacts)
        let result = await call(
            "contacts_search", ["query": .string("example street")], store: store)
        #expect(!result.isError)
        #expect(result.text.hasPrefix(ContactTools.notesNotSearched + "\n\n"))
        #expect(result.text.contains("contacts_status says which"))
        #expect(!result.text.contains("id=id-dolores"))
        #expect(!result.text.contains("\n  note: "))
    }

    @Test("While Contacts.app holds unsaved changes the notes are skipped, and the search says so")
    func searchSkipsNotesWhileUnsaved() async {
        let store = FakeContactStore(contacts: Self.notedStore.contacts)
        store.contactsAppUnsaved = true
        let result = await call(
            "contacts_search", ["query": .string("example street")], store: store)
        #expect(!result.isError)
        #expect(result.text.hasPrefix(ContactTools.notesNotSearched + "\n\n"))
        #expect(!result.text.contains("id=id-dolores"))
    }

    @Test("Consent not yet asked still searches the notes, as the real store raises the dialog")
    func searchReadsNotesBeforeConsentIsAsked() async {
        let store = FakeContactStore(automation: .notDetermined, contacts: Self.notedStore.contacts)
        let result = await call(
            "contacts_search", ["query": .string("example street")], store: store)
        #expect(result.text.contains("id=id-dolores"))
        #expect(!result.text.contains(ContactTools.notesNotSearched))
    }

    @Test("A contact found by its name and its note is listed once, with no note line")
    func nameAndNoteMatchIsOneRow() async {
        let store = FakeContactStore(contacts: [
            Fixtures.detail(
                id: "id-eloy", displayName: "Eloy Inventado", note: "Eloy Inventado, antiguo")
        ])
        let result = await call("contacts_search", ["query": .string("Eloy")], store: store)
        #expect(result.text.components(separatedBy: "id=id-eloy").count == 2)
        #expect(!result.text.contains("\n  note: "))
        #expect(result.text.hasPrefix("1 contact matching 'Eloy'"))
    }

    @Test("Rows found by a note are fetched by their ids, without reading the whole book again")
    func noteMatchesAreFetchedByID() async {
        let store = FakeContactStore(contacts: Self.notedStore.contacts)
        let result = await call(
            "contacts_search", ["query": .string("example street")], store: store)
        #expect(result.text.contains("id=id-dolores"))
        #expect(store.wholeBookReads == 0)
    }

    @Test("Only a query written like a phone number is compared by its digits alone")
    func digitsAloneOnlyForPhoneNumbers() {
        let note = "Old mobile: +1 212 555 0144"
        for query in ["2125550144", "+1 212-555-0144", "(212) 555.0144"] {
            #expect(NoteSearch.matchingLine(query, in: note) == note, "\(query)")
        }
        for query in ["ref 2125550144", "2125550144a", "2125"] {
            #expect(NoteSearch.matchingLine(query, in: note) == nil, "\(query)")
        }
        // Text that holds the query as written still matches, digits or not.
        #expect(NoteSearch.matchingLine("mobile: +1 212", in: note) == note)
    }

    @Test("A query that matches only names returns their rows and no note line")
    func searchByNameHasNoNoteLines() async {
        let result = await call(
            "contacts_search", ["query": .string("Fictitious")], store: Self.notedStore)
        let rows = Self.notedStore.contacts
            .filter { $0.organization == "Fictitious Ltd" }
            .map {
                ContactSummary(
                    id: $0.id, displayName: $0.displayName, organization: $0.organization,
                    phone: $0.phones.first?.value, email: $0.emails.first?.value)
            }
            .sorted(by: ContactTools.precedes)
        let expected = Format.contacts(
            rows, heading: Format.searchHeading(total: rows.count, query: "Fictitious"),
            none: "", total: rows.count, compact: false
        ).text
        #expect(result.text == expected)
    }

    @Test("A missing query is rejected by name")
    func missingQueryIsNamed() async {
        let result = await call("contacts_search")
        #expect(result.isError)
        #expect(result.text.contains("query"))
    }

    // MARK: Delete

    @Test("Delete without confirm=true changes nothing")
    func deleteRequiresConfirmation() async {
        let store = FakeContactStore(contacts: Fixtures.sample)
        let result = await call("contacts_delete", ["id": .string("id-aurora")], store: store)
        #expect(result.isError)
        #expect(result.text.contains("confirm=true"))
        #expect(store.deletedIDs.isEmpty)
        #expect(store.contacts == Fixtures.sample)
    }

    @Test("Delete describes what it removed and how to recreate it")
    func deleteIsAuditable() async {
        let store = FakeContactStore(contacts: Fixtures.sample)
        let result = await call(
            "contacts_delete", ["id": .string("id-aurora"), "confirm": .bool(true)], store: store)
        #expect(!result.isError)
        #expect(store.deletedIDs == ["id-aurora"])
        #expect(result.text.contains("Aurora Fakeperson"))
        #expect(result.text.contains("+1 212 555 0101"))
        #expect(result.text.contains("contacts_create("))
        #expect(result.text.contains("no longer exists"))
    }

    @Test("Deleting an unknown id explains that ids go stale")
    func deleteUnknownIsExplained() async {
        let result = await call(
            "contacts_delete", ["id": .string("does-not-exist"), "confirm": .bool(true)])
        #expect(result.isError)
        #expect(result.text.contains("contacts_search"))
    }

    // MARK: Create and update

    /// The description names the five fields one of which a contact needs; a middle name
    /// or a nickname alone is not one of them.
    @Test("Creating with no given name, family name, organization, phone or email is refused")
    func emptyCreateIsRejected() async {
        let unnamed: [[String: Value]] = [
            ["job_title": .string("Engineer")],
            ["middle_name": .string("Invented")],
            ["nickname": .string("Nobody")],
        ]
        for arguments in unnamed {
            let store = FakeContactStore()
            let result = await call("contacts_create", arguments, store: store)
            #expect(result.isError, "\(arguments)")
            #expect(result.text == ToolError.emptyContact.message, "\(arguments)")
            #expect(store.contacts.isEmpty, "\(arguments)")
        }
        let enough: [[String: Value]] = [
            ["given_name": .string("Invented")],
            ["family_name": .string("Notreal")],
            ["organization": .string("Fictitious Ltd")],
            ["phones": .array([.string("+1 212 555 0111")])],
            ["emails": .array([.string("nobody@fictitious.invalid")])],
        ]
        for arguments in enough {
            let store = FakeContactStore()
            let result = await call("contacts_create", arguments, store: store)
            #expect(!result.isError, "\(arguments)")
            #expect(store.contacts.count == 1, "\(arguments)")
        }
    }

    @Test("Create accepts phones as bare strings or as labelled objects")
    func createAcceptsBothPhoneShapes() async {
        let store = FakeContactStore()
        let result = await call(
            "contacts_create",
            [
                "given_name": .string("Dora"),
                "phones": .array([
                    .string("+1 212 555 0109"),
                    .object(["value": .string("+1 212 555 0110"), "label": .string("home")]),
                ]),
            ], store: store)
        #expect(!result.isError)
        #expect(store.contacts.first?.phones.count == 2)
        #expect(store.contacts.first?.phones.last?.label == "home")
    }

    @Test("An update naming no field is rejected rather than silently doing nothing")
    func emptyUpdateIsRejected() async {
        let result = await call("contacts_update", ["id": .string("id-aurora")])
        #expect(result.isError)
        #expect(result.text.contains("\"\""), "the message must show how to empty a field")
    }

    /// The distinction the whole `FieldEdit` type exists for.
    @Test("Emptying a field clears it; omitting it leaves the field alone")
    func emptyingClearsAndOmissionPreserves() async {
        let store = FakeContactStore(contacts: Fixtures.sample)
        _ = await call(
            "contacts_update", ["id": .string("id-aurora"), "organization": .string("")],
            store: store)
        let updated = store.contacts.first { $0.id == "id-aurora" }
        #expect(updated?.organization == "")
        #expect(updated?.givenName == "Aurora", "an omitted field must be left alone")
    }

    /// A client may send one even though the schema does not advertise it.
    @Test("An explicit null still clears a field")
    func nullStillClears() async {
        let store = FakeContactStore(contacts: Fixtures.sample)
        _ = await call(
            "contacts_update", ["id": .string("id-aurora"), "organization": .null], store: store)
        #expect(store.contacts.first { $0.id == "id-aurora" }?.organization == "")
    }

    @Test("An empty list empties the list rather than being ignored")
    func emptyListClearsTheList() async {
        let store = FakeContactStore(contacts: Fixtures.sample)
        _ = await call(
            "contacts_update", ["id": .string("id-aurora"), "phones": .array([])], store: store)
        #expect(store.contacts.first { $0.id == "id-aurora" }?.phones.isEmpty == true)
    }

    @Test("Update reports which fields moved")
    func updateNamesChangedFields() async {
        let result = await call(
            "contacts_update",
            ["id": .string("id-aurora"), "organization": .string("Other Fictitious")])
        #expect(result.text.contains("organization"))
    }

    /// Value lists replace wholesale, so a `relations` argument carrying one entry
    /// discards the others, and the record afterwards cannot show that. Aurora's fixture
    /// starts with no relations, so this pins the growth direction.
    @Test("Update reports a multi-value field's count before and after")
    func updateReportsMultiValueCountChange() async {
        let result = await call(
            "contacts_update",
            [
                "id": .string("id-aurora"),
                "relations": .array([
                    .object(["label": .string("sister"), "value": .string("Someone")]),
                    .object(["label": .string("brother"), "value": .string("Someone Else")]),
                ]),
            ])
        #expect(!result.isError)
        #expect(result.text.contains("relations: 0 → 2"))
    }

    /// A relation naming the contact itself is likely a mistake, not a rule violation —
    /// this server cannot know who anyone really is, so it warns rather than refuses.
    @Test("Update warns, but does not fail, when a relation names the contact itself")
    func updateWarnsOnSelfRelation() async {
        let result = await call(
            "contacts_update",
            [
                "id": .string("id-aurora"),
                "relations": .array([
                    .object(["label": .string("twin"), "value": .string("Aurora Fakeperson")])
                ]),
            ])
        #expect(!result.isError)
        #expect(result.text.contains("its own relation"))
    }

    // MARK: Photo write hardening

    /// The switch has to stop the write before it happens, not merely drop the
    /// argument: a caller who cannot tell "refused" from "there was nothing to change"
    /// would retry with the same photo_path and get the same silent no-op forever.
    @Test("contacts_create refuses photo_path when photo writes are disabled")
    func createRefusesPhotoWhenDisabled() async {
        let store = FakeContactStore()
        let result = await call(
            "contacts_create",
            ["given_name": .string("Zed"), "photo_path": .string("/tmp/whatever.jpg")],
            store: store,
            configuration: Configuration(disablePhotoWrites: true))
        #expect(result.isError)
        #expect(result.text.contains("Photo writes are disabled"))
        #expect(store.contacts.isEmpty, "the disabled write must not reach the store at all")
    }

    /// The guard is a single `photoPathEdit != .unchanged` check, so it must catch a
    /// clear ("" — "remove the photo") exactly as it catches a set to a real path; both
    /// are exercised here since they are the two ways `photo_path` can be non-absent.
    @Test("contacts_update refuses to set or clear photo_path when photo writes are disabled")
    func updateRefusesPhotoChangeWhenDisabled() async {
        let store = FakeContactStore(contacts: Fixtures.sample)
        let setResult = await call(
            "contacts_update",
            ["id": .string("id-aurora"), "photo_path": .string("/tmp/whatever.jpg")],
            store: store,
            configuration: Configuration(disablePhotoWrites: true))
        #expect(setResult.isError)
        #expect(setResult.text.contains("Photo writes are disabled"))

        let clearResult = await call(
            "contacts_update",
            ["id": .string("id-aurora"), "photo_path": .string("")],
            store: store,
            configuration: Configuration(disablePhotoWrites: true))
        #expect(clearResult.isError)
        #expect(clearResult.text.contains("Photo writes are disabled"))
    }

    @Test("contacts_create with photo_path still works when photo writes are not disabled")
    func createAllowsPhotoWhenNotDisabled() async {
        // Configuration() defaults to disablePhotoWrites == false: an install that never
        // touched the setting must see no change in behaviour.
        let result = await call(
            "contacts_create",
            ["given_name": .string("Zed"), "photo_path": .string("/tmp/whatever.jpg")])
        #expect(!result.isError)
    }

    // MARK: Unknown tool

    @Test("An unknown tool name is refused")
    func unknownToolIsRefused() async {
        let result = await call("contacts_delete_everything")
        #expect(result.isError)
        #expect(result.text == "'contacts_delete_everything' is not a tool of this server.")
    }
}
