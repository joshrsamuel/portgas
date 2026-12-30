import Darwin
import Foundation

/// Sends the signals. Every signal re-checks that the pid is still the same process.
public enum Stopper {
    /// What Stop should signal for this item.
    public static func targets(for item: PortItem) -> [StopTarget] {
        guard let start = item.start ?? ProcessInspector.record(pid: item.pid)?.start else { return [] }
        let owner = StopTarget(pid: item.pid, start: start)
        // Apps and Docker: only the process that owns the port.
        if item.category.needsStopConfirmation { return [owner] }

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
        let plan = StopPlanner.plan(listener: item.pid, processes: nodes)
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
