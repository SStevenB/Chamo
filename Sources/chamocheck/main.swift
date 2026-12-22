import Foundation
import CoreGraphics
import ImageIO
import ChamoCore

// Usage: chamocheck <image.png>... [--save dir] [--ask] [--explain] [--model sonnet|haiku] [--think]
var files: [String] = [], model = ClaudeRunner.defaultModel, saveDir: String?, ask = false, explain = false
var it = CommandLine.arguments.dropFirst().makeIterator()
while let a = it.next() {
    switch a {
    case "--ask": ask = true
    case "--think": ClaudeRunner.thinking = true
    case "--explain": ask = true; explain = true
    case "--model": model = it.next() ?? model
    case "--size": QuestionImage.maxSide = CGFloat(Double(it.next() ?? "") ?? 1400)
    case "--save": saveDir = it.next()
    default: files.append(a)
    }
}
guard !files.isEmpty else { print("usage: chamocheck <image.png>... [--save dir] [--ask] [--explain] [--model haiku] [--think]"); exit(2) }

let runner = ClaudeRunner()
runner.spareCount = 1
if ask {
    // Like the app: processes are started ahead of time.
    runner.prewarm(system: Prompts.system, model: model)
    try await Task.sleep(nanoseconds: 3_000_000_000)
}
OCR.warmUp()
for path in files {
    let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { print("\(name): can't read image"); continue }
    let t0 = Date()
    let q = try QuestionImage.prepare(img)
    let t1 = Date()
    var line = String(format: "%@: %@ crop %dx%d+%d+%d, %d KB, find %.0f ms", name, q.found ? "found" : "WHOLE WINDOW",
                      Int(q.crop.width), Int(q.crop.height), Int(q.crop.minX), Int(q.crop.minY), q.jpeg.count / 1024, t1.timeIntervalSince(t0) * 1000)
    if let saveDir { try q.jpeg.write(to: URL(fileURLWithPath: "\(saveDir)/\(name)-sent.jpg")) }
    if ask {
        do {
            let reply = try await runner.answer(jpeg: q.jpeg, model: model)
            var shown = "0", answer: Prompts.Answer?
            switch reply {
            case .answer(.options(let all)): shown = all.map(String.init).joined(); answer = .options(all)
            case .answer(.text(let t)): shown = "T " + t.replacingOccurrences(of: "\n", with: " ⏎ "); answer = .text(t)
            case .noQuestion: break
            case .unreadable: shown = "unreadable"
            }
            let u = ClaudeRunner.lastUsage
            line += String(format: ", Claude %.0f ms, %d in %d out $%.5f, answer %@", Date().timeIntervalSince(t1) * 1000, u.input, u.output, u.apiCost, shown)
            if explain, let answer {
                let t2 = Date()
                let why = try await runner.explain(answer)
                line += String(format: "\n  explained in %.0f ms: %@", Date().timeIntervalSince(t2) * 1000, why)
            }
        } catch { line += ", \(error.localizedDescription)" }
    }
    print(line)
    if ask { try await Task.sleep(nanoseconds: 2_000_000_000) }   // let the next process start, like real use
}
runner.shutdown()
