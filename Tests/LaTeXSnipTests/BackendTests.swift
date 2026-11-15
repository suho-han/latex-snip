import XCTest
@testable import LaTeXSnip

final class BuildVariantTests: XCTestCase {

    func testBackendCatalogIsConsistent() {
        XCTAssertEqual(RecognizerBackend.allCases.first, RecognizerBackend.defaultBackend)
        XCTAssertEqual(RecognizerBackend.defaultBackend, .applemodel)
        XCTAssertFalse(RecognizerBackend.applemodel.usesExternalService)
        XCTAssertEqual(Set(RecognizerBackend.allCases),
                       [.applemodel, .openai, .codex])
        XCTAssertEqual(RecognizerBackend.allCases.filter(\.usesExternalService), [.openai, .codex])
    }
}
