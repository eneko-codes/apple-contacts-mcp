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

    @Test("The manifest lists exactly the tools the server offers, in order")
    func manifestListsEveryTool() throws {
        let listed = try #require(try manifest()["tools"] as? [[String: Any]])
        #expect(listed.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name))
        for tool in listed { #expect((tool["description"] as? String)?.isEmpty == false) }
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
        for key in ["NSContactsUsageDescription", "NSAppleEventsUsageDescription", "NSDownloadsFolderUsageDescription"] {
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

    @Test("The version is 1.0.0 and no text names an earlier one")
    func firstVersion() throws {
        #expect(ContactsMCPServer.version == "1.0.0")
        let long = try #require(try manifest()["long_description"] as? String)
        for text in [try script("README.md"), long, ContactsMCPServer.instructions] + ToolCatalog.all().compactMap(\.description) {
            #expect(!text.lowercased().contains("previous version") && !text.lowercased().contains("earlier version"))
            #expect(!text.contains("2.0.0"))
        }
    }

    @Test("The manifest has no user setting and passes the server no argument")
    func noUserConfig() throws {
        let manifest = try manifest()
        #expect(manifest["user_config"] == nil)
        let server = try #require(manifest["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect((configuration["args"] as? [String])?.isEmpty == true)
    }

    @Test("The package declares no third-party dependency and targets macOS 27")
    func package() throws {
        let package = try script("Package.swift")
        #expect(!package.contains(".package("))
        #expect(package.contains(".macOS(\"27.0\")"))
    }

    @Test("Every CI job runs on xcode-27 and selects Xcode 27.2 first")
    func ci() throws {
        let workflow = try script(".github/workflows/ci.yml")
        let runners = workflow.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("runs-on:") }
        #expect(runners == ["runs-on: xcode-27", "runs-on: xcode-27"])
        #expect(workflow.components(separatedBy: "sudo xcode-select -s /Applications/Xcode_27.2.app").count == 3)
    }

    @Test("The entitlements are the App Sandbox, Contacts, Contacts.app, Downloads for reading and the log folder alone")
    func entitlements() throws {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "Resources/entitlements.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(Set(plist.keys) == [
            "com.apple.security.app-sandbox", "com.apple.security.automation.apple-events",
            "com.apple.security.personal-information.addressbook", "com.apple.security.temporary-exception.apple-events",
            "com.apple.security.files.downloads.read-only",
            "com.apple.security.temporary-exception.files.home-relative-path.read-write",
        ])
        #expect(plist["com.apple.security.temporary-exception.apple-events"] as? [String] == ["com.apple.AddressBook"])
        #expect(
            plist["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
        #expect(plist["com.apple.developer.contacts.notes"] == nil)
    }

    @Test("Packing prepares the icon of Contacts, and checks the sandbox, the tools and that no AppleScript is used")
    func packingChecks() throws {
        let pack = try script("scripts/pack.sh")
        for step in [
            "APPLICATION=\"/System/Applications/Contacts.app\"",
            "scripts/prepare-icon.sh\" Resources/icon.png extension/icon.png \"$APPLICATION\"",
            "scripts/check-no-applescript.sh", "scripts/check-sandbox.sh", "scripts/check-tools.sh",
        ] {
            #expect(pack.contains(step), "\(step)")
        }
    }
}
