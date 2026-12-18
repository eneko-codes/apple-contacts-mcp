import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("Bounds")
struct BoundsTests {

    private static func padded(_ index: Int) -> String { String(format: "%04d", index) }

    private static func wide(_ text: String, _ width: Int) -> String {
        text + String(repeating: "x", count: max(width - text.count, 0))
    }

    private static func contacts(_ count: Int) -> [ContactRecord] {
        (0..<count).map { index in
            var record = Fixtures.contact(
                "00000000-0000-4000-8000-\(String(format: "%012d", index)):ABPerson", given: "Invented\(padded(index))")
            record.fullName = wide("Invented Person \(padded(index)) ", Configuration.rowFieldWidth)
            record.organizationName = wide("Fictitious Organization ", Configuration.rowFieldWidth)
            record.jobTitle = wide("Invented Title ", Configuration.rowFieldWidth)
            record.phoneNumbers = (0..<3).map {
                LabeledValue(
                    identifier: "p\($0)", label: "_$!<Mobile>!$_", localizedLabel: "mobile",
                    value: wide("+1 555 01\($0)", Configuration.rowFieldWidth))
            }
            record.emailAddresses = (0..<3).map {
                LabeledValue(
                    identifier: "e\($0)", label: "_$!<Work>!$_", localizedLabel: "work",
                    value: wide("invented\($0)@example.com", Configuration.rowFieldWidth))
            }
            return record
        }
    }

    private struct Listing: Sendable, CustomTestStringConvertible {
        var tool: String
        var limits: ClosedRange<Int>
        var defaultLimit: Int
        var store: @Sendable (Int) -> FakeContactStore
        var row: @Sendable (Int) -> String

        var testDescription: String { tool }

        func call(_ count: Int, _ extra: [String: Value] = [:]) async -> ToolResult {
            await ContactsMCPCoreTests.call(tool, extra, store: store(count))
        }
    }

    private static let search = Listing(
        tool: ToolCatalog.searchName, limits: Configuration.contactLimitRange,
        defaultLimit: Configuration.defaultContactLimit,
        store: { FakeContactStore(contacts: contacts($0)) }, row: { "Invented Person \(padded($0)) " })

    private static let containers = Listing(
        tool: ToolCatalog.listContainersName, limits: Configuration.containerLimitRange,
        defaultLimit: Configuration.defaultContainerLimit,
        store: { count in
            FakeContactStore(
                containers: (0..<count).reversed().map {
                    ContainerRecord(
                        identifier: "00000000-0000-4000-8000-\(String(format: "%012d", $0))",
                        name: wide("Invented Account \(padded($0)) ", 40), type: "cardDAV")
                })
        }, row: { "Invented Account \(padded($0)) " })

    private static let groups = Listing(
        tool: ToolCatalog.listGroupsName, limits: Configuration.groupLimitRange,
        defaultLimit: Configuration.defaultGroupLimit,
        store: { count in
            FakeContactStore(
                groups: (0..<count).reversed().map {
                    GroupRecord(
                        identifier: "00000000-0000-4000-8000-\(String(format: "%012d", $0))",
                        name: wide("Invented Group \(padded($0)) ", 40), containerIdentifier: "container-1")
                })
        }, row: { "Invented Group \(padded($0)) " })

    private static let history = Listing(
        tool: ToolCatalog.changeHistoryName, limits: Configuration.historyLimitRange,
        defaultLimit: Configuration.defaultHistoryLimit,
        store: { count in
            let store = FakeContactStore()
            store.events = contacts(count).map { contact in
                var event = ChangeEvent(type: "updateContact")
                event.contact = contact
                return event
            }
            return store
        }, row: { "Invented Person \(padded($0)) " })

    private static let listings = [search, containers, groups, history]

    @Test(
        "A call with no optional argument returns one default page, announced before the data",
        arguments: [search, containers, groups, history])
    private func defaultPage(_ listing: Listing) async {
        let result = await listing.call(listing.defaultLimit + 5)
        #expect(!result.isError, "\(result.text.prefix(300))")
        let shown = (0..<listing.defaultLimit + 5).filter { result.text.contains(listing.row($0)) }
        #expect(shown.count == listing.defaultLimit)
        #expect(result.notices.contains("Showing 1–\(listing.defaultLimit)"))
        #expect(result.notices.contains("Pass offset=\(listing.defaultLimit) for the next page."))
    }

    @Test(
        "The second page starts exactly where the first ended",
        arguments: [search, containers, groups, history])
    private func secondPage(_ listing: Listing) async {
        let total = listing.defaultLimit + 4
        let first = await listing.call(total)
        let second = await listing.call(total, ["offset": .int(listing.defaultLimit)])
        let onFirst = (0..<total).filter { first.text.contains(listing.row($0)) }
        let onSecond = (0..<total).filter { second.text.contains(listing.row($0)) }
        #expect(onFirst.count + onSecond.count == total)
        #expect(Set(onFirst).isDisjoint(with: onSecond))
        #expect(second.notices.contains("Showing \(listing.defaultLimit + 1)–\(total)"))
        if listing.tool != ToolCatalog.changeHistoryName { #expect(second.notices.contains("That is all.")) }
    }

    @Test(
        "A limit past its range is moved to the highest allowed and the page says so",
        arguments: [search, containers, groups, history])
    private func limitMoved(_ listing: Listing) async {
        let asked = listing.limits.upperBound + 1
        let result = await listing.call(asked + 1, ["limit": .int(asked)])
        #expect(
            result.notices.contains(
                "limit=\(asked) is outside \(listing.limits.lowerBound)–\(listing.limits.upperBound); \(listing.limits.upperBound) was used."
            ))
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        let below = await listing.call(3, ["limit": 0])
        #expect(below.notices.contains("limit=0 is outside"))
    }

    @Test(
        "The highest limit of every listing fits one result without the guard",
        arguments: [search, containers, groups, history])
    private func widestPage(_ listing: Listing) async {
        let result = await listing.call(listing.limits.upperBound, ["limit": .int(listing.limits.upperBound)])
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!result.text.contains("Cut at"))
    }

    @Test("The highest limit of search and history holds ordinary rows without halving")
    func ordinaryRowsFill() async {
        func ordinary(_ count: Int) -> [ContactRecord] {
            (0..<count).map { index in
                var record = Fixtures.contact("00000000-0000-4000-8000-\(String(format: "%012d", index)):ABPerson", given: "Invented\(Self.padded(index))")
                record.fullName = "Invented Person \(Self.padded(index))"
                record.organizationName = "Fictitious Organization"
                return record
            }
        }
        let search = await call(
            ToolCatalog.searchName, ["limit": .int(Configuration.contactLimitRange.upperBound)],
            store: FakeContactStore(contacts: ordinary(Configuration.contactLimitRange.upperBound + 1)))
        #expect((0..<Configuration.contactLimitRange.upperBound).allSatisfy { search.text.contains("Invented Person \(Self.padded($0))") })
        let store = FakeContactStore()
        store.events = ordinary(Configuration.historyLimitRange.upperBound + 1).map { contact in
            var event = ChangeEvent(type: "updateContact")
            event.contact = contact
            return event
        }
        let history = await call(ToolCatalog.changeHistoryName, ["limit": .int(Configuration.historyLimitRange.upperBound)], store: store)
        #expect((0..<Configuration.historyLimitRange.upperBound).allSatisfy { history.text.contains("Invented Person \(Self.padded($0))") })
    }

    @Test("A row that was clipped says so before the data, in every tool that returns rows")
    func clippedNotice() async {
        let store = FakeContactStore(contacts: Self.contacts(2))
        store.contacts[0].fullName = String(repeating: "N", count: 200)
        let expected = "A name, organization, job title, phone number or email address is clipped to \(Configuration.rowFieldWidth) characters in each row. Read one in full with \(ToolCatalog.getName)."
        let search = await call(ToolCatalog.searchName, store: store)
        #expect(search.notices.contains(expected))
        let imported = await call(ToolCatalog.importVCardName, ["vCard": "BEGIN:VCARD\nFN:\(String(repeating: "N", count: 200))\nEND:VCARD"], store: store)
        #expect(imported.notices.contains(expected))
        let fine = await call(ToolCatalog.searchName, store: FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")]))
        #expect(!fine.text.contains("clipped"))
    }

    @Test("An import of the most contacts it takes answers within one result")
    func importFits() async {
        let vCard = (0..<Configuration.importedContactsLimit)
            .map { "BEGIN:VCARD\nVERSION:3.0\nFN:\(String(repeating: "N", count: 200)) \($0)\nEND:VCARD" }.joined(separator: "\n")
        let result = await call(ToolCatalog.importVCardName, ["vCard": .string(vCard)])
        #expect(!result.isError)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect((result.json["added"] as? [Any])?.count == Configuration.importedContactsLimit)
    }

    @Test("Windows and offsets one past their range are moved and reported", arguments: [("max_characters", 0, 1), ("max_characters", Configuration.maxCharactersRange.upperBound + 1, Configuration.maxCharactersRange.upperBound), ("character_offset", Configuration.offsetRange.upperBound + 1, Configuration.offsetRange.upperBound)])
    func windowEdges(argument: String, asked: Int, used: Int) async {
        let store = FakeContactStore(contacts: [Fixtures.contact("c-1", given: "Ada")])
        var arguments: [String: Value] = ["identifier": "c-1"]
        arguments[argument] = .int(asked)
        let result = await call(ToolCatalog.getName, arguments, store: store)
        #expect(result.notices.contains("\(argument)=\(asked) is outside"))
        #expect(result.notices.contains("\(used) was used."))
        let offset = await call(ToolCatalog.searchName, ["offset": .int(Configuration.offsetRange.upperBound + 1)], store: store)
        #expect(offset.notices.contains("offset=\(Configuration.offsetRange.upperBound + 1) is outside"))
    }

    @Test("A wrong type is refused")
    func wrongType() async {
        let result = await Self.search.call(3, ["limit": "many"])
        #expect(result.isError)
        #expect(result.text.contains("a whole number was expected"))
    }

    @Test("An offset past the end says so")
    func offsetPastEnd() async {
        let result = await Self.search.call(3, ["offset": 50])
        #expect(result.notices.contains("offset=50 is past the end"))
    }

    @Test("A long record is read to its end through windows that chain")
    func windowsChain() async {
        var record = Fixtures.contact("c-long", given: "Ada")
        record.phoneNumbers = (0..<400).map {
            LabeledValue(identifier: "p\($0)", label: nil, value: "+1 555 \(String(format: "%05d", $0))")
        }
        let store = FakeContactStore(contacts: [record])
        var offset = 0
        var collected = ""
        var steps = 0
        while steps < 50 {
            let result = await call(
                ToolCatalog.getName, ["identifier": "c-long", "character_offset": .int(offset)], store: store)
            #expect(!result.isError)
            collected += result.body
            steps += 1
            guard let range = result.notices.range(of: "Pass character_offset=") else { break }
            offset = Int(result.notices[range.upperBound...].prefix { $0.isNumber }) ?? 0
        }
        #expect(steps > 1)
        let whole = try? JSONSerialization.jsonObject(with: Data(collected.utf8)) as? [String: Any]
        #expect((whole?["phoneNumbers"] as? [Any])?.count == 400)
    }

    @Test("A write shows the start of the record and says how to read the rest")
    func receiptWindow() async {
        var edit: [String: Value] = ["givenName": "Ada"]
        edit["phoneNumbers"] = .array(
            (0..<200).map { ["value": .string("+1 555 \(String(format: "%05d", $0))")] })
        let store = FakeContactStore()
        let result = await call(ToolCatalog.createName, edit, store: store)
        #expect(!result.isError, "\(result.text.prefix(200))")
        #expect(result.notices.contains("Pass character_offset=\(Configuration.defaultMaxCharacters) to contacts_get_contact with identifier=created-1 and unified=false for the rest."), "\(result.notices)")
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        let rest = await call(
            ToolCatalog.getName,
            ["identifier": "created-1", "character_offset": .int(Configuration.defaultMaxCharacters), "max_characters": 20_000],
            store: store)
        let whole = result.body + rest.body
        #expect((try? JSONSerialization.jsonObject(with: Data(whole.utf8)) as? [String: Any])?["identifier"] as? String == "created-1")
    }

    @Test("A removed contact is returned once and never past the longest result")
    func deletedRecord() async {
        var record = Fixtures.contact("c-long", given: "Ada")
        record.phoneNumbers = (0..<3000).map {
            LabeledValue(identifier: "p\($0)", label: nil, value: "+1 555 \(String(format: "%05d", $0))")
        }
        let store = FakeContactStore(contacts: [record])
        let result = await call(ToolCatalog.deleteName, ["identifier": "c-long", "expected_name": "Ada Fictitious", "confirm": true], store: store)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(result.notices.contains("the rest cannot be read again"))
    }

    @Test("A vCard export is windowed like any long text")
    func vCardWindow() async {
        var record = Fixtures.contact("c-1", given: "Ada")
        record.fullName = String(repeating: "A", count: 30_000)
        let store = FakeContactStore(contacts: [record])
        let result = await call(ToolCatalog.exportVCardName, ["identifiers": ["c-1"]], store: store)
        #expect(result.notices.contains("Pass character_offset=\(Configuration.defaultMaxCharacters) for the rest."))
    }

    @Test("The instructions and every description are within the limit a client reads")
    func textsWithinLimit() {
        #expect(
            ToolStandard.overlongTexts(instructions: ContactsMCPServer.instructions, catalog: ToolCatalog.all())
                .isEmpty)
        for tool in ToolCatalog.all() {
            #expect(tool.description?.isEmpty == false, "\(tool.name)")
        }
    }

    @Test("Descriptions state the page they return from the constant the code enforces")
    func descriptionsQuoteConstants() {
        func description(_ name: String) -> String { ToolCatalog.all().first { $0.name == name }?.description ?? "" }
        #expect(description(ToolCatalog.searchName).contains("\(Configuration.defaultContactLimit) contacts to a page"))
        #expect(
            description(ToolCatalog.listContainersName).contains(
                "\(Configuration.defaultContainerLimit) containers to a page"))
        #expect(description(ToolCatalog.listGroupsName).contains("\(Configuration.defaultGroupLimit) groups to a page"))
        #expect(
            description(ToolCatalog.changeHistoryName).contains("\(Configuration.defaultHistoryLimit) events to a page"))
        #expect(ContactsMCPServer.instructions.contains("\(Configuration.callTimeout.components.seconds) seconds"))
    }

    @Test("Every schema states the range and default of its limit")
    func schemaRanges() throws {
        for listing in Self.listings {
            let tool = try #require(ToolCatalog.all().first { $0.name == listing.tool })
            let limit = try #require(tool.inputSchema.objectValue?["properties"]?.objectValue?["limit"]?.objectValue)
            #expect(limit["minimum"]?.intValue == listing.limits.lowerBound)
            #expect(limit["maximum"]?.intValue == listing.limits.upperBound)
            #expect(limit["default"]?.intValue == listing.defaultLimit)
        }
    }

    @Test("Time limits stay inside the standard")
    func timeLimits() {
        #expect(Configuration.callTimeout < ToolStandard.timeLimit)
        #expect((ContactPhoto.longestBytes + 2) / 3 * 4 <= 1_500_000)
        #expect(Configuration.eventTimeout < Configuration.callTimeout)
    }
}
