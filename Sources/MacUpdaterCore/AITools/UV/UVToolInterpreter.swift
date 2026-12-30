import Foundation

/// The Python a tool runs on, and which files of a release it can install without a build. Where the
/// answer is not certain it is no.
struct UVToolInterpreter: Equatable, Sendable {
    /// A CPython version.
    let version: UVToolVersion
    /// `nil` when it could not be told; then only a wheel for every platform can be used.
    let architecture: MacVendorArchitecture?
    let macOS: Int

    func canUse(wheel file: String) -> Bool {
        guard file.hasSuffix(".whl") else { return false }
        let parts = file.dropLast(4).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 5 || parts.count == 6 else { return false }
        let tags = parts.suffix(3).map { $0.split(separator: ".") }
        return tags[2].contains(where: runs(on:)) && tags[0].contains { python in
            tags[1].contains { canLoad(python: python, abi: $0) }
        }
    }

    /// Whether the version meets a `Requires-Python` text.
    func meets(_ requirement: String?) -> Bool {
        (requirement ?? "").split(separator: ",").allSatisfy { clause in
            let clause = clause.trimmingCharacters(in: .whitespaces)
            return clause.isEmpty || meets(clause: clause)
        }
    }

    // MARK: - Tags

    private func canLoad(python: Substring, abi: Substring) -> Bool {
        guard let parts = python.wholeMatch(of: /(py|cp)([0-9])([0-9]*)/)?.output,
              let major = Int(parts.2), major == version.release[0], version.release.count > 1 else { return false }
        let own = version.release[1]
        guard let minor = Int(parts.3) else { return parts.3.isEmpty && parts.1 == "py" && abi == "none" }
        if parts.1 == "py" { return minor <= own && abi == "none" }
        return (minor == own && (abi == "none" || abi == "cp\(major)\(own)")) || (minor <= own && abi == "abi3")
    }

    private func runs(on platform: Substring) -> Bool {
        if platform == "any" { return true }
        guard let parts = platform.wholeMatch(of: /macosx_([0-9]+)_([0-9]+)_(\w+)/)?.output,
              let major = Int(parts.1), major <= macOS,
              // From macOS 11 on, installers know a system by its first number alone.
              major == 10 || parts.2 == "0" else { return false }
        return switch architecture {
        case .arm64: ["arm64", "universal2"].contains(parts.3)
        case .intel64: ["x86_64", "universal2", "intel", "universal"].contains(parts.3)
        case nil: false
        }
    }

    // MARK: - Requires-Python

    private func meets(clause: String) -> Bool {
        guard let parts = clause.wholeMatch(of: /(~=|==|!=|<=|>=|<|>)\s*([0-9A-Za-z.]+?)(\.\*)?/)?.output,
              let bound = UVToolVersion(parts.2) else { return false }
        if parts.3 != nil {
            return switch parts.1 {
            case "==": starts(with: bound.release)
            case "!=": !starts(with: bound.release)
            default: false
            }
        }
        return switch parts.1 {
        case "==": version == bound
        case "!=": version != bound
        case "<=": version <= bound
        case ">=": version >= bound
        case "<": version < bound
        case ">": version > bound
        default: bound.release.count > 1 && version >= bound && starts(with: Array(bound.release.dropLast()))
        }
    }

    private func starts(with release: [Int]) -> Bool {
        let missing = max(0, release.count - version.release.count)
        return (version.release + repeatElement(0, count: missing)).starts(with: release)
    }
}
