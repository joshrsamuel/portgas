import Darwin
import Foundation

/// Sends the signals. Every signal re-checks that the pid is still the same process.
public enum Stopper {
    /// What Stop should signal for this item. `others` are the rest of the scan: a wrapper that runs
    /// another of them is left alone.
    public static func targets(for item: PortItem, among others: [PortItem] = []) -> [StopTarget] {
        guard let current = ProcessInspector.record(pid: item.pid)?.start else { return [] }
        // The row is stale and its pid now belongs to something else: stop nothing.
        if let start = item.start, start != current { return [] }
        let owner = StopTarget(pid: item.pid, start: current)
        // Apps, Docker and ssh: only the process that owns the port.
        if item.needsStopConfirmation { return [owner] }
        let samePort = Set(others.filter { $0.port == item.port }.map(\.pid))
        let otherServers = Set(others.filter { $0.port != item.port }.map(\.pid)).subtracting(samePort)

        let me = getuid()
        let nodes = ProcessInspector.allPIDs().compactMap { pid -> ProcessNode? in
            guard let record = ProcessInspector.record(pid: pid), record.uid == me else { return nil }
            return ProcessNode(
                pid: pid, ppid: record.ppid, uid: record.uid, name: record.name,
                executablePath: ProcessInspector.executablePath(pid: pid),
                arguments: ProcessInspector.arguments(pid: pid),
                start: record.start
            )
        }
        let plan = StopPlanner.plan(listener: item.pid, processes: nodes, otherServers: otherServers)
            .filter { $0.pid != getpid() }
            .map { StopTarget(pid: $0.pid, start: $0.start) }
        return plan.isEmpty ? [owner] : plan
    }

    /// SIGTERM, root first.
    public static func terminate(_ targets: [StopTarget]) {
        send(SIGTERM, to: targets)
    }

    /// SIGKILL, only to processes that are still the ones we asked to stop.
    public static func forceQuit(_ targets: [StopTarget]) {
        send(SIGKILL, to: targets)
    }

    public static func survivors(of targets: [StopTarget]) -> [StopTarget] {
        targets.filter { ProcessInspector.isSameProcess(pid: $0.pid, start: $0.start) }
    }

    private static func send(_ signal: Int32, to targets: [StopTarget]) {
        for target in targets where target.pid > 1 && target.pid != getpid() {
            guard ProcessInspector.isSameProcess(pid: target.pid, start: target.start) else { continue }
            kill(target.pid, signal)
        }
    }
}
