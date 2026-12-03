import Foundation

/// Every failure a tool can report. The messages are the product: a permission error
/// that does not say which switch to flip costs the reader a web search.
public enum ToolError: Error, Equatable {
    case notAuthorized(ContactsAuthorization)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case unknownTool(String)
    case notFound(id: String)
    case listNotFound(String)
    case confirmationRequired(action: String)
    case emptyContact
    case nothingToUpdate
    case emptyListChange
    case storeFailure(String)
    case noteFailure(String)
    /// Contacts.app already held unsaved changes, so the call was refused untouched.
    case contactsAppUnsaved
    /// This call's own save did not happen; its edit was discarded by quitting Contacts.app.
    case contactsAppSaveFailed
    case photoWritesDisabled
    /// The call passed its deadline. `wrote` says whether the tool can change the address
    /// book, because then the work that was left running may still do so.
    case timedOut(seconds: Int, wrote: Bool)

    /// How much of a text that Contacts or Contacts.app wrote one message repeats, in
    /// UTF-16 units, the way `ToolStandard.longestError` is counted. Their errors can run
    /// to a Core Data stack trace; the longest fixed message plus this stays well inside
    /// the longest error.
    static let detailLimit = 4_000

    /// The share of `detailLimit` one diagnostic may take where a message joins two of
    /// them, so that what follows them (which fields were not applied) is never cut off.
    static let diagnosticLimit = 1_500

    /// `text` cut to `limit` UTF-16 units without splitting a character, saying how much
    /// was left out.
    static func clipped(_ text: String, to limit: Int = detailLimit) -> String {
        guard text.utf16.count > limit else { return text }
        var kept = ""
        var units = 0
        for character in text {
            units += character.utf16.count
            if units > limit { break }
            kept.append(character)
        }
        return kept + "… (\(text.count - kept.count) more characters not shown)"
    }

    public var message: String {
        switch self {
        case .notAuthorized(let status):
            return Self.authorizationMessage(status)

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .timedOut(let seconds, let wrote):
            guard wrote else {
                return """
                    The call did not finish within \(seconds) seconds and was abandoned. \
                    Nothing was changed.

                    Contacts or Contacts.app may not be answering, or a macOS permission \
                    dialog may be waiting for an answer at the Mac; contacts_status reports \
                    the permissions. Try again, and ask for less if it happens twice: a \
                    name, a phone number or an email address in contacts_search, or one \
                    List in contacts_list.
                    """
            }
            return """
                The call did not finish within \(seconds) seconds, so its outcome is not known.

                It was abandoned, not undone: a change it had already handed to Contacts or \
                Contacts.app may still have been made, in whole or in part. Read the contact \
                with contacts_get before trying again. contacts_status says whether a \
                permission is still to be granted at the Mac and whether Contacts.app is \
                holding unsaved changes.
                """

        case .notFound(let id):
            return """
                No contact exists with id '\(ToolStandard.echo(id))'.

                Contacts identifiers change when an account is resynchronised. Look the
                contact up again with contacts_search instead of reusing an earlier id.
                """

        case .listNotFound(let reference):
            return """
                No list called '\(ToolStandard.echo(reference))' exists.

                Call contacts_list_lists to see the lists and the accounts they belong to. A
                list can be named by its exact name or by its id.
                """

        case .confirmationRequired(let action):
            return """
                \(action) requires confirm=true.

                This is destructive. Call again with confirm=true only if you really mean
                to delete it.
                """

        case .emptyContact:
            return
                "A contact needs at least a given name, family name, organization, phone or email."

        case .nothingToUpdate:
            return """
                No field to change was given.

                Pass a field with a value to set it, "" to empty a text field, or [] to
                empty a list. Omitting a field leaves it untouched.
                """

        case .emptyListChange:
            return """
                No list to add to or remove from was given.

                Pass add=["Family"], remove=["Work"], or both. Call contacts_list_lists to see
                what exists.
                """

        case .storeFailure(let detail):
            return "Contacts returned an error: \(Self.clipped(detail))"

        case .photoWritesDisabled:
            return """
                Photo writes are disabled on this server.

                photo_path was present in this call, but the person who installed this \
                extension turned on "Disallow photo writes" — no call, including this one, \
                may set or clear a contact's photo while that is on. Every other field \
                is unaffected.
                """

        case .noteFailure(let detail):
            return """
                The note could not be written, so nothing was changed.

                Notes are the one field this server reaches through Contacts.app rather
                than through Contacts.framework, and that needs its own permission:
                  System Settings → Privacy & Security → Automation → "apple-contacts-mcp"
                  → enable "Contacts"

                Contacts.app said: \(Self.clipped(detail))
                """

        case .contactsAppUnsaved:
            return """
                Nothing was changed: Contacts.app is holding changes it has not saved, and \
                this server will not add to them.

                Contacts.app saves every pending change at once, so writing through it now \
                could also write stale copies of other contacts.

                """ + Self.unsavedChangesConsequence

        case .contactsAppSaveFailed:
            return """
                The change was not saved, so nothing was changed.

                Contacts.app accepted the edit, but its save did nothing and raised no error. \
                Contacts.app was then quit without saving to discard that edit — it held no \
                other unsaved changes beforehand — so nothing is left pending and later \
                writes are unaffected.

                The known cause is a contact that Screen Time allows during downtime \
                (Screen Time's communication limits): every save through Contacts.app that \
                touches such a contact fails this way, whatever field is changing. To change \
                this contact, take it off that allowed list, make the change and add it \
                back — or edit it by hand in Contacts.app or on iCloud.com, which is not \
                affected.
                """
        }
    }

    /// The two Contacts.app save-state failures. Their messages are complete as they
    /// stand; wrapping them in another explanation — Automation, a framework error —
    /// would send the reader after the wrong cause.
    var isContactsAppSaveState: Bool {
        self == .contactsAppUnsaved || self == .contactsAppSaveFailed
    }

    /// Shared by the refusal and by `contacts_status`, so the two cannot drift apart on
    /// what is blocked and who resolves it.
    static let unsavedChangesConsequence = """
        While Contacts.app holds unsaved changes, notes cannot be read or written here, \
        and neither can other fields or List membership on a contact that has a note. \
        Everything else still works. Quitting Contacts.app discards those changes, so \
        resolving it is for the person at this Mac to decide, not something to do on \
        their behalf.
        """

    /// The one message worth writing carefully: it is what the reader sees the first
    /// time the server is wired up, and it names both the switch and its location.
    static func authorizationMessage(_ status: ContactsAuthorization) -> String {
        switch status {
        case .authorized:
            return "Contacts access granted."

        case .notDetermined:
            return """
                No Contacts access: macOS has not asked yet.

                contacts_status will not bring up the dialog — it reports the permission
                rather than requesting it, which is the point of having it. Any other tool
                requests: call contacts_search, and macOS should ask.

                If a tool has already asked and the status is still this, the binary is not
                a TCC subject at all and no dialog will ever appear. Two causes, both
                silent, checked against the binary path printed above:

                  # Linker-signed means "signed by nobody": no designated requirement, so
                  # nothing is ever logged and no prompt is shown. Every swift build
                  # produces one; scripts/pack.sh re-signs.
                  codesign -dv <binary> 2>&1 | grep flags

                  # No embedded usage description means there is nothing to show.
                  otool -P <binary> | grep NSContactsUsageDescription
                """

        case .denied:
            return """
                No Contacts access: it is denied.

                Grant it in:
                  System Settings → Privacy & Security → Contacts → enable "apple-contacts-mcp"

                Then restart Claude Desktop: the permission is resolved when the process
                starts.
                """

        case .restricted:
            return """
                No Contacts access: restricted by a system policy (parental controls or a
                device management profile).

                This cannot be granted from System Settings; the policy imposing it has to
                be lifted.
                """
        }
    }

    /// Explains the second privacy gate.
    ///
    /// Notes are unreachable through Contacts.framework — the entitlement they require
    /// cannot be carried by a command-line binary at all — so they come from
    /// Contacts.app over Apple events, and that is governed by Automation rather than
    /// by Contacts. The same gate covers searching notes and any write to a contact that
    /// has a note. Somebody who has already granted Contacts access and still cannot see
    /// a note is looking at the wrong pane, so the message names the right one.
    static func automationMessage(_ consent: AutomationConsent) -> String {
        switch consent {
        case .granted:
            return """
                Contacts.app automation granted (this is what reads, searches and writes \
                notes, and writes to a contact that has a note).
                """

        case .denied:
            return """
                Notes unavailable: permission to control Contacts.app is denied, so notes \
                are neither read, searched nor written, and no field or List membership of \
                a contact that has a note can change.

                Grant it in:
                  System Settings → Privacy & Security → Automation → "apple-contacts-mcp"
                  → enable "Contacts"

                Everything else is unaffected.
                """

        case .notDetermined:
            return """
                Notes: macOS has not yet asked whether this server may control
                Contacts.app. The first tool call that needs a note — a search, a read, or
                a write to a contact that has one — will bring up the dialog.
                """

        case .unknown:
            return """
                Notes: Contacts.app is not running, so macOS will not say whether
                automation is permitted without launching it. Reading a note will launch
                it and settle the question.
                """
        }
    }
}
