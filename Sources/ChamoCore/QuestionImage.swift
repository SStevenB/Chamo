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

    public static func prepare(_ window: CGImage) throws -> QuestionImage {
        let full = CGRect(x: 0, y: 0, width: window.width, height: window.height)
        let hit = Locator.locate(try OCR.recognize(window), imageSize: full.size)
        let crop = (hit ?? full).intersection(full)
        guard let cut = window.cropping(to: crop), let data = encode(cut) else {
            throw ClaudeError.failed("couldn't prepare the screenshot")
        }
        return QuestionImage(jpeg: data, crop: crop, found: hit != nil)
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
