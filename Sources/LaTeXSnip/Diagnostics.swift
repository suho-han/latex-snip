import Foundation
import Security

/// Signing identity facts used to explain screen-recording permission resets.
/// An ad-hoc signature pins TCC to the cdhash, so every rebuild asks again;
/// a real signing identity gives a stable designated requirement instead.
public enum Diagnostics {

    public static func cdhash() -> String {
        guard let staticCode = staticCode() else { return "unknown" }
        var info: CFDictionary?
        let status = SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        guard status == errSecSuccess,
              let dictionary = info as? [String: Any],
              let unique = dictionary[kSecCodeInfoUnique as String] as? Data else {
            return "unknown(osstatus \(status))"
        }
        return unique.map { String(format: "%02x", $0) }.joined()
    }

    public static func designatedRequirement() -> String {
        guard let staticCode = staticCode() else { return "unknown" }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess,
              let requirement else { return "unknown" }
        var text: CFString?
        guard SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text else { return "unknown" }
        return text as String
    }

    /// True when the requirement still depends on the binary hash, which is what
    /// makes macOS forget the screen-recording grant after every rebuild.
    public static func isAdHocPinnedToCdhash() -> Bool {
        designatedRequirement().contains("cdhash")
    }

    private static func staticCode() -> SecStaticCode? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess else { return nil }
        return staticCode
    }
}
