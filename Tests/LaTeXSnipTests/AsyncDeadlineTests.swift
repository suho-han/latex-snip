import XCTest
@testable import LaTeXSnip

final class AsyncDeadlineTests: XCTestCase {

    func testValueBeforeTheDeadlineComesThrough() async throws {
        let value = try await AsyncDeadline.run(seconds: 2) { "ok" }
        XCTAssertEqual(value, "ok")
    }

    func testSlowWorkExpires() async {
        do {
            _ = try await AsyncDeadline.run(seconds: 0.2) {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                return "late"
            }
            XCTFail("expected the deadline to fire")
        } catch is AsyncDeadline.Expired {
            // expected
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testErrorsPassThroughUnchanged() async {
        struct Boom: Error {}
        do {
            _ = try await AsyncDeadline.run(seconds: 2) { throw Boom() }
            XCTFail("expected the operation's error")
        } catch is Boom {
            // expected
        } catch {
            XCTFail("the deadline must not swallow the real error: \(error)")
        }
    }

    func testDeadlineIsConfigurablePerRun() {
        let suite = "latexsnip.tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = SettingsStore(suite: suite)
        XCTAssertEqual(store.modelTimeoutSeconds, 15)
        SettingsStore.Overrides.modelTimeout = 3
        defer { SettingsStore.Overrides.modelTimeout = nil }
        XCTAssertEqual(store.modelTimeoutSeconds, 3)
    }
}
