import Foundation

/// Bounds an await so a stuck model call cannot leave a snip spinning forever.
/// The on-device model answers in 1–2 s, but it has been seen to stall while the
/// system is under load; without a deadline the HUD would spin until the app is
/// quit.
public enum AsyncDeadline {

    public struct Expired: Error, Equatable {
        public let seconds: Double
    }

    public static func run<T: Sendable>(seconds: Double,
                                        operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0.05, seconds) * 1_000_000_000))
                throw Expired(seconds: seconds)
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw Expired(seconds: seconds)
            }
            return first
        }
    }
}
