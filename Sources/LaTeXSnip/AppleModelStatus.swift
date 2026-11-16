import Foundation
import AppKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple Intelligence is the only engine now, so when the system model is not
/// available the app has to say so loudly and point at System Settings instead
/// of failing quietly on every capture.
public enum AppleModelStatus {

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
    public static var hint: String? {
        isAvailable ? nil : "⚠️ Apple Intelligence를 켜야 인식됩니다 — 설정 열기"
    }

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
