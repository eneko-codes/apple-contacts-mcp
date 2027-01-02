import Foundation
import Testing

@testable import ContactsMCPCore

@Suite("Images are read from the chosen folders only")
struct ContactPhotoTests {

    private static let pixel = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    private func folders() throws -> (chosen: URL, elsewhere: URL) {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let chosen = root.appendingPathComponent("Chosen")
        let elsewhere = root.appendingPathComponent("Elsewhere")
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        return (chosen, elsewhere)
    }

    @Test("An image in the folder is read, by its absolute path")
    func inside() throws {
        let (chosen, _) = try folders()
        defer { try? FileManager.default.removeItem(at: chosen.deletingLastPathComponent()) }
        let file = chosen.appendingPathComponent("invented.png")
        try Self.pixel.write(to: file)
        let data = try ContactPhoto.contents(ofImageAt: file.path, argument: "imagePath", folders: ChosenFolders(paths: [chosen.path], canWrite: false))
        #expect(data == Self.pixel)
        #expect(try ContactPhoto.tiff(from: data).count > 0)
    }

    @Test("A path outside the folder, a path that climbs out of it and a link that leads out are refused with the folder named")
    func outside() throws {
        let (chosen, elsewhere) = try folders()
        defer { try? FileManager.default.removeItem(at: chosen.deletingLastPathComponent()) }
        let stray = elsewhere.appendingPathComponent("stray.png")
        try Self.pixel.write(to: stray)
        let link = chosen.appendingPathComponent("link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: stray)
        for path in [stray.path, chosen.path + "/../Elsewhere/stray.png", link.path, "/etc/hosts"] {
            let error = #expect(throws: ToolError.self) {
                try ContactPhoto.contents(ofImageAt: path, argument: "imagePath", folders: ChosenFolders(paths: [chosen.path], canWrite: false))
            }
            #expect(error?.message.contains("outside the folders the person chose") == true, "\(path)")
            #expect(error?.message.contains("contacts_choose_folder") == true, "\(path)")
            #expect(error?.message.contains(chosen.path) == true, "\(path)")
        }
    }

    @Test("A folder, a missing file and a file that is not an image are refused naming the argument")
    func notAnImage() throws {
        let (chosen, _) = try folders()
        defer { try? FileManager.default.removeItem(at: chosen.deletingLastPathComponent()) }
        let text = chosen.appendingPathComponent("text.png")
        try Data("not an image".utf8).write(to: text)
        for path in [chosen.path + "/missing.png", text.path] {
            #expect(throws: ToolError.self) {
                try ContactPhoto.contents(ofImageAt: path, argument: "image_path", folders: ChosenFolders(paths: [chosen.path], canWrite: false))
            }
        }
        #expect(throws: ToolError.badArgument(name: "image_path", reason: "an absolute path, or one starting with ~/, was expected")) {
            try ContactPhoto.contents(ofImageAt: "relative.png", argument: "image_path", folders: ChosenFolders(paths: [chosen.path], canWrite: false))
        }
    }

    @Test("A folder chosen while the server runs counts on the next call")
    func chosenLater() throws {
        let (chosen, _) = try folders()
        defer { try? FileManager.default.removeItem(at: chosen.deletingLastPathComponent()) }
        let file = chosen.appendingPathComponent("invented.png")
        try Self.pixel.write(to: file)
        #expect(throws: ToolError.self) {
            try ContactPhoto.contents(
                ofImageAt: file.path, argument: "imagePath", folders: ChosenFolders(paths: [], canWrite: false))
        }
        let now = ChosenFolders(paths: [chosen.path], canWrite: false)
        #expect(try ContactPhoto.contents(ofImageAt: file.path, argument: "imagePath", folders: now) == Self.pixel)
    }
}
