import Foundation
import CoreGraphics
import Vision

/// On-device text recognition with Apple's Vision framework. Only used to find where the question is,
/// so the fast mode is enough: Claude reads the actual pixels.
public enum OCR {
    public static func recognize(_ image: CGImage) throws -> [OCRLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return (request.results ?? []).compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            let b = obs.boundingBox // normalized, bottom-left origin
            return OCRLine(text: top.string,
                           rect: CGRect(x: b.minX * w, y: (1 - b.maxY) * h, width: b.width * w, height: b.height * h))
        }
    }

    /// Runs one tiny recognition so Vision loads its model before the first real question.
    public static func warmUp() {
        guard let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        if let img = ctx.makeImage() { _ = try? recognize(img) }
    }
}
