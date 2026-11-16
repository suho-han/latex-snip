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
}
