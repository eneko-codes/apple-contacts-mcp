import Foundation

public enum ContactsMCPServer {

    public static let name = "apple-contacts-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Access to the macOS Contacts app by two routes with two vocabularies. Every tool description says which one it takes; do not mix them.

        Contacts.framework (every contacts_ tool except the person tools): camelCase names (CNContact's givenName, organizationName, phoneNumbers, postalAddresses, CNGroup's name, CNContainer's identifier), ids called identifier, enumerations by their Swift case names. Groups are addressed by identifier; two groups can share a name. Contacts takes one predicate at a time.

        Contacts.app's scripting dictionary, through Apple events (contacts_get_person, contacts_update_person, the three contacts_*_person_element tools and the two person-group tools): names with underscores (first_name, birth_date, note, element, element_id, group_id), ids called id. Contacts.framework cannot read the note or save a contact that has one; these tools can. They change one property or one element at a time, by id, and never replace a list. Contacts.app must be running: this server never launches it.

        Every result shows the name a person knows beside each identifier. Deleting a contact, a group or an element needs expected_name, the present name, and confirm=true; taking a person or a subgroup out of a group needs expected_name; replacing a note needs both. A name that differs is refused with both names.

        Lists come in pages and a record in windows of \(Configuration.defaultMaxCharacters) characters; each result says in its first lines what it left out and what to pass for the rest. A call that has not finished after \(Configuration.callTimeout.components.seconds) seconds is abandoned; for a tool that writes, the change may still have been made.

        Images are read only from ~/Downloads. vCards are text in and out; no file is written.
        """

    public static func run(
        store: any ContactStore = SystemContactStore(), person: (any PersonStore)? = nil
    ) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: ContactTools(store: store, person: person), log: CallLog(server: name).append))
    }

    public static func handler(tools: ContactTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
