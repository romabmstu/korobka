import Foundation
import Security

enum CodeSignature {
    struct Failure: Error { let status: OSStatus }

    /// Describes the bundle identifier and the certificate of the running app. An ad hoc
    /// signature has no certificate and matches only this very build.
    static func requirement() -> String? {
        var code: SecCode?
        var file: SecStaticCode?
        var requirement: SecRequirement?
        var text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
            SecCodeCopyDesignatedRequirement(file, [], &requirement) == errSecSuccess, let requirement,
            SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text = text as String?,
            !text.hasPrefix("cdhash")
        else { return nil }
        return text
    }

    static func check(_ app: URL, against requirement: String) throws {
        var parsed: SecRequirement?
        var status = SecRequirementCreateWithString(requirement as CFString, [], &parsed)
        guard status == errSecSuccess, let parsed else { throw Failure(status: status) }
        var code: SecStaticCode?
        status = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        guard status == errSecSuccess, let code else { throw Failure(status: status) }
        let everything = SecCSFlags(
            rawValue: UInt32(kSecCSCheckAllArchitectures) | UInt32(kSecCSCheckNestedCode)
                | UInt32(kSecCSStrictValidate))
        status = SecStaticCodeCheckValidity(code, everything, parsed)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }
}
