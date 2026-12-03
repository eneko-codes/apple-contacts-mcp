import Foundation

public enum ContactsMCPServer {

    public static let name = "apple-contacts-mcp"
    public static let version = "1.0.0"

    /// Returned from `initialize`. It carries what per-tool descriptions cannot state
    /// once: that ids come from a search and are not durable, that every result is
    /// bounded and says how to get the rest, and that what this server is allowed to do
    /// is decided by the permission switches in the client, not by the code.
    public static let instructions = """
        Access to the macOS Contacts app through Contacts.framework.

        Workflow: search first with contacts_search and use the id it returns. Contacts \
        identifiers are not guessable and can change when an account is resynchronised, so \
        do not reuse one from an earlier conversation without looking it up again.

        contacts_list answers questions about the address book as a whole — how many \
        contacts there are, who is in a list — and contacts_list_lists shows the Lists and the \
        accounts they live in. contacts_get returns every field Contacts stores for one \
        person, including which Lists they belong to.

        RESULTS ARE BOUNDED. contacts_search, contacts_list and contacts_list_lists return one \
        page of rows in name order. When rows exist that a result does not hold, its first \
        lines say how many there are and the offset of the next page: pass limit and \
        offset. contacts_get returns a long record one window at a time: its first lines \
        give the character_offset of the rest, and max_characters sets the size of a \
        window. A write shows the start of the record it wrote; contacts_get reads the \
        rest. A limit, an offset or a window outside its range is moved to the nearest \
        allowed value, and the first lines say which was used. note replaces the whole \
        note, so read all of a long one before writing it back.

        A call that has not finished after \(ContactTools.defaultTimeout.components.seconds) \
        seconds is abandoned and answered with an error saying so. For a write the change \
        may still have been made: read the contact again before retrying.

        There are two permissions, and contacts_status reports both. Contacts covers \
        reading and most writing. Automation — permission to control Contacts.app — covers \
        what Contacts.framework cannot do from here: reading, searching and writing the \
        note field (every contacts_search reads every note), changing List membership on a \
        contact that has a note (either direction), and updating any other field on one. \
        The note field is a framework limitation with no workaround; the rest is because a \
        save touching a noted contact needs a key this server is not allowed to read, \
        regardless of what is changing. Without Automation a search still matches names, \
        phone numbers and email addresses, and says that notes were not searched.

        Contacts.app can accept a change and not save it, without any error — it does so \
        for every contact that Screen Time allows during downtime, whatever field is \
        changing. Every write through it is checked: a save that did not happen fails the \
        call, and its edit is discarded by quitting Contacts.app without saving, which is \
        only done when Contacts.app held no other unsaved changes. No write is made while \
        it already holds some; such a call is refused, notes read as unavailable meanwhile, \
        and contacts_status reports it. Only tell someone a change was made when the tool \
        call succeeded.

        contacts_create accepts lists and applies membership in the same save as the \
        creation — prefer that over a follow-up contacts_update_lists call when the \
        contact is new, since a just-created contact has nothing that reindex can trip \
        on.

        For annotating a person with a link, prefer urls with a descriptive label \
        ("GitHub", "Expediente"): labels are free text and work on every contact. \
        social_profiles also accepts any service name. Only instant_messages is \
        restricted, and only on a contact that has a note, where Contacts.app knows a \
        fixed set of services.

        contacts_delete is permanent and requires confirm=true. contacts_update_lists changes only membership \
        — removing someone from a list never deletes them. contacts_update reports each \
        touched list-type field's count before and after, since those fields replace \
        wholesale rather than merge.

        This server exposes the address book's full capability. What may be used at any \
        moment is decided by the permission switches in the client, not by this code.
        """

    /// Wires the catalogue to a store and serves stdio until the client disconnects.
    ///
    /// The store is a parameter so the whole server can be driven by a double. Nothing
    /// in this function reads an address book by itself.
    public static func run(
        store: any ContactStore = SystemContactStore(),
        configuration: Configuration = Configuration()
    ) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: ContactTools(store: store, configuration: configuration)))
    }

    public static func handler(tools: ContactTools) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools)
    }
}
