import XCTest
@testable import LaTeXSnip

final class BackendTests: XCTestCase {

    func testBackendCatalogIsConsistent() {
        XCTAssertEqual(RecognizerBackend.allCases.first, RecognizerBackend.defaultBackend)
        XCTAssertEqual(RecognizerBackend.defaultBackend, .applemodel)
        XCTAssertFalse(RecognizerBackend.applemodel.usesExternalService)
        XCTAssertEqual(RecognizerBackend.allCases, [.applemodel, .pix2text, .codex, .openai])
        XCTAssertEqual(RecognizerBackend.allCases.filter(\.usesExternalService), [.codex, .openai])
        XCTAssertEqual(RecognizerBackend.allCases.map(\.shortTitle),
                       ["Apple Intelligence", "Pix2Text MFR 1.5", "Codex 구독", "Custom API"])
        XCTAssertEqual(RecognizerBackend.openai.rawValue, "openai", "saved settings keep working")
    }

    func testModelStatusExplainsItselfWhenUnavailable() {
        // The status mirrors the machine: when it says "available" the menu must
        // stay quiet, and when it says otherwise the hint must be actionable.
        if AppleModelStatus.isAvailable {
            XCTAssertNil(AppleModelStatus.hint)
            XCTAssertEqual(AppleModelStatus.detail, "사용 가능")
        } else {
            let hint = AppleModelStatus.hint
            XCTAssertNotNil(hint)
            XCTAssertTrue(hint?.contains("Apple Intelligence") ?? false)
            XCTAssertFalse(AppleModelStatus.detail.isEmpty)
        }
    }
}
