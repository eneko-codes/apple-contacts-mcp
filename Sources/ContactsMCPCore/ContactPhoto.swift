import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ContactPhoto {
    static let longestSide = 1568
    static let longestBytes = 1_125_000
    static let maximumPixels = 100_000_000

    static func reduced(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, pixels <= maximumPixels else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let opaque = flattened(image)
        else { return nil }
        return jpeg(of: opaque)
    }

    private static func jpeg(of image: CGImage) -> Data? {
        for quality in [0.8, 0.6, 0.4, 0.25] {
            let output = NSMutableData()
            guard
                let destination = CGImageDestinationCreateWithData(
                    output, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(
                destination, image,
                [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if output.length <= longestBytes { return output as Data }
        }
        return nil
    }

    private static func flattened(_ image: CGImage) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(bounds)
        context.draw(image, in: bounds)
        return context.makeImage()
    }

    static func tiff(from data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ToolError.badArgument(name: "image_path", reason: "the file is not an image this Mac can read") }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.tiff.identifier as CFString, 1, nil) else {
            throw ToolError.storeFailure("a TIFF could not be prepared")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ToolError.storeFailure("a TIFF could not be prepared") }
        return output as Data
    }

    static var downloads: URL { UserHome.url.appendingPathComponent("Downloads", isDirectory: true) }

    private static func followed(_ path: String, in downloads: URL) throws -> String {
        let root = downloads.resolvingSymlinksInPath().path
        do {
            return try FinderAlias.following(path) { original in
                let file = URL(fileURLWithPath: original).resolvingSymlinksInPath().path
                return FinderAlias.processCanRead(original) && (file == root || file.hasPrefix(root + "/"))
            }
        } catch let problem as FinderAlias.Problem {
            throw ToolError.aliasNotFollowed(problem)
        }
    }

    static func contents(ofImageAt path: String, argument: String, downloads: URL = ContactPhoto.downloads) throws -> Data {
        let expanded = UserHome.expandingTilde(in: path)
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(name: argument, reason: "an absolute path, or one starting with ~/, was expected")
        }
        let resolved = URL(fileURLWithPath: try followed(expanded, in: downloads))
            .standardizedFileURL.resolvingSymlinksInPath().path
        guard resolved.hasPrefix(downloads.resolvingSymlinksInPath().path + "/") else {
            throw ToolError.outsideDownloads(path: path)
        }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolved),
            attributes[.type] as? FileAttributeType == .typeRegular, let size = attributes[.size] as? Int
        else {
            throw ToolError.badArgument(name: argument, reason: "no regular file at '\(ToolStandard.echo(path))'")
        }
        guard size <= Configuration.imageFileBytesLimit else {
            throw ToolError.badArgument(
                name: argument, reason: "the file is larger than \(Configuration.imageFileBytesLimit) bytes")
        }
        guard let handle = FileHandle(forReadingAtPath: resolved),
            let data = try? handle.read(upToCount: Configuration.imageFileBytesLimit + 1),
            data.count <= Configuration.imageFileBytesLimit
        else {
            throw ToolError.badArgument(
                name: argument,
                reason:
                    "the file could not be read. If macOS refused, allow apple-contacts-mcp under System Settings → Privacy & Security → Files & Folders → Downloads Folder")
        }
        try? handle.close()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else {
            throw ToolError.badArgument(name: argument, reason: "the file is not an image this Mac can read")
        }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, pixels <= maximumPixels else {
            throw ToolError.badArgument(name: argument, reason: "the image holds more than \(maximumPixels) pixels")
        }
        return data
    }
}
