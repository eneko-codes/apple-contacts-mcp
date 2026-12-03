<p align="center">
  <img src="extension/icon.png" width="128" height="128" alt="apple-contacts-mcp icon">
</p>

# apple-contacts-mcp

A local MCP server, written in Swift, exposing the macOS **Contacts** app to Claude
through `Contacts.framework`. It ships as a Claude extension.

No network, no credentials, no cloud API. iCloud is only the sync engine that fills the
local address book; this server reads and writes that local store, and the gate is macOS
**privacy consent** rather than authentication.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | What it does |
|---|---|
| `contacts_status` | Checks the two permissions this server uses: Contacts, which every tool needs, and Automation of Contacts.app, which only the note needs. It reads no contact data and raises no consent dialog. |
| `contacts_search` | Searches contacts by name, nickname, company, phone number, email address or text in the note. A name, an email address or a phone number is found directly; when none of those matches, the server walks the whole address book comparing names, nicknames and companies for at most 20 seconds. The note is searched through Contacts.app, so that part needs Automation permission and is skipped while Contacts.app holds unsaved changes. |
| `contacts_list` | Lists the contacts of the whole address book, or of one List with 'list'. |
| `contacts_list_lists` | Lists the Lists of the address book (what the API calls groups) and its accounts. Two accounts can each hold a List of the same name, so a List is identified by its account as well as by its name. |
| `contacts_get` | Reads one contact by its id. The note is read through Contacts.app rather than Contacts.framework, so it needs Automation permission and cannot be read while Contacts.app holds unsaved changes; the rest of the record is returned either way. |
| `contacts_create` | Creates one contact in the address book. It does not detect duplicates: Contacts stores two identical records without complaint. 'lists' adds the new contact to Lists in the same save. 'photo_path' is the path of an image file on this Mac, which is read here. |
| `contacts_update` | Changes fields of one contact. A field left out stays as it is; "" empties a text field and [] empties a list. A list field is replaced whole, not appended to: passing one phone number discards the others. 'note' replaces the whole note. It does not change which Lists the contact belongs to. |
| `contacts_update_lists` | Adds one contact to Lists, removes it from Lists, or both in one call. A List is named by its exact name or by its id. Removing a membership deletes nobody: the contact stays in the address book. It cannot create, rename or delete a List. |
| `contacts_delete` | Permanently deletes one contact from the address book. It cannot be undone: Contacts has no trash and keeps no copy. |

## Install

### Requirements

- macOS 15 or later
- Swift 6.0 or later (Xcode 26 ships it)
- A code signing identity. Ad-hoc works, but every rebuild then asks for permission
  again — see Signing.

### Build and install

Releases on GitHub carry the source only, with no package, so you build the package yourself. With Xcode or its command line tools installed, run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it and writes `dist/apple-contacts-mcp.mcpb`. Then open `dist/apple-contacts-mcp.mcpb` with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

### Signing

The Swift build leaves a signature made by the linker. macOS treats a binary signed that way as signed by nobody and never shows it a permission dialog, so the packaging script always signs the binary again.

Unless told otherwise, it signs ad hoc: a signature with no certificate behind it. That is enough for macOS to run the server and to ask for the permissions it needs. But an ad-hoc signature carries no designated requirement, so macOS ties each permission to the hash of that one binary and asks again after every rebuild.

To keep permissions across rebuilds, sign with a certificate of your own: set `MCPB_SIGN_IDENTITY` to its name or its hash before running the script. Moving from ad hoc to a certificate, or from one certificate to another, costs one fresh round of permission dialogs.

### Set up

#### Grant the permission

Call `contacts_status`. If macOS has never asked, the first call that needs data raises
the consent dialog. Approve it, and the entry appears as **apple-contacts-mcp** under
System Settings → Privacy & Security → Contacts.

The binary is **its own privacy subject**. Claude Desktop launches MCP servers through
`Contents/Helpers/disclaimer`, which calls `responsibility_spawnattrs_setdisclaim`, so
the child process cannot inherit the host app's permissions — and Claude.app declares no
Contacts usage description anyway. That is why this package embeds its own `Info.plist`
into the binary at link time.

If no dialog ever appears, check the usage descriptions really survived linking:

```bash
otool -P extension/server/apple-contacts-mcp | grep -E 'NSContactsUsageDescription|NSAppleEventsUsageDescription'
```

#### Grant the second permission, if you want notes

The Notes field is the one thing `Contacts.framework` will not hand over. Reading or
writing `CNContactNoteKey` requires `com.apple.developer.contacts.notes`, a **managed
capability**: it needs a paid developer account, Apple's approval, and a provisioning
profile — and a command-line executable has nowhere to carry a profile, so no amount of
signing makes it work. Apple's own guidance for this case is to script the Contacts app,
which owns the data and needs no entitlement to reach it, and that is what this server
does.

The cost is a second consent, in a different pane. The first tool call that touches a
note raises it — a search does, since every search reads every note — and the entry
then appears under
System Settings → Privacy & Security → Automation → **apple-contacts-mcp** → Contacts.

Reads and contact creation work without it, and a search then matches names, phone
numbers and email addresses but no note. Automation is also needed to update any field
on a contact that carries a note, and to change List membership on one, because the save
reaches through Contacts.app in those cases. `contacts_status` reports both permissions
separately, so a note that will not appear is one call away from an explanation.

**A save through Contacts.app is checked, not assumed.** Contacts.app's `save` can
return with no error while saving nothing: the edits stay in its own memory, reading
them back through it returns them as if stored, and neither the address book on disk
nor iCloud receives them. The known cause is a contact
that Screen Time allows during downtime: every save touching one fails this way, whatever
field changes, while an otherwise identical card saves normally. Contacts.framework does
not expose that flag, so such a contact cannot be spotted before the save is tried.

So every script checks Contacts.app's `unsaved` property before and after its change. A
call is refused untouched when Contacts.app already holds unsaved changes — its save
writes all of them at once — and notes read as unavailable meanwhile, which
`contacts_status` reports. When the call's own save did not happen, the call fails and
Contacts.app is quit without saving. That discards only that edit, since nothing else was
pending, and it is the only way out: a failed edit left in place blocks every later write
until Contacts.app is quit by hand.

## Known limits

- **Notes need a second permission.** They are the one field that does not come from
  `Contacts.framework`, for the reason described above, so they need Automation consent
  rather than Contacts consent. Without it, `contacts_get` returns the whole record and
  says the note could not be read, and `contacts_update` refuses the note rather than
  half-applying the change.
- **Unsaved changes in Contacts.app block notes.** The check above cannot tell whose
  pending edits they are, so while Contacts.app holds any, notes are neither read nor
  written, and neither are the fields or List membership of a contact that has one.
- **A contact Screen Time allows during downtime cannot be changed through Contacts.app.**
  That covers its note, and any field or List change on it when it has a note. The call
  fails and says so, and Contacts.app is quit to discard the edit. Take the contact off
  the allowed list for the change, or edit it by hand in Contacts.app or on iCloud.com.
- **Reading a note launches the Contacts app.** In the background, but it does launch,
  and the first call after a cold start is slow. Every `contacts_search` reads every
  note, so every search launches it too.
- **Lists cannot be created, renamed or deleted here.** Membership can be changed;
  the lists themselves are managed in Contacts.
- **List membership costs one fetch per list.** Contacts keeps no reverse index — a
  contact does not know which lists it is in — so `contacts_get` asks every list who
  belongs to it. Fine for a normal address book, noticeable with dozens of lists.
- **No duplicate detection.** Contacts will store two identical records without
  complaint. Search before creating.
- **Value lists replace, they do not merge.** Passing `phones` to `contacts_update`
  discards the numbers you did not include.
- **Organization-only search is a fallback.** Contacts offers predicates for name, email
  and phone only, so a company search falls back to scanning the address book. The scan
  stops after 20 seconds and the result then says it is partial.
- **The photo is returned reduced.** `include_photo` gives a JPEG of at most 1568 pixels a
  side and 1.5 MB, never the stored original, which can be many times that. A stored photo
  that cannot be decoded is reported, not returned.
- **macOS has no partial Contacts access.** `CNAuthorizationStatus.limited` is iOS-only;
  here it is all or nothing.

## Development

```bash
swift build
swift test
```

The tests run entirely against an in-memory fake. They need no permissions and never touch a real
address book — see `CLAUDE.md`, whose first section is the rule that makes that
non-negotiable.

Manual verification against a live address book is the owner's job.

## Licence

MIT.
