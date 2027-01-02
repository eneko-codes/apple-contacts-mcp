# apple-contacts-mcp

A local MCP server, written in Swift, that gives Claude the macOS **Contacts** app by two routes with two vocabularies. It ships as a Claude extension.

Contacts.framework (`CNContact`, `CNGroup`, `CNContainer`, camelCase names) searches, reads, creates, changes and deletes contacts and groups, nests groups, lists containers, reads My Card, a contact's image and the change history, and exports and imports vCards as text. It cannot read a contact's note and cannot save a contact that has one. For that, and for changing one property or one element of a person at a time, this server builds Apple events in its own process and sends them to Contacts.app, with the names of its scripting dictionary (`sdef /System/Applications/Contacts.app`, written with underscores). The arguments of a tool say which of the two it takes. There is no network, no credential and no cloud API: iCloud is only the sync engine that fills the local address book.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | What it does |
|---|---|
| `contacts_choose_folder` | Opens the macOS folder panel, where the person picks the folders this server may use. |
| `contacts_status` | Report whether Contacts access and Automation of Contacts.app are granted and whether Contacts.app is running. |
| `contacts_list_containers` | List the accounts that hold contacts and groups, optionally narrowed by identifier, contact or group. |
| `contacts_list_groups` | List contact groups, which Contacts.app calls Lists, optionally narrowed by identifier, account or parent group. |
| `contacts_search_contacts` | Find contacts by name, email address, phone number, identifier, group or account. |
| `contacts_get_contact` | Read one contact by identifier, unified or as its account stores it. |
| `contacts_get_me_contact` | Read the contact that Contacts.app shows as My Card. |
| `contacts_get_image` | Read the picture or the thumbnail of one contact. |
| `contacts_export_vcard` | Convert contacts to vCard text. |
| `contacts_import_vcard` | Add the contacts held in vCard text to an account. |
| `contacts_get_change_history` | List the changes made to contacts and groups, optionally since a history token. |
| `contacts_create_contact` | Create one contact in an account. |
| `contacts_update_contact` | Change properties of one stored contact. |
| `contacts_delete_contact` | Delete one stored contact permanently. |
| `contacts_create_group` | Create one group in an account. |
| `contacts_rename_group` | Rename one group. |
| `contacts_delete_group` | Delete one group permanently, keeping its contacts. |
| `contacts_add_member` | Add one stored contact to a group. |
| `contacts_add_subgroup` | Nest one group inside another. |
| `contacts_remove_subgroup` | Remove a nested group from its parent group, keeping both groups. |
| `contacts_get_person` | Read one person from Contacts.app, with the note and every element. |
| `contacts_update_person` | Set properties of one person in Contacts.app, the note and the picture included. |
| `contacts_delete_person_note` | Delete the note of one person in Contacts.app permanently. |
| `contacts_delete_person_image` | Delete the picture of one person in Contacts.app permanently. |
| `contacts_create_person_element` | Add one element, such as a phone or an address, to a person in Contacts.app. |
| `contacts_update_person_element` | Change one element of a person in Contacts.app. |
| `contacts_delete_person_element` | Delete one element of a person in Contacts.app permanently. |
| `contacts_add_person_to_group` | Add one person to a group in Contacts.app. |
| `contacts_remove_person_from_group` | Remove one person from a group in Contacts.app, keeping the person and the group. |

## What it can reach

- **Your contacts and groups**, through Contacts.framework. The first call that needs them makes macOS ask for access to Contacts; the grant appears under System Settings → Privacy & Security → Contacts. `contacts_status` reports without asking.
- **Contacts.app**, through Apple events, for the person tools. The first of them makes macOS ask "apple-contacts-mcp wants to control Contacts"; the grant appears under System Settings → Privacy & Security → Automation. Contacts.app must be running: this server never launches it.
- **The folders you choose, read only**, for the image a contact is given with `imagePath` or `image_path`. No folder is written into the code or the entitlements: `contacts_choose_folder` opens the macOS folder panel, and a chosen folder is open with everything inside it. An image anywhere else is refused before anything is read, and the error says to call `contacts_choose_folder`. The choice is kept in the server's own sandbox container as a security-scoped bookmark and holds after a restart. To withdraw every choice, delete `chosen-folders.plist` from `~/Library/Containers/codes.eneko.apple-contacts-mcp/Data/Library/Application Support` and restart Claude. A Finder alias given as the image is followed to its original, which has to be in a chosen folder too, and the result says so. A vCard is text in and out, so no file is read or written for it, and the image goes to Contacts.app as data, so Contacts.app is handed no path.
- It cannot use the network, and it runs inside the App Sandbox with the entitlements in `Resources/entitlements.plist`.

## Log

Every call is logged, reads included, to `~/Library/Logs/codes.eneko.mcp/apple-contacts-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the tool, its effect, the kind of object, the name and identifier of each object touched (a name is cut to 60 characters), how many there were, the outcome, the kind of error and the duration. A person, group or container is named by its name; an element of a person by its kind and label (`phone mobile`), never by its value. A line never holds a phone number, an address, an email address, a note, a search text or any other argument. A call that deletes is written once before it acts and once after.

## Install and build

Requirements: macOS 27.3 or later, Swift 6.0 or later (Xcode 27.3 ships it) and a code signing identity.

Run `./scripts/pack.sh` from the repository folder. It checks that AppleScript and Scripting Bridge are not used, builds the release binary for Apple silicon, takes the icon from the Contacts.app installed on this Mac (the icon is never committed), signs the binary with the entitlements, checks the sandbox and the tools, and writes `dist/apple-contacts-mcp.mcpb`. Set `MCPB_SIGN_IDENTITY` to the name or hash of your Developer ID Application certificate; unset, it signs ad hoc and macOS asks for permission again after every rebuild. Then open `dist/apple-contacts-mcp.mcpb` with Claude Desktop.

Open Contacts first for the person tools, then call `contacts_status`.

```bash
swift build --build-tests
swift test
```

The tests run against an in-memory fake of Contacts.framework and a fake of Contacts.app's Apple event replies, and need no permission and no running Contacts.

## Known limits

- **Not run against Contacts.app yet.** Every Apple event this server sends has the shape of an AppleScript command that was measured against Contacts.app on macOS 27.3 with invented contacts: reading a person and its elements, setting properties, the note, phones and dates, adding and removing a membership, and that Contacts.app accepts the identifier Contacts.framework gives as the person's id. The events themselves, built in Swift, were checked against a fake and against the installed dictionary's codes, and none has been sent to the real Contacts.app. Not run at all: setting an image, an address, an instant message, a social profile, a related name, a custom date and a birth date; how Contacts.app answers an id it does not know; and how it reads a date before 1900.
- **Contacts.framework cannot save a contact that has a note.** Contacts rebuilds the contact's search index when it saves, the index reads the note, and the note cannot be read without the `com.apple.developer.contacts.notes` entitlement, which needs a provisioning profile and a developer account this server does not have. The save fails with Cocoa error 134092 and nothing changes. The error names the person tool for each field of the call that failed. `contactType`, `nonGregorianBirthday` and `phoneticOrganizationName` of a contact that has a note cannot be changed by any tool.
- **Contacts.app's `save` can return with no error and save nothing**, as it does for a contact that Screen Time allows during downtime. Every person write first refuses while Contacts.app holds unsaved changes, then saves and checks that nothing is left unsaved; when the save did not happen the edit is discarded by quitting Contacts.app without saving, and the call fails. A read back through Contacts.app answers from its own model, so it is not independent evidence of what reached iCloud.
- **Addressing.** A person, an element and a group are looked up by id and never by name, so two groups with one name are never confused. A list is never rewritten through Contacts.app: one element at a time.
- **Deleting has its own tools.** `contacts_update_contact` refuses a list that leaves out an existing entry and an empty `imagePath`, and `contacts_update_person` refuses an empty `note` and an empty `image_path`; the error names `contacts_delete_person_element`, `contacts_delete_person_note` or `contacts_delete_person_image`, each of which takes `expected_name` and `confirm`. A group is renamed with `contacts_rename_group`, which takes `expected_name`.
- **Contacts.app shows two things the framework does not.** A birthday without a year reads as the year 1604, and an iCloud person is also in a group named `card`, which `contacts_list_groups` does not list.
- **An address part the dictionary lacks.** Contacts.app's address has no subLocality or subAdministrativeArea: they are refused by name, an address that holds one is never touched, and the result says so while Contacts access is granted.
- **Only Contacts.app takes a contact out of a group.** On macOS 27.3 `CNSaveRequest.removeMember` reports success and changes nothing, so no tool offers it; `contacts_remove_person_from_group` does it through Contacts.app. `contacts_add_member` reads the group back and fails when the contact is not in it, and addresses a stored contact: pass the identifier from `contacts_search_contacts` with `unifyResults=false`.
- **vCards.** Export leaves the note out. On import, Contacts.framework stops reading at a card it cannot parse and loses the valid cards after it, so each card is read on its own, and a card's NOTE is removed before the save; the result names those contacts and `contacts_update_person` sets the note afterwards.
- **Contacts takes one predicate.** No tool combines filters, and there is no search by organization, nickname or note.
- **Containers cannot be created, renamed or deleted, and contacts cannot be linked or unlinked.** Contacts.framework has no API for either. iCloud has no subgroups and Exchange has no groups.
- **A nil `startingToken` returns a "drop everything" event and then every contact.** Pass the token of an earlier call to read only what changed. `CNContactStore.enumeratorForChangeHistoryFetchRequest:error:` is unavailable to Swift, so `Sources/ContactsChangeHistory` is a small Objective-C target that calls it and catches the exception its enumeration may throw.
- **Left out of the dictionary's surface:** the application's `my card`, `selection` and `default country code` (My Card and the default country code come through Contacts.framework), and the entries' `creation date`, `modification date` and `selected`.
- **No duplicate detection.** Contacts stores two identical records without complaint.

## Licence

MIT.
