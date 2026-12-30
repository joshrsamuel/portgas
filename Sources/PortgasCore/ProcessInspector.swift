import Darwin
import Foundation

/// When a process started. With the pid it identifies one process, even after its pid is reused.
public struct ProcessStart: Hashable, Codable, Sendable {
    public let seconds: UInt64
    public let microseconds: UInt64

    public init(seconds: UInt64, microseconds: UInt64) {
        self.seconds = seconds
        self.microseconds = microseconds
    }
}

/// Basic facts about a running process.
public struct ProcessRecord: Hashable, Sendable {
    public let pid: Int32
    public let ppid: Int32
    public let uid: uid_t
    public let name: String
    public let start: ProcessStart

    public init(pid: Int32, ppid: Int32, uid: uid_t, name: String, start: ProcessStart) {
        self.pid = pid
        self.ppid = ppid
        self.uid = uid
        self.name = name
        self.start = start
    }
}

/// Thin wrappers around libproc and sysctl.
public enum ProcessInspector {
    public static func record(pid: Int32) -> ProcessRecord? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let name = withUnsafeBytes(of: info.pbi_name) { cString($0) }
        let comm = withUnsafeBytes(of: info.pbi_comm) { cString($0) }
        return ProcessRecord(
            pid: pid,
            ppid: Int32(info.pbi_ppid),
            uid: info.pbi_uid,
            name: name.isEmpty ? comm : name,
            start: ProcessStart(seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
        )
    }

    public static func executablePath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public static func workingDirectory(pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { cString($0) }
        return path.isEmpty ? nil : path
    }

    public static func arguments(pid: Int32) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        return ProcessArguments.parse(Array(buffer.prefix(size)))
    }

    /// Every pid on the system.
    public static func allPIDs() -> [Int32] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(count) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.stride))
        guard filled > 0 else { return [] }
        return Array(pids.prefix(Int(filled))).filter { $0 > 0 }
    }

    /// True if `pid` is still the process that started at `start`.
    public static func isSameProcess(pid: Int32, start: ProcessStart) -> Bool {
        record(pid: pid)?.start == start
    }

    private static func cString(_ bytes: UnsafeRawBufferPointer) -> String {
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        return String(decoding: bytes.prefix(end), as: UTF8.self)
    }
}
