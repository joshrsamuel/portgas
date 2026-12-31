import Darwin
import Foundation

/// Finds the current user's listening TCP ports. Blocking: call it off the main thread.
public enum PortScanner {
    /// `nil` when lsof couldn't be run or didn't answer in time: the list is unknown, not empty.
    public static func scan(uid: uid_t = getuid(), home: String = NSHomeDirectory()) -> [PortItem]? {
        guard let output = runLsof(uid: uid) else { return nil }
        var gitCache: [String: GitInfo?] = [:]
        let git: Classifier.GitLookup = { directory in
            if let cached = gitCache[directory] { return cached }
            let info = Git.info(for: directory, home: home)
            gitCache[directory] = info
            return info
        }

        let listeners = collapsingForks(LsofParser.parse(output)) { ProcessInspector.record(pid: $0)?.ppid }
        return listeners.map { listener in
            let record = ProcessInspector.record(pid: listener.pid)
            let facts = ProcessFacts(
                pid: listener.pid,
                port: listener.port,
                processName: record?.name ?? listener.command,
                executablePath: ProcessInspector.executablePath(pid: listener.pid),
                workingDirectory: ProcessInspector.workingDirectory(pid: listener.pid),
                start: record?.start,
                launchedByApp: Classifier.launchingApp(ancestors: ancestors(of: record))
            )
            return Classifier.item(for: facts, home: home, git: git)
        }
    }

    /// One row per server, not per process: workers that inherited the socket of a parent listening on the
    /// same port (gunicorn, puma, uvicorn --reload, nginx) are dropped, so the row is the master, whose
    /// Stop takes the workers with it.
    static func collapsingForks(_ listeners: [Listener], parent: (Int32) -> Int32?) -> [Listener] {
        let pidsByPort = Dictionary(grouping: listeners, by: \.port).mapValues { Set($0.map(\.pid)) }
        return listeners.filter { listener in
            guard let sharing = pidsByPort[listener.port], sharing.count > 1 else { return true }
            var pid = listener.pid
            for _ in 0..<16 {
                guard let ppid = parent(pid), ppid > 1 else { return true }
                if sharing.contains(ppid) { return false }
                pid = ppid
            }
            return true
        }
    }

    /// Parent, grandparent… up to launchd. Arguments aren't needed here, so they aren't read.
    static func ancestors(of record: ProcessRecord?) -> [ProcessNode] {
        var result: [ProcessNode] = []
        var ppid = record?.ppid ?? 0
        while ppid > 1, result.count < 8, let parent = ProcessInspector.record(pid: ppid) {
            result.append(ProcessNode(pid: parent.pid, ppid: parent.ppid, uid: parent.uid, name: parent.name,
                                      executablePath: ProcessInspector.executablePath(pid: parent.pid),
                                      arguments: [], start: parent.start))
            ppid = parent.ppid
        }
        if ppid == 1 { result.append(ProcessNode(pid: 1, ppid: 0, uid: 0, name: "launchd", executablePath: "/sbin/launchd", arguments: [])) }
        return result
    }

    /// Runs lsof with a timeout. lsof exits 1 when nothing is listening; that's an empty list, not an error.
    /// A run that had to be stopped is a failure: its output may be partial.
    static func runLsof(uid: uid_t, timeout: TimeInterval = 5) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = LsofParser.arguments(uid: uid)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        let pid = process.processIdentifier
        let watchdog = DispatchWorkItem {
            guard process.isRunning else { return }
            process.terminate()
            // One that ignores SIGTERM would otherwise hold up every scan after it.
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if process.isRunning { kill(pid, SIGKILL) } }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        guard process.terminationReason == .exit, process.terminationStatus <= 1 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
