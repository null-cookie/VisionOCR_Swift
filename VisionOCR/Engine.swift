import Foundation
import Vision
import ImageIO
import UIKit

enum Engine {
    static let defaults = ["ko-KR", "en-US"]
    static func supportedLanguages() throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.revision = VNRecognizeTextRequestRevision3
        request.recognitionLevel = .accurate
        return try request.supportedRecognitionLanguages()
    }
    static func run(_ data: Data, languages: [String] = defaults, auto: Bool = false) -> [String: Any] {
        let start = Date()
        func fail(_ s: String) -> [String: Any] { ["ok": false, "version": "1.0.2", "error": s] }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 12000, h <= 12000, w * h <= 30_000_000,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return fail("Invalid or oversized image") }
        let orientation = CGImagePropertyOrientation(rawValue: (props[kCGImagePropertyOrientation] as? UInt32) ?? 1) ?? .up
        let rotated = orientation.rawValue >= 5
        let width = rotated ? h : w, height = rotated ? w : h
        var attempts = [[String: Any]]()
        for cpu in [true, false] {
            do {
                let request = VNRecognizeTextRequest()
                request.revision = VNRecognizeTextRequestRevision3
                request.recognitionLevel = .accurate
                request.recognitionLanguages = languages
                request.usesLanguageCorrection = false
                request.automaticallyDetectsLanguage = auto
                request.usesCPUOnly = cpu
                try VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:]).perform([request])
                let items: [[String: Any]] = (request.results ?? []).compactMap { obs in
                    guard let c = obs.topCandidates(1).first else { return nil }
                    let b = obs.boundingBox
                    let l = Double(b.minX) * Double(width), r = Double(b.maxX) * Double(width)
                    let t = Double(1-b.maxY) * Double(height), bottom = Double(1-b.minY) * Double(height)
                    return ["text": c.string, "confidence": c.confidence, "x": (l+r)/2, "y": (t+bottom)/2, "left": l, "right": r, "top": t, "bottom": bottom]
                }.sorted { a,b in
                    let y = a["y"] as! Double, z = b["y"] as! Double
                    return y == z ? (a["x"] as! Double) < (b["x"] as! Double) : y < z
                }
                attempts.append(["mode": cpu ? "cgimage_cpu" : "cgimage_auto", "ok": true])
                return ["ok": true, "version": "1.0.2", "width": width, "height": height, "items": items, "languages": request.recognitionLanguages, "auto": auto, "revision": request.revision, "transport": "http", "attempts": attempts, "timing": ["total": Date().timeIntervalSince(start)]]
            } catch { attempts.append(["ok": false, "cpu_only": cpu, "error": error.localizedDescription]) }
        }
        return ["ok": false, "version": "1.0.2", "error": "Vision OCR failed", "attempts": attempts]
    }
}
