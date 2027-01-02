import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("Version agreement and packaging")
struct VersionTests {

    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "extension/manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "Resources/Info.plist"))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private func script(_ path: String) throws -> String {
        try String(contentsOf: Self.repositoryRoot.appending(path: path), encoding: .utf8)
    }

    @Test("The manifest, the server constant and Info.plist carry the same version")
    func versionsAgree() throws {
        #expect(try manifest()["version"] as? String == ContactsMCPServer.version)
        #expect(try infoPlist()["CFBundleShortVersionString"] as? String == ContactsMCPServer.version)
    }

    @Test("The manifest states the time limit the server enforces")
    func manifestStatesTheSizes() throws {
        let description = try #require(try manifest()["long_description"] as? String)
        #expect(description.contains("after \(Configuration.callTimeout.components.seconds) seconds"))
    }

    @Test("The bundle identifier matches the one pack.sh signs with")
    func bundleIdentifierIsPinned() throws {
        let plist = try infoPlist()
        #expect(plist["CFBundleIdentifier"] as? String == "codes.eneko.\(ContactsMCPServer.name)")
        #expect(plist["CFBundleName"] as? String == ContactsMCPServer.name)
        let pack = try script("scripts/pack.sh")
        #expect(pack.contains("--identifier \"codes.eneko.$NAME\""))
        #expect(pack.contains("NAME=\"\(ContactsMCPServer.name)\""))
    }

    @Test("The Info.plist carries the usage descriptions pack.sh checks for")
    func usageDescriptions() throws {
        let plist = try infoPlist()
        let pack = try script("scripts/pack.sh")
        for key in ["NSContactsUsageDescription", "NSAppleEventsUsageDescription"] {
            #expect((plist[key] as? String)?.isEmpty == false, "\(key)")
        }
        for key in ["NSContactsUsageDescription", "NSAppleEventsUsageDescription"] { #expect(pack.contains(key)) }
    }

    @Test("The README's tool table quotes the first paragraph of every tool's description")
    func readmeQuotesTheDescriptions() throws {
        let readme = try script("README.md")
        for tool in ToolCatalog.all() {
            let first = try #require(tool.description?.components(separatedBy: "\n\n").first)
            #expect(readme.contains("| `\(tool.name)` | \(first) |\n"), "\(tool.name)")
        }
    }

    @Test("The manifest's long description names only tools the server offers")
    func longDescriptionNamesRealTools() throws {
        let long = try #require(try manifest()["long_description"] as? String)
        let offered = Set(ToolCatalog.all().map(\.name))
        let named = long.split(whereSeparator: { !($0.isLetter || $0 == "_") }).map(String.init).filter { $0.hasPrefix("contacts_") }
        for name in named { #expect(offered.contains(name), "\(name)") }
    }

    @Test("The manifest has no user setting and passes the server no argument")
    func noUserConfig() throws {
        let manifest = try manifest()
        #expect(manifest["user_config"] == nil)
        let server = try #require(manifest["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect((configuration["args"] as? [String])?.isEmpty == true)
    }

    @Test("The package declares no third-party dependency")
    func package() throws {
        let package = try script("Package.swift")
        #expect(!package.contains(".package("))
    }

    @Test("The entitlements are the App Sandbox, Contacts, Contacts.app, the chosen folders for reading and the log folder alone")
    func entitlements() throws {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "Resources/entitlements.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(Set(plist.keys) == [
            "com.apple.security.app-sandbox", "com.apple.security.automation.apple-events",
            "com.apple.security.personal-information.addressbook", "com.apple.security.temporary-exception.apple-events",
            "com.apple.security.files.user-selected.read-only", "com.apple.security.files.bookmarks.app-scope",
            "com.apple.security.temporary-exception.files.home-relative-path.read-write",
        ])
        #expect(plist["com.apple.security.temporary-exception.apple-events"] as? [String] == ["com.apple.AddressBook"])
        #expect(
            plist["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
        #expect(plist["com.apple.developer.contacts.notes"] == nil)
    }

    @Test("Packing checks the sandbox, the tools and that no AppleScript is used")
    func packingChecks() throws {
        let pack = try script("scripts/pack.sh")
        for step in [
            "scripts/check-no-applescript.sh", "scripts/check-sandbox.sh", "scripts/check-tools.sh",
        ] {
            #expect(pack.contains(step), "\(step)")
        }
    }
}
