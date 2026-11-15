import Foundation
import AppKit

/// In-process checks used by --selftest and by the test-suite's smoke run.
public enum SelfTest {

    public static func run(verbose: Bool = true) -> Bool {
        var failures: [String] = []
        var checks = 0

        func expect(_ condition: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
            checks += 1
            if !condition {
                failures.append(name + (detail().isEmpty ? "" : " — " + detail()))
            }
            if verbose {
                print((condition ? "ok   " : "FAIL ") + name)
            }
        }

        // geometry
        let mapped = CropGeometry.pixelRect(selection: CGRect(x: 10, y: 10, width: 100, height: 50),
                                           viewSize: CGSize(width: 1440, height: 900),
                                           imageSize: CGSize(width: 2880, height: 1800))
        expect(mapped == CGRect(x: 20, y: 20, width: 200, height: 100), "pixelRect 2x scale", "got \(mapped)")

        let reversed = CropGeometry.rect(from: CGPoint(x: 120, y: 80), to: CGPoint(x: 20, y: 30))
        expect(reversed == CGRect(x: 20, y: 30, width: 100, height: 50), "rect normalizes direction", "got \(reversed)")

        let clamped = CropGeometry.pixelRect(selection: CGRect(x: -50, y: -50, width: 100, height: 100),
                                            viewSize: CGSize(width: 100, height: 100),
                                            imageSize: CGSize(width: 100, height: 100))
        expect(clamped == CGRect(x: 0, y: 0, width: 50, height: 50), "pixelRect clamps at origin", "got \(clamped)")

        expect(!CropGeometry.isUsable(CGRect(x: 0, y: 0, width: 3, height: 3)), "tiny rect rejected")
        expect(CropGeometry.isUsable(CGRect(x: 0, y: 0, width: 40, height: 12)), "normal rect accepted")

        let expanded = CropGeometry.expanded(CGRect(x: 2, y: 2, width: 10, height: 10), by: 6,
                                             within: CGSize(width: 20, height: 20))
        expect(expanded == CGRect(x: 0, y: 0, width: 18, height: 18), "expand clamps to image", "got \(expanded)")

        // sanitizer
        let fence = String(repeating: "`", count: 3)
        let fenced = LatexSanitizer.sanitize(fence + "latex\n$$ \\frac{a}{b} $$\n" + fence)
        expect(fenced == "\\frac{a}{b}", "fence + dollar stripped", "got \(fenced)")

        let inline = LatexSanitizer.sanitize("\\( x^2 + y^2 \\)")
        expect(inline == "x^2 + y^2", "inline delimiters stripped", "got \(inline)")

        let document = LatexSanitizer.sanitize("\\documentclass{article}\n\\begin{document}\n$E = mc^2$\n\\end{document}")
        expect(document == "E = mc^2", "document wrapper stripped", "got \(document)")

        let unicode = LatexSanitizer.fromUnicode("\u{222B}\u{2080}\u{221E} \u{221A}\u{03C0} dx")
        expect(unicode.contains("\\int") && unicode.contains("\\sqrt") && unicode.contains("\\pi"),
               "unicode fallback maps glyphs", "got \(unicode)")

        expect(LatexSanitizer.hasBalancedBraces("\\frac{a}{b}"), "balanced braces accepted")
        expect(!LatexSanitizer.hasBalancedBraces("\\frac{a}{b"), "unbalanced braces rejected")

        // clipboard
        let probe = "latexsnip-selftest-" + String(Int(Date().timeIntervalSince1970))
        expect(Clipboard.copy(probe), "clipboard write")
        expect(Clipboard.read() == probe, "clipboard round trip", "got \(Clipboard.read() ?? "nil")")

        if verbose {
            print("\(checks - failures.count)/\(checks) checks passed")
            for failure in failures { print("  - " + failure) }
        }
        return failures.isEmpty
    }
}
