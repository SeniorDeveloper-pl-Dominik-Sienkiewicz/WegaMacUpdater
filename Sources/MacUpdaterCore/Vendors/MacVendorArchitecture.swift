import Foundation
import CoreFoundation
import MachO

public enum MacVendorArchitecture: Sendable {
    case arm64, intel64

    /// Use the architecture the installed executable can run on this Mac, including an
    /// Intel-only installation on Apple Silicon. Unknown or incompatible binaries are skipped.
    public static func installed(at path: URL) -> Self? {
        guard let architectures = CFBundleCopyExecutableArchitecturesForURL(path as CFURL) as? [NSNumber] else { return nil }
        let values = architectures.map(\.int32Value)
        #if arch(arm64)
        if values.contains(CPU_TYPE_ARM64) { return .arm64 }
        #endif
        return values.contains(CPU_TYPE_X86_64) ? .intel64 : nil
    }

    var bravePlatform: String { self == .arm64 ? "arm64" : "x64" }
    var vlcPlatform: String { self == .arm64 ? "arm64" : "intel64" }
}
