# CLAUDE.md

## Data rule

Reading the address book is always fine. No agent working on this repository changes or deletes a contact, a group or a membership the owner made, and none sends an Apple event to the real Contacts.app.

Tests run against fakes: `FakeContactStore` and `FakePersonStore` for the tools, `FakeContactsConnection` for the Apple events, with invented data. Debugging against live data is the owner's call: ask once, as an explicit choice, naming the tools, the data and what would be left behind, and take the gentlest route (read, then your own contact or group named `TESTING: ...`, removed in the same session).

## Two routes, two vocabularies

`ContactStore` is the door to Contacts.framework (`SystemContactStore`) and `PersonStore` the door to Contacts.app (`EventPersonStore`). Framework tools use `CNContact`, `CNGroup` and `CNContainer` property names in camelCase and call an id `identifier`. The nine person tools (`contacts_get_person`, `contacts_update_person`, `contacts_delete_person_note`, `contacts_delete_person_image`, the three element tools and the two person-group tools) use the dictionary's names with underscores and call an id `id`. The argument names say which vocabulary a tool takes, and the error for an unknown argument lists the ones it takes.

No framework tool falls back to Contacts.app: a contact that has a note fails with Cocoa error 134092 and the error names the person tool for each field of the call (`ContactTools.noteAlternative`, from `PersonRoute`, which `NoteAdviceTests` holds to the schema of `contacts_update_contact`). `CNContactNoteKey` needs `com.apple.developer.contacts.notes`, which needs a provisioning profile and the owner's developer account.

## The dictionary is the surface of the person tools

`sdef /System/Applications/Contacts.app` is the authority. `SdefTests` compares every class, property, access, type, enumerator and command code in `ContactsDictionary.swift` with the installed dictionary, and fails when a property of the dictionary has no tool unless the test names it as left out.

`AppleEvents.swift` and `AppleEventDescriptors.swift` build and decode events; `ContactsDictionary.swift` holds every code; `ContactsSession.swift` sends and reads; `EventPersonStore.swift` is the store. `check-no-applescript.sh` fails the package, and `NoAppleScriptTests` the suite, on NSAppleScript, osascript or Scripting Bridge.

Every reply's error number is checked. A failed read is `ToolError.readFailed` naming the property and the number; only the missing value `msng` is empty.

The events have the shapes of the AppleScript commands that were measured against Contacts.app: a person, an element and a group are addressed by id (`person id`, `phone id … of person id …`, `group id`), never by name, a test or a position; elements are listed with `every` and read one property at a time; `make` has the application as subject, an insertion at the end of the person's elements and the properties as a record; a date is a local midnight; an image is data of type `TIFF`, never a file; `add` and `remove` take the group as `to` and `from`. The tests hold the code to this, and `EventPersonStoreTests.specifiersAreIdsOnly` fails on a name, a test or a position.

Contacts.app's `save` can return with no error and save nothing. Known cause: a contact that Screen Time allows during downtime. One failed save leaves `unsaved` true and blocks every later save. A read back through Contacts.app answers from its own model, so it is a consistency check, not evidence. Every write therefore reads `unsaved` first and refuses while it is true, sends its change, saves, and on any error or an `unsaved` that stayed true quits Contacts.app without saving (`EventPersonStore.committing`); the tool then reads the person back. Looking up the person, the element and the group comes before the change and never quits. Do not remove either to make a write "work".

The dictionary's address has no subLocality or subAdministrativeArea: they are refused by name and an existing one is reported, never touched.

## Names

A person, group, container or subgroup is named by its name, a contact by `ContactRecord.displayName` (the full name, else the organisation). An element of a person is named by its kind and label (`PersonElement.name`, a social profile by its service name), never by its value: the call log holds `expected_name` and the names of the objects, and holds no phone number, address or email address. A receipt says the person's name, the element's label and its value to the model, and the log gets only the names.

## Order of work in a tool

`ContactTools.prepare` parses every argument, `confirm` and `expected_name` included, and returns the action to run; only then does `run` ask for Contacts access, and the person tools check Contacts.app after their arguments. `ValidationBeforeAccessTests` holds every tool to it. A new tool goes into that table. The present name is read before any change and compared with `expected_name`.

Contacts takes one predicate at a time, so `exactlyOne` refuses two.

`ListEdits.resolve` is the one place that decides what an entry of a list in `contacts_update_contact` becomes: kept by identifier with its label unless one is given, new without one, refused when the identifier is unknown or named twice. `SystemContactStore.build` and `FakeContactStore` both use it, so the tests run the real rule. `ListEdits.notices` reports what a replaced list removed.

`VCardReport.cards` splits the text and each card is parsed alone, because `CNContactVCardSerialization` stops at an unreadable card and silently loses the valid ones after it. A parsed NOTE is cleared before the save; the result names those contacts.

`ContactPhoto.contents` follows Finder aliases (`FinderAlias.swift`) and reads an image only from the folders the person chose, where an alias's original must be too: `ChosenFolders` opens the panel, keeps the read-only bookmarks and reopens them, and no code or entitlement names a folder; the image goes to Contacts.app as TIFF data, so Contacts.app is handed no path.

## Changes

- Three files carry the version and must agree: `extension/manifest.json`, `ContactsMCPServer.version` and `CFBundleShortVersionString` in `Resources/Info.plist`. `VersionTests` checks it.
- The README's tool table and the manifest's tool list quote each tool's description, and `VersionTests` checks the README.
- Page and width bounds are constants in `Configuration`; the schemas and the notices quote them, and `BoundsTests` holds every bound and notice.
- `ContactsChangeHistory` is a small Objective-C target: `enumeratorForChangeHistoryFetchRequest:error:` is unavailable to Swift, and the target also turns the exception its enumeration may throw into an error.
