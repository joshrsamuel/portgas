import Foundation

/// One process listening on one TCP port.
public struct Listener: Hashable, Sendable {
    public let pid: Int32
    public let port: UInt16
    /// The short command name lsof reports. Used only when nothing better is known.
    public let command: String

    public init(pid: Int32, port: UInt16, command: String) {
        self.pid = pid
        self.port = port
        self.command = command
    }
}

/// Reads the machine-readable (`-F pcn`) output of lsof.
public enum LsofParser {
    /// Arguments that list the current user's listening TCP sockets.
    /// `-a` ANDs the selections, `-n -P` skip DNS and port-name lookups.
    public static func arguments(uid: uid_t) -> [String] {
        ["-nP", "-a", "-iTCP", "-sTCP:LISTEN", "-u", String(uid), "-F", "pcn"]
    }

    /// Returns one listener per (pid, port), sorted by port then pid.
    /// IPv4 and IPv6 sockets on the same port collapse into one.
    public static func parse(_ output: String) -> [Listener] {
        var seen = Set<Listener>()
        var result: [Listener] = []
        var pid: Int32?
        var command = ""

        for line in output.split(whereSeparator: \.isNewline) {
            guard let tag = line.first else { continue }
            let value = line.dropFirst()
            switch tag {
            case "p":
                pid = Int32(value)
                command = ""
            case "c":
                command = String(value)
            case "n":
                guard let pid, let port = port(fromName: String(value)) else { continue }
                let listener = Listener(pid: pid, port: port, command: command)
                if seen.insert(listener).inserted { result.append(listener) }
            default:
                continue
            }
        }
        return result.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    /// `*:3000`, `127.0.0.1:3000` or `[::1]:3000` → 3000. Connections (`a->b`) are ignored.
    static func port(fromName name: String) -> UInt16? {
        guard !name.contains("->"), let colon = name.lastIndex(of: ":") else { return nil }
        let digits = name[name.index(after: colon)...].prefix { $0.isNumber }
        guard let port = UInt16(digits), port > 0 else { return nil }
        return port
    }
}
