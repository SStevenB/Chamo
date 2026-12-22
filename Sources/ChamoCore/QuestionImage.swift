import Foundation
import CoreGraphics
import ImageIO

/// The picture that is sent to Claude: the question cropped out of the window, shrunk and compressed.
public struct QuestionImage {
    public let jpeg: Data
    public let crop: CGRect
    /// False when no question was recognized and the whole window is used instead.
    public let found: Bool

    public static var maxSide: CGFloat = 1400

    /// `wholePage` keeps everything below the browser bar: a context picture may hold only tables, so there is
    /// no question to crop to, and cutting could lose the very thing it was taken for.
    public static func prepare(_ window: CGImage, wholePage: Bool = false) throws -> QuestionImage {
        let full = CGRect(x: 0, y: 0, width: window.width, height: window.height)
        let lines = try OCR.recognize(window)
        let hit = wholePage ? Locator.page(lines, imageSize: full.size) : Locator.locate(lines, imageSize: full.size)
        let crop = (hit ?? full).intersection(full)
        guard let cut = window.cropping(to: crop), let data = encode(cut) else {
            throw ClaudeError.failed("couldn't prepare the screenshot")
        }
        return QuestionImage(jpeg: data, crop: crop, found: hit != nil)
    }

    /// A part of the screen picked by hand: sent exactly as picked, nothing to look for.
    public static func prepare(_ screen: CGImage, circled area: CGRect) throws -> QuestionImage {
        let crop = area.integral.intersection(CGRect(x: 0, y: 0, width: screen.width, height: screen.height))
        guard !crop.isEmpty, let cut = screen.cropping(to: crop), let data = encode(cut) else {
            throw ClaudeError.failed("couldn't prepare the circled picture")
        }
        return QuestionImage(jpeg: data, crop: crop, found: true)
    }

    private static func encode(_ image: CGImage) -> Data? {
        let scale = min(1, maxSide / CGFloat(max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * scale)), h = max(1, Int(CGFloat(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let small = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
