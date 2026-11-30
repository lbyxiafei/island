import Foundation

/// One row of `ps -axo pid=,ppid=`.
public struct ProcessNode: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32

    public init(pid: Int32, parentPID: Int32) {
        self.pid = pid
        self.parentPID = parentPID
    }
}

/// Answers "which processes is this agent nested under?" — the step that turns a
/// Claude Code pid into the tmux pane hosting it.
public enum ProcessTree {
    public static func parse(_ text: String) -> [ProcessNode] {
        text.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 2,
                let pid = Int32(fields[0]),
                let parentPID = Int32(fields[1])
            else { return nil }
            return ProcessNode(pid: pid, parentPID: parentPID)
        }
    }

    /// `pid` first, then its parents up to (but excluding) launchd. Cycles and
    /// unknown pids end the walk instead of looping.
    public static func ancestors(of pid: Int32, in nodes: [ProcessNode]) -> [Int32] {
        var parentByPID: [Int32: Int32] = [:]
        for node in nodes { parentByPID[node.pid] = node.parentPID }

        var chain: [Int32] = [pid]
        var seen: Set<Int32> = [pid]
        var current = pid
        while let parent = parentByPID[current], parent > 1, !seen.contains(parent) {
            chain.append(parent)
            seen.insert(parent)
            current = parent
        }
        return chain
    }
}

/// A GUI app that is running, as `NSRunningApplication` reports it.
public struct RunningApp: Equatable, Sendable {
    public let pid: Int32
    public let bundleID: String?

    public init(pid: Int32, bundleID: String?) {
        self.pid = pid
        self.bundleID = bundleID
    }
}

/// Finds the GUI app showing a terminal process. Matching on the ancestor chain
/// instead of a list of known terminals means any terminal (cmux, kitty, …)
/// works, and island never brings up an unrelated app.
public enum HostApp {
    /// The app closest to the process in `chain` (`ProcessTree.ancestors` order).
    public static func nearest(in chain: [Int32], among apps: [RunningApp]) -> RunningApp? {
        var appByPID: [Int32: RunningApp] = [:]
        for app in apps { appByPID[app.pid] = app }
        return chain.lazy.compactMap { appByPID[$0] }.first
    }
}

/// How island invokes tmux. `-u` forces UTF-8 output: a login-item launch has
/// no UTF-8 locale, and tmux would then print the tab in our formats as `_`.
public enum TmuxCommand {
    public static func arguments(executable: String, _ arguments: [String]) -> [String] {
        [executable, "-u"] + arguments
    }
}

/// One pane from `tmux list-panes -a`. `pane_pid` is the shell running inside
/// the pane, which is what the agent's ancestor chain points at.
public struct TmuxPane: Equatable, Sendable {
    public let pid: Int32
    public let windowTarget: String
    public let paneTarget: String
    /// The active pane of its session's active window: what a client attached
    /// to that session shows.
    public let isCurrent: Bool

    public init(pid: Int32, windowTarget: String, paneTarget: String, isCurrent: Bool = false) {
        self.pid = pid
        self.windowTarget = windowTarget
        self.paneTarget = paneTarget
        self.isCurrent = isCurrent
    }

    /// Parses `#{pane_pid} #{session_name}:#{window_index}.#{pane_index}`,
    /// optionally followed by `#{window_active}#{pane_active}`.
    public static func parse(_ text: String) -> [TmuxPane] {
        text.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 2, let pid = Int32(fields[0]) else { return nil }
            let paneTarget = String(fields[1])
            let windowTarget =
                paneTarget.lastIndex(of: ".").map { String(paneTarget[..<$0]) } ?? paneTarget
            return TmuxPane(
                pid: pid, windowTarget: windowTarget, paneTarget: paneTarget,
                isCurrent: fields.count > 2 && fields[2] == "11")
        }
    }
}

/// What island does when the user picks a task.
public enum AgentReopenAction: Equatable, Sendable {
    case focusTmux(windowTarget: String, paneTarget: String)
    /// A terminal agent that is not inside tmux: the executor walks up from this
    /// pid to the GUI app showing it (VS Code, Ghostty, …) and brings it forward.
    case focusHostApp(processID: Int32, cwd: String?)
    case activateApp(bundleID: String)
    /// Open a deep link into the task; activate the app if the link fails.
    case openURL(String, fallbackBundleID: String)
    /// DeepSeek: bring the app forward (`dsh://open`), then pick the session
    /// in its sidebar (`DeepSeekSidebar`), switching workspace if needed.
    case openDeepSeekSession(sessionID: String, title: String)
    /// Antigravity: bring the app forward, then press the conversation's
    /// link in its sidebar (`AntigravitySidebar`).
    case openAntigravityConversation(conversationID: String)
    case copyToClipboard(String)
    case nothing
}

/// A running process that a session can be attributed to. Agents that do not
/// record a pid (pi) are matched by working directory.
public struct AgentProcess: Equatable, Sendable {
    public let pid: Int32
    public let cwd: String?

    public init(pid: Int32, cwd: String?) {
        self.pid = pid
        self.cwd = cwd
    }

    /// Parses `ps -axo pid=,comm=`, keeping the pids whose command matches one
    /// of `names` (compared on the basename).
    public static func pids(fromProcessList text: String, names: Set<String>) -> [Int32] {
        text.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 2, let pid = Int32(fields[0]) else { return nil }
            let command = (String(fields[1]) as NSString).lastPathComponent
            return names.contains(command) ? pid : nil
        }
    }

    /// Parses `lsof -a -p <pids> -d cwd -Fpn`.
    public static func parseLsof(_ text: String) -> [AgentProcess] {
        var processes: [AgentProcess] = []
        var currentPID: Int32?
        for line in text.split(separator: "\n") {
            guard let marker = line.first else { continue }
            let value = String(line.dropFirst())
            switch marker {
            case "p":
                currentPID = Int32(value)
            case "n" where value.hasPrefix("/"):
                if let pid = currentPID {
                    processes.append(AgentProcess(pid: pid, cwd: value))
                }
            default:
                continue
            }
        }
        return processes
    }

    /// The process working in `cwd`.
    public static func match(_ processes: [AgentProcess], cwd: String?) -> AgentProcess? {
        guard let cwd, !cwd.isEmpty else { return nil }
        return processes.first { $0.cwd == cwd }
    }
}

/// PLAN § Design: get the user back to the task, best effort. tmux first (it is
/// the only host island can locate precisely), then the desktop app, then the
/// resume command on the clipboard.
public enum AgentReopen {
    public static func plan(
        for task: AgentTask,
        processNodes: [ProcessNode],
        tmuxPanes: [TmuxPane]
    ) -> AgentReopenAction {
        switch task.host {
        case .terminal(let pid):
            let chain = ProcessTree.ancestors(of: pid, in: processNodes)
            if let pane = tmuxPanes.first(where: { chain.contains($0.pid) }) {
                return .focusTmux(windowTarget: pane.windowTarget, paneTarget: pane.paneTarget)
            }
            return .focusHostApp(processID: pid, cwd: task.cwd)
        case .desktop(let bundleID):
            if bundleID == DeepSeekActivitySource.bundleID {
                return .openDeepSeekSession(sessionID: task.sessionID, title: task.title)
            }
            if bundleID == AntigravityActivitySource.bundleID {
                return .openAntigravityConversation(conversationID: task.sessionID)
            }
            if let link = task.deepLink, !link.isEmpty {
                return .openURL(link, fallbackBundleID: bundleID)
            }
            return .activateApp(bundleID: bundleID)
        case .unknown:
            guard let command = task.resumeCommand, !command.isEmpty else { return .nothing }
            return .copyToClipboard(command)
        }
    }
}
