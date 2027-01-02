import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("A Finder alias given as an image path")
struct AliasPathTests {
    private static let pixel = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        for folder in ["Chosen", "Elsewhere"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    private func alias(_ name: String, of original: String) throws {
        try Self.pixel.write(to: root.appendingPathComponent(original))
        let data = try root.appendingPathComponent(original).bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: root.appendingPathComponent(name))
    }

    private func creating(withImage name: String) async -> ToolOutput {
        let folders = ChosenFolders(paths: [root.appendingPathComponent("Chosen").resolvingSymlinksInPath().path], canWrite: false)
        let tools = ContactTools(
            store: FakeContactStore(),
            imageReader: { try ContactPhoto.contents(ofImageAt: $0, argument: $1, folders: folders) })
        return await tools.handle(
            ToolCall(
                name: ToolCatalog.createName,
                arguments: ["givenName": "Invented", "imagePath": .string(root.appendingPathComponent(name).path)]))
    }

    @Test("The alias is followed to its original, and the result says so")
    func followsToTheOriginal() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try alias("Chosen/Portrait alias", of: "Chosen/Portrait.png")
        let output = await creating(withImage: "Chosen/Portrait alias")
        #expect(!output.isError && output.text.contains("is a Finder alias of"), "\(output.text)")
    }

    @Test("An original outside the chosen folders is refused without its path")
    func refusesAnOriginalOutside() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try alias("Chosen/Portrait alias", of: "Elsewhere/Hidden.png")
        let output = await creating(withImage: "Chosen/Portrait alias")
        #expect(output.isError && output.text.contains("this server cannot read"), "\(output.text)")
        #expect(!output.text.contains("Elsewhere") && !output.text.contains("Hidden"))
    }
}
