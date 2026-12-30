import Foundation

/// Parses the `KERN_PROCARGS2` sysctl buffer:
/// argc (Int32), the exec path, NUL padding, then argc NUL-terminated arguments, then the environment.
public enum ProcessArguments {
    public static func parse(_ buffer: [UInt8]) -> [String] {
        guard buffer.count > 4 else { return [] }
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0 else { return [] }

        var index = 4
        // Skip the exec path.
        while index < buffer.count, buffer[index] != 0 { index += 1 }
        // Skip the padding.
        while index < buffer.count, buffer[index] == 0 { index += 1 }

        var args: [String] = []
        while args.count < Int(argc), index < buffer.count {
            let start = index
            while index < buffer.count, buffer[index] != 0 { index += 1 }
            args.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return args
    }
}
