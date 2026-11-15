// Finds display equations inside paper PDFs (e.g. from a Zotero library) and
// saves them as PNG crops, so the recogniser can be measured on real input.
//
//   xcrun swift scripts/extract-equations.swift <out-dir> <pdf> [pdf ...]
//
// How it works: rasterise a page, run Vision text recognition, group the
// math-looking fragments that sit on top of each other (a fraction or a sum
// arrives as several lines), then keep the groups that are centred on the text
// column — that is what a display equation looks like, while code blocks and
// prose lines are not centred. Every crop is reported as TSV for human review.

import Foundation
import AppKit
import PDFKit
import Vision

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: extract-equations.swift <out-dir> <pdf>...\n".utf8))
    exit(2)
}
let outputDirectory = URL(fileURLWithPath: arguments[0])
let pdfPaths = Array(arguments.dropFirst())
try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let maxPagesPerPDF = 20
let maxCropsPerPDF = 4
let dpi: CGFloat = 200
let mathCharacters = Set("=∫∑∏√±∓≈≤≥≠∞∂∇⊂⊆∈∀∃→←↔αβγδεζηθλμνξπρστφχψωΓΔΘΛΞΠΣΦΨΩ·×÷")

func slug(_ text: String, limit: Int = 28) -> String {
    var collapsed = ""
    var previousDash = false
    for character in text.lowercased() {
        if character.isLetter || character.isNumber {
            collapsed.append(character)
            previousDash = false
        } else if !previousDash {
            collapsed.append("-")
            previousDash = true
        }
    }
    return String(collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(limit))
}

func writePNG(_ image: CGImage, to url: URL) -> Bool {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: url)) != nil
}

struct Fragment {
    let text: String
    let box: CGRect        // normalised, origin bottom-left
    let mathHits: Int
    let bigOperators: Int
}

struct Group {
    let page: Int
    let box: CGRect
    let text: String
    let score: Double
}

func mathStats(_ text: String) -> (hits: Int, big: Int) {
    let hits = text.reduce(0) { $0 + (mathCharacters.contains($1) ? 1 : 0) }
    let big = text.filter { "∫∑√∏".contains($0) }.count
    return (hits, big)
}

let proseWords = ["the ", "this ", "that ", "which ", "with ", " are ", " from ", "where ", " and ", " for "]

for pdfPath in pdfPaths {
    let url = URL(fileURLWithPath: pdfPath)
    let name = slug(url.deletingPathExtension().lastPathComponent)
    guard let document = PDFDocument(url: url) else {
        FileHandle.standardError.write(Data("skip (unreadable): \(pdfPath)\n".utf8))
        continue
    }

    var groups: [Group] = []
    let pageCount = min(document.pageCount, maxPagesPerPDF)

    for pageIndex in 0..<pageCount {
        autoreleasepool {
            guard let page = document.page(at: pageIndex) else { return }
            let box = page.bounds(for: .cropBox)
            let scale = dpi / 72
            let thumbnail = page.thumbnail(of: NSSize(width: box.width * scale, height: box.height * scale),
                                           for: .cropBox)
            guard let pageImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            guard (try? VNImageRequestHandler(cgImage: pageImage, options: [:]).perform([request])) != nil,
                  let observations = request.results else { return }

            // body-text left edge of this page (one or two column layouts)
            var leftEdges: [CGFloat] = []
            for observation in observations {
                guard let text = observation.topCandidates(1).first?.string else { continue }
                let boundingBox = observation.boundingBox
                if boundingBox.width < 0.25 || boundingBox.height > 0.04 { continue }
                guard mathStats(text).hits == 0 else { continue }
                leftEdges.append(boundingBox.minX)
            }
            leftEdges.sort()
            let bodyLeft = leftEdges.isEmpty ? 0 : leftEdges[leftEdges.count / 2]

            var fragments: [Fragment] = []
            for observation in observations {
                guard let text = observation.topCandidates(1).first?.string else { continue }
                let boundingBox = observation.boundingBox
                if boundingBox.maxY > 0.955 || boundingBox.minY < 0.045 { continue }
                if boundingBox.height > 0.09 || boundingBox.width < 0.03 { continue }
                if text.count < 2 || text.count > 160 { continue }
                // an equation number on its own line is not the formula
                if text.range(of: "^\\([0-9]+\\)$", options: .regularExpression) != nil { continue }
                let stats = mathStats(text)
                let lower = text.lowercased()
                if proseWords.contains(where: { lower.contains($0) }) && stats.big == 0 { continue }
                // prose lines carry several ordinary words, formulas do not
                let longWords = text.split(whereSeparator: { $0 == " " || $0 == "-" })
                    .filter { $0.count >= 4 && $0.allSatisfy { $0.isLetter } }
                if longWords.count >= 2 && stats.big == 0 { continue }
                guard stats.hits >= 1 || stats.big > 0 else { continue }
                // display equations are indented relative to the column text
                let indent = boundingBox.minX - bodyLeft
                guard stats.big > 0 || indent > 0.03 else { continue }
                guard boundingBox.width < 0.75 else { continue }
                fragments.append(Fragment(text: text, box: boundingBox,
                                          mathHits: stats.hits, bigOperators: stats.big))
            }
            guard !fragments.isEmpty else { return }

            // merge fragments that stack vertically and overlap horizontally
            fragments.sort { $0.box.maxY > $1.box.maxY }
            var used = [Bool](repeating: false, count: fragments.count)
            for index in fragments.indices where !used[index] {
                used[index] = true
                var members = [fragments[index]]
                var union = fragments[index].box
                var changed = true
                while changed {
                    changed = false
                    for other in fragments.indices where !used[other] {
                        let candidate = fragments[other].box
                        let verticalGap = max(0, max(union.minY - candidate.maxY, candidate.minY - union.maxY))
                        let horizontalOverlap = min(union.maxX, candidate.maxX) - max(union.minX, candidate.minX)
                        let lineHeight = max(union.height, candidate.height)
                        if verticalGap < lineHeight * 1.35, horizontalOverlap > 0.005 {
                            used[other] = true
                            members.append(fragments[other])
                            union = union.union(candidate)
                            changed = true
                        }
                    }
                }
                guard members.count <= 5 else { continue }
                guard union.width > 0.16, union.height < 0.30 else { continue }
                guard union.width < 0.62 else { continue }
                let text = members.map { $0.text }.joined(separator: " ")
                let groupWords = text.split(whereSeparator: { $0 == " " || $0 == "-" })
                    .filter { $0.count >= 4 && $0.allSatisfy { $0.isLetter } }
                if groupWords.count >= 3 { continue }
                let hits = members.reduce(0) { $0 + $1.mathHits }
                let big = members.reduce(0) { $0 + $1.bigOperators }
                let score = Double(hits) + Double(big) * 4 + Double(members.count) * 0.5
                groups.append(Group(page: pageIndex + 1, box: union, text: text, score: score))
            }
        }
    }

    groups.sort { $0.score > $1.score }
    var kept = 0
    for group in groups where kept < maxCropsPerPDF {
        guard let page = document.page(at: group.page - 1) else { continue }
        let box = page.bounds(for: .cropBox)
        let scale = dpi / 72
        let thumbnail = page.thumbnail(of: NSSize(width: box.width * scale, height: box.height * scale),
                                       for: .cropBox)
        guard let pageImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
        let width = CGFloat(pageImage.width)
        let height = CGFloat(pageImage.height)
        var pixelRect = CGRect(x: group.box.minX * width,
                               y: (1 - group.box.maxY) * height,
                               width: group.box.width * width,
                               height: group.box.height * height)
        pixelRect = pixelRect.insetBy(dx: -22, dy: -30)
        pixelRect = pixelRect.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard pixelRect.width > 80, pixelRect.height > 24,
              let crop = pageImage.cropping(to: pixelRect) else { continue }

        kept += 1
        let filename = "\(name)-p\(group.page)-eq\(kept).png"
        let destination = outputDirectory.appendingPathComponent(filename)
        guard writePNG(crop, to: destination) else { continue }
        let summary = group.text.replacingOccurrences(of: "\t", with: " ")
        print("\(filename)\t\(crop.width)x\(crop.height)\t\(summary)")
    }
    if kept == 0 {
        FileHandle.standardError.write(Data("no equations found: \(url.lastPathComponent)\n".utf8))
    }
}
