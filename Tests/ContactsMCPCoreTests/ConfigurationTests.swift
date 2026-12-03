import Foundation
import Testing

@testable import ContactsMCPCore

/// Everything but `disablePhotoWrites` is a fixed constant, with the sizes in
/// `ToolCatalog`. That one setting arrives as a command-line flag, the way the manifest
/// substitutes it. What is worth pinning is that the constant is what the tool layer
/// actually uses, and that the flag parses the way the manifest passes it.
@Suite("Configuration")
struct ConfigurationTests {

    @Test("contacts_search falls back to the fixed default when limit is omitted")
    func searchUsesTheFixedDefault() async {
        let contacts = (0..<ToolCatalog.defaultContactLimit + 3).map {
            Fixtures.detail(
                id: "id-\($0)", displayName: String(format: "Invented %03d", $0),
                organization: "Fictitious Ltd")
        }
        let tools = ContactTools(store: FakeContactStore(contacts: contacts))
        let result = await tools.handle(
            .init(name: ToolCatalog.searchName, arguments: ["query": .string("Fictitious")]))
        #expect(result.text.components(separatedBy: "id=id-").count - 1 == ToolCatalog.defaultContactLimit)
    }

    @Test("disablePhotoWrites defaults to false, so an unconfigured install is unaffected")
    func photoWritesDefaultToEnabled() {
        #expect(Configuration().disablePhotoWrites == false)
    }

    @Test("--disable-photo-writes true turns the switch on")
    func parsesTheFlag() {
        #expect(Configuration.parse(["--disable-photo-writes", "true"]).disablePhotoWrites == true)
        #expect(Configuration.parse(["--disable-photo-writes", "false"]).disablePhotoWrites == false)
    }

    /// Claude Desktop leaves `${user_config.key}` untouched when a checkbox setting was
    /// never set, and that literal text must not be read as either "true" or "false" —
    /// it has to fall back to the documented default instead.
    @Test("An unsubstituted manifest placeholder is ignored, not read as a value")
    func ignoresUnsubstitutedPlaceholder() {
        let configuration = Configuration.parse([
            "--disable-photo-writes", "${user_config.disable_photo_writes}",
        ])
        #expect(configuration.disablePhotoWrites == false)
    }

    @Test("An unknown flag is ignored rather than crashing the parse")
    func ignoresUnknownFlags() {
        let configuration = Configuration.parse(["--some-future-flag", "value"])
        #expect(configuration.disablePhotoWrites == false)
    }
}
