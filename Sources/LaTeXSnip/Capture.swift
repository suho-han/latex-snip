import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import ScreenCaptureKit
import AppKit

public enum CaptureError: LocalizedError {
    case permissionDenied
    case displayNotFound(CGDirectDisplayID)
    case underlying(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "화면 기록 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 화면 기록에서 LaTeXSnip을 켜고 앱을 다시 실행하세요."
        case .displayNotFound(let id):
            return "디스플레이 \(id)를 찾을 수 없습니다."
        case .underlying(let message):
            return message
        }
    }
}

public enum ScreenCapture {

    public static var isTrusted: Bool { CGPreflightScreenCaptureAccess() }

    @discardableResult
    public static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    /// Native-resolution screenshot of one display, through ScreenCaptureKit.
    public static func captureDisplay(id: CGDirectDisplayID) async throws -> CGImage {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            let detail = "\(error)"
            if detail.lowercased().contains("permission") || detail.contains("-3801") {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.underlying("SCShareableContent 실패: \(detail)")
        }

        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw CaptureError.displayNotFound(id)
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        let pixelWidth = CGDisplayPixelsWide(id)
        let pixelHeight = CGDisplayPixelsHigh(id)
        config.width = pixelWidth > 0 ? pixelWidth : display.width
        config.height = pixelHeight > 0 ? pixelHeight : display.height
        config.showsCursor = false
        config.captureResolution = .best

        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw CaptureError.underlying("스크린샷 캡처 실패: \(error)")
        }
    }

    /// Every online display, keyed by CGDirectDisplayID.
    public static func captureAllDisplays() async -> [CGDirectDisplayID: CGImage] {
        var result: [CGDirectDisplayID: CGImage] = [:]
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let id = CGDirectDisplayID(number.uint32Value)
            if let image = try? await captureDisplay(id: id) {
                result[id] = image
            }
        }
        return result
    }
}

public enum ImageTools {

    public static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CaptureError.underlying("PNG 인코더를 만들 수 없습니다.")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CaptureError.underlying("PNG 인코딩에 실패했습니다.")
        }
        return data as Data
    }

    /// Reverses the picture so a second read sees the same ink with a different
    /// drawing bias. Returns nil when the bitmap cannot be described.
    public static func inverted(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for index in 0..<(width * height) {
            pixels[index] = 255 - pixels[index]
        }
        guard let outContext = CGContext(data: &pixels, width: width, height: height,
                                         bitsPerComponent: 8, bytesPerRow: width,
                                         space: CGColorSpaceCreateDeviceGray(),
                                         bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        return outContext.makeImage()
    }

    /// Splits a single-line crop at vertical strips that contain no ink at all.
    /// A fraction bar or a matrix rule would block such a strip, so the cuts
    /// only ever fall between separate sub-expressions.
    public static func verticalSegments(_ image: CGImage, minGap: Int = 8) -> [CGRect] {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return [] }
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var inkInColumn = [Bool](repeating: false, count: width)
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] < 140 {
                inkInColumn[x] = true
            }
        }
        var segments: [CGRect] = []
        var start = 0
        var x = 0
        var gap = 0
        while x < width {
            if inkInColumn[x] {
                if gap >= minGap, start < x - gap {
                    segments.append(CGRect(x: start, y: 0, width: (x - gap) - start, height: height))
                    start = x
                }
                gap = 0
            } else {
                gap += 1
            }
            x += 1
        }
        if start < width {
            segments.append(CGRect(x: start, y: 0, width: width - start, height: height))
        }
        return segments.filter { $0.width >= 4 }
    }

    /// Enlarges the crop so tiny sub-subscripts occupy more pixels. Bicubic
    /// resampling of a crisp TeX render stays readable; nearest-neighbour turns
    /// the strokes into blocks the model misreads.
    public static func upscaled(_ image: CGImage, factor: Int) -> CGImage? {
        guard factor > 1 else { return image }
        let width = image.width * factor
        let height = image.height * factor
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    public static func writePNG(_ image: CGImage, to url: URL) throws {
        let data = try png(image)
        try data.write(to: url)
    }

    public static func loadImage(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CaptureError.underlying("이미지를 열 수 없습니다: \(url.path)")
        }
        return image
    }

    public static func crop(_ image: CGImage, to rect: CGRect) throws -> CGImage {
        let integral = CGRect(x: rect.origin.x.rounded(), y: rect.origin.y.rounded(),
                              width: rect.size.width.rounded(), height: rect.size.height.rounded())
        guard let cropped = image.cropping(to: integral) else {
            throw CaptureError.underlying("크롭 실패: \(integral) (이미지 \(image.width)x\(image.height))")
        }
        return cropped
    }
}
