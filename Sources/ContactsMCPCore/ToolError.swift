import Foundation

public enum ContactsAuthorization: Sendable, Equatable {
    case notDetermined
    case restricted
    case denied
    case authorized

    public var isUsable: Bool { self == .authorized }

    public var name: String {
        switch self {
        case .notDetermined: "notDetermined"
        case .restricted: "restricted"
        case .denied: "denied"
        case .authorized: "authorized"
        }
    }
}

public enum ToolError: Error, Equatable {
    case notAuthorized(ContactsAuthorization)
    case notAvailable(ContactsAppAvailability)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case unknownTool(String)
    case unknownArgument(name: String, tool: String, taken: [String])
    case contactNotFound(String)
    case groupNotFound(String)
    case containerNotFound(String)
    case personNotFound(String)
    case elementNotFound(String)
    case confirmationRequired(action: String)
    case nothingToUpdate
    case storeFailure(String)
    case contactHasNote(detail: String, use: String)
    case writeNotApplied(String)
    case nameMismatch(kind: String, expected: String, present: String)
    case replacementNeedsName(what: String)
    case removalHasATool(what: String, tool: String)
    case folderRefused(reason: String)
    case aliasNotFollowed(FinderAlias.Problem)
    case contactsEventFailed(number: Int, text: String, timedOut: Bool, mayHaveChanged: Bool)
    case readFailed(property: String, number: Int, detail: String?)
    case unexpectedReply(property: String, found: String)
    case emptyIdentifier(what: String)
    case madeWithoutIdentifier(what: String)
    case contactsAppUnsaved
    case contactsAppSaveFailed
    case timedOut(seconds: Int, wrote: Bool)

    static let detailWidth = 300

    static func refused(path: String, folders: ChosenFolders) -> ToolError {
        .folderRefused(reason: folders.refusal(path: path, prefix: "contacts"))
    }

    public var message: String {
        switch self {
        case .notAuthorized(let status):
            return Self.authorizationMessage(status)

        case .notAvailable(let state):
            return Self.availabilityMessage(state)

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .unknownArgument(let name, let tool, let taken):
            let list = taken.isEmpty ? "It takes no arguments." : "It takes: \(taken.joined(separator: ", "))."
            return "'\(ToolStandard.echo(name))' is not an argument of \(tool). \(list)"

        case .contactNotFound(let identifier):
            return """
                No contact has identifier '\(ToolStandard.echo(identifier))'.

                contacts_search_contacts finds contacts and gives each identifier. A unified \
                contact can have a different identifier than the contact it unifies: to change, delete or add \
                to a group a stored contact, search with unifyResults=false and pass that identifier.
                """

        case .groupNotFound(let identifier):
            return """
                No group has identifier '\(ToolStandard.echo(identifier))'.

                contacts_list_groups lists every group with its identifier.
                """

        case .containerNotFound(let identifier):
            return """
                No container has identifier '\(ToolStandard.echo(identifier))'.

                contacts_list_containers lists every container with its identifier.
                """

        case .personNotFound(let identifier):
            return """
                Contacts.app has no person with id '\(ToolStandard.echo(identifier))'.

                Pass the identifier contacts_search_contacts gives, or Contacts.app's own id for the person.
                """

        case .elementNotFound(let identifier):
            return """
                Contacts.app's person has no such element: '\(ToolStandard.echo(identifier))'.

                contacts_get_person returns every element with its id. It is Contacts.app's own id, not the identifier of an entry in contacts_get_contact.
                """

        case .confirmationRequired(let action):
            return """
                \(action) requires confirm=true.

                It cannot be undone. Call again with confirm=true only if that is meant.
                """

        case .nothingToUpdate:
            return """
                No property was given. Pass at least one with a value. On a change, a property left out stays as it is.
                """

        case .storeFailure(let detail):
            return "Contacts returned an error: \(Self.clipped(detail, to: Configuration.storeFailureWidth))"

        case .contactHasNote(let detail, let use):
            return """
                Contacts could not save (\(Self.clipped(detail, to: Configuration.storeFailureWidth))). \
                Nothing was changed.

                This is the error Contacts gives when the contact has a note, which this server cannot save through Contacts.framework: \
                saving rebuilds the contact's search index, which reads the note, and reading the note needs the \
                com.apple.developer.contacts.notes entitlement, which needs a provisioning profile this binary does not carry.

                Use \(use) instead. The person tools go through Contacts.app, which can save a contact that has a note.
                """

        case .writeNotApplied(let detail):
            return """
                Contacts accepted the change but reading it back shows it did not happen: \(detail)

                Nothing is known to have changed. Read the record again before retrying.
                """

        case .nameMismatch(let kind, let expected, let present):
            let whole =
                present.count > ToolStandard.echoWidth
                ? "the name is cut here at \(ToolStandard.echoWidth) characters, so pass the whole one from a result that shows the object"
                : "pass the name shown here"
            return """
                The \(kind) is named '\(ToolStandard.echo(present))', not '\(ToolStandard.echo(expected))'. Nothing was changed.

                expected_name is compared ignoring letter case and surrounding spaces. If the identifier is the one meant, \(whole); if not, look for the right object again.
                """

        case .replacementNeedsName(let what):
            return """
                Setting \(what) replaces whatever is there now (a list the whole list, the image the whole picture, the note the whole note), so expected_name and confirm=true are required with it.

                Pass the present name as expected_name, together with confirm=true. Nothing was changed.
                """

        case .removalHasATool(let what, let tool):
            return """
                \(what) would delete data of the contact. Nothing was changed.

                Only \(tool) deletes it, so that the client can switch deletion off by itself. This tool adds and changes.
                """

        case .aliasNotFollowed(let problem):
            return FinderAlias.explanation(of: problem, chooser: "contacts" + ChosenFolders.toolSuffix)

        case .folderRefused(let reason):
            return "\(reason) Nothing was changed."

        case .contactsEventFailed(let number, let text, let timedOut, let mayHaveChanged):
            let what =
                timedOut
                ? "Contacts.app did not answer an Apple event in time (error \(number))."
                : "Contacts.app failed an Apple event (error \(number)\(text.isEmpty ? "" : ": " + Self.clipped(text, to: Self.detailWidth)))."
            let effect =
                mayHaveChanged
                ? "The change may still have been made: read the person again with contacts_get_person before repeating anything."
                : "Nothing was changed: this call only reads."
            return "\(what)\n\n\(effect)"

        case .readFailed(let property, let number, let detail):
            let reason = detail.flatMap { $0.isEmpty ? nil : ": " + Self.clipped($0, to: Self.detailWidth) } ?? ""
            return """
                Contacts.app could not read '\(ToolStandard.echo(property))' (error \(number))\(reason).

                The read failed, so the value is neither empty nor missing: it is unknown. A read changes nothing; if this followed a change, the change may have been made, so read the person again before repeating it.
                """

        case .unexpectedReply(let property, let found):
            return """
                Contacts.app answered '\(ToolStandard.echo(property))' with \(ToolStandard.echo(found)) where another type was expected, so the answer was refused instead of being guessed at.

                If this followed a change, the change may have been made: read the person again before repeating it.
                """

        case .emptyIdentifier(let what):
            return """
                Contacts.app returned no \(ToolStandard.echo(what)) where one must exist, so the answer was refused instead of being shown with an empty value.

                Nothing was changed by this call. Contacts.app may be busy or the object may have gone: try again.
                """

        case .madeWithoutIdentifier(let what):
            return """
                Contacts.app was asked to make the \(what) but did not return an identifier for it, so it may exist.

                Read the person with contacts_get_person before trying again, so a second one is not made.
                """

        case .contactsAppUnsaved:
            return """
                Contacts.app holds unsaved changes, so nothing is read or written through it.

                Its save writes every pending change at once, and what it reads back while changes \
                are pending is its own unsaved model. Save or discard them in Contacts.app, then \
                call again.
                """

        case .contactsAppSaveFailed:
            return """
                Contacts.app accepted the change and did not save it. The edit was discarded by \
                quitting Contacts.app without saving; nothing was changed.

                Contacts.app does this for every contact Screen Time allows during downtime, \
                whatever field is changing. Contacts.app is no longer running: if the tool workspace_open_application is available, call it with bundleIdentifier com.apple.AddressBook before the next call.
                """

        case .timedOut(let seconds, let wrote):
            let write =
                wrote
                ? " A write that was abandoned may still have been made: read the record again before repeating it."
                : " Call again; where the tool takes a predicate or a limit, a narrower call is faster."
            return """
                The call did not finish within \(seconds) seconds and was abandoned.

                If macOS is showing a dialog asking for access to Contacts, answer it and call again.\(write)
                """
        }
    }

    static func clipped(_ text: String, to width: Int) -> String {
        text.count > width ? String(text.prefix(width)) + "…" : text
    }

    static func availabilityMessage(_ state: ContactsAppAvailability) -> String {
        switch state {
        case .ready:
            return "Contacts.app is running and automation is permitted."

        case .notInstalled:
            return """
                Contacts.app was not found on this Mac.

                The person tools drive the Contacts app through Apple events; without it there is nothing to talk to.
                """

        case .notRunning:
            return """
                Contacts.app is not running.

                This server never launches it. If the tool workspace_open_application is available, call it with bundleIdentifier com.apple.AddressBook and repeat this call; otherwise ask the person to open Contacts.
                """

        case .consentNotGranted:
            return """
                Automation permission for Contacts.app has not been granted yet.

                macOS raises the dialog the first time this server sends an Apple event. Call a person tool and approve "apple-contacts-mcp wants to control Contacts".
                """

        case .automationDenied:
            return """
                Automation permission for Contacts.app is denied.

                Grant it in System Settings → Privacy & Security → Automation → apple-contacts-mcp → Contacts, then restart Claude Desktop.
                """
        }
    }

    static func authorizationMessage(_ status: ContactsAuthorization) -> String {
        switch status {
        case .authorized:
            return "Contacts access granted."

        case .notDetermined:
            return """
                No Contacts access: macOS has not asked yet.

                Call a tool that reads contacts, such as contacts_list_containers: that asks macOS, \
                and the consent dialog should appear. contacts_status only reports.
                """

        case .denied:
            return """
                No Contacts access: it is denied.

                Grant it in:
                  System Settings → Privacy & Security → Contacts → enable "apple-contacts-mcp"

                Then restart Claude Desktop: the permission is resolved when the process starts.
                """

        case .restricted:
            return """
                No Contacts access: restricted by a system policy (parental controls or a device \
                management profile).

                This cannot be granted from System Settings; the policy imposing it has to be lifted.
                """
        }
    }
}
