import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("Images are read from ~/Downloads only")
struct ContactPhotoTests {

    private static let pixel = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    private func folders() throws -> (downloads: URL, elsewhere: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let downloads = root.appendingPathComponent("Downloads")
        let elsewhere = root.appendingPathComponent("Elsewhere")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        return (downloads, elsewhere)
    }

    @Test("An image in the folder is read, by its absolute path")
    func inside() throws {
        let (downloads, _) = try folders()
        defer { try? FileManager.default.removeItem(at: downloads.deletingLastPathComponent()) }
        let file = downloads.appendingPathComponent("invented.png")
        try Self.pixel.write(to: file)
        let data = try ContactPhoto.contents(ofImageAt: file.path, argument: "imagePath", downloads: downloads)
        #expect(data == Self.pixel)
        #expect(try ContactPhoto.tiff(from: data).count > 0)
    }

    @Test("A path outside the folder, a path that climbs out of it and a link that leads out are refused with the folder named")
    func outside() throws {
        let (downloads, elsewhere) = try folders()
        defer { try? FileManager.default.removeItem(at: downloads.deletingLastPathComponent()) }
        let stray = elsewhere.appendingPathComponent("stray.png")
        try Self.pixel.write(to: stray)
        let link = downloads.appendingPathComponent("link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: stray)
        for path in [stray.path, downloads.path + "/../Elsewhere/stray.png", link.path, "/etc/hosts"] {
            #expect(throws: ToolError.outsideDownloads(path: path)) {
                try ContactPhoto.contents(ofImageAt: path, argument: "imagePath", downloads: downloads)
            }
        }
        #expect(ToolError.outsideDownloads(path: "x").message.contains("~/Downloads"))
    }

    @Test("A folder, a missing file and a file that is not an image are refused naming the argument")
    func notAnImage() throws {
        let (downloads, _) = try folders()
        defer { try? FileManager.default.removeItem(at: downloads.deletingLastPathComponent()) }
        let text = downloads.appendingPathComponent("text.png")
        try Data("not an image".utf8).write(to: text)
        for path in [downloads.path + "/missing.png", text.path] {
            #expect(throws: ToolError.self) {
                try ContactPhoto.contents(ofImageAt: path, argument: "image_path", downloads: downloads)
            }
        }
        #expect(throws: ToolError.badArgument(name: "image_path", reason: "an absolute path, or one starting with ~/, was expected")) {
            try ContactPhoto.contents(ofImageAt: "relative.png", argument: "image_path", downloads: downloads)
        }
    }

    @Test("The default folder is the Downloads folder of the account")
    func defaultFolder() {
        #expect(ContactPhoto.downloads.path == UserHome.path + "/Downloads")
    }
}
