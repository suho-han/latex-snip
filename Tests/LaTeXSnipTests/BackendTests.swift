import XCTest
@testable import LaTeXSnip

final class BackendTests: XCTestCase {

    func testBackendCatalogIsConsistent() {
        XCTAssertEqual(RecognizerBackend.allCases.first, RecognizerBackend.defaultBackend)
        XCTAssertEqual(RecognizerBackend.defaultBackend, .applemodel)
        XCTAssertFalse(RecognizerBackend.applemodel.usesExternalService)
        XCTAssertEqual(Set(RecognizerBackend.allCases),
                       [.applemodel, .openai, .codex])
        XCTAssertEqual(RecognizerBackend.allCases.filter(\.usesExternalService), [.openai, .codex])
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

    func testDownloadingModelIsNotReportedAsSwitchedOff() throws {
        guard #available(macOS 27.0, *) else { throw XCTSkip("macOS 27 이상에서만 확인") }
        XCTAssertEqual(AppleModelStatus.state(for: .available), .available)
        XCTAssertEqual(AppleModelStatus.state(for: .unavailable(.modelNotReady)), .downloading)
        XCTAssertEqual(AppleModelStatus.state(for: .unavailable(.appleIntelligenceNotEnabled)), .off)
        XCTAssertEqual(AppleModelStatus.state(for: .unavailable(.deviceNotEligible)), .off)

        XCTAssertNil(AppleModelStatus.State.available.menuTitle)
        XCTAssertFalse(AppleModelStatus.State.downloading.hint?.contains("켜야") ?? true)
        XCTAssertTrue(AppleModelStatus.State.off.hint?.contains("켜야") ?? false)
    }
}
