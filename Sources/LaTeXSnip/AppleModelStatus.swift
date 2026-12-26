import Foundation
import AppKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple Intelligence is the only engine now, so when the system model is not
/// available the app has to say so loudly and point at System Settings instead
/// of failing quietly on every capture.
public enum AppleModelStatus {

    /// Why the model can or cannot run. macOS downloads the model again after
    /// some updates; Apple Intelligence is on then, so asking for it to be
    /// switched on would send people after the wrong fix.
    enum State: Equatable {
        case available
        case downloading
        case off

        /// Title of the menu row, nil when there is nothing to say.
        var menuTitle: String? {
            switch self {
            case .available: return nil
            case .downloading: return "Apple Intelligence 모델 다운로드 중"
            case .off: return "Apple Intelligence 꺼짐"
            }
        }

        var hint: String? {
            switch self {
            case .available: return nil
            case .downloading: return "Apple Intelligence 모델을 받는 중 — 끝나면 바로 인식됩니다"
            case .off: return "⚠️ Apple Intelligence를 켜야 인식됩니다 — 설정 열기"
            }
        }
    }

    static var state: State {
#if canImport(FoundationModels)
        if #available(macOS 27.0, *) {
            return state(for: SystemLanguageModel.default.availability)
        }
#endif
        return .off
    }

#if canImport(FoundationModels)
    @available(macOS 27.0, *)
    static func state(for availability: SystemLanguageModel.Availability) -> State {
        switch availability {
        case .available: return .available
        case .unavailable(.modelNotReady): return .downloading
        default: return .off
        }
    }
#endif

    public static var isAvailable: Bool {
#if canImport(FoundationModels)
        if #available(macOS 27.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        return false
#else
        return false
#endif
    }

    public static var detail: String {
#if canImport(FoundationModels)
        if #available(macOS 27.0, *) {
            let model = SystemLanguageModel.default
            if model.isAvailable { return "사용 가능" }
            return "사용 불가: \(model.availability)"
        }
        return "macOS 27 이상이 필요합니다"
#else
        return "이 빌드에는 FoundationModels가 없습니다"
#endif
    }

    /// Shown in the menu while the model cannot run.
    public static var hint: String? { state.hint }

    public static func openSettings() {
        let panes = ["x-apple.systempreferences:com.apple.AppleIntelligence-Settings.extension",
                     "x-apple.systempreferences:com.apple.settings.AppleIntelligence"]
        for pane in panes {
            if let url = URL(string: pane), NSWorkspace.shared.open(url) { return }
        }
        if let settings = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDPrefPane") {
            NSWorkspace.shared.open(settings)
        }
    }
}
