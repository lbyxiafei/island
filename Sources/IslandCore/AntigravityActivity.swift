import Foundation

/// Antigravity (Google's agent IDE, an Electron app) keeps one row per
/// conversation in `~/.gemini/antigravity/conversation_summaries.db`. `status`
/// is `CASCADE_RUN_STATUS_RUNNING` while the agent works and
/// `CASCADE_RUN_STATUS_IDLE` once it stops; `last_modified_time` moves when a
/// run ends, not when the user merely opens the conversation. Conversations a
/// conversation spawns (non-empty `parent_conversation_id`, `nesting_depth > 0`,
/// or non-empty `agent_name`) and `agy` CLI runs (`CORTEX_TRAJECTORY_SOURCE_CLI`
/// / `antigravity-cli`) share the table and are skipped in SQL before `LIMIT`.
///
/// Its `antigravity://` scheme opens no single conversation, so a click picks
/// the conversation in the sidebar (`AntigravitySidebar`). The window is
/// titled after the open conversation, which is how island tells which one is
/// on screen.
public struct AntigravityActivitySource: AgentActivitySource {
    public let agent = AgentKind.antigravity

    public static let bundleID = "com.google.antigravity"

    static let idle = "CASCADE_RUN_STATUS_IDLE"
    static let cliSource = "CORTEX_TRAJECTORY_SOURCE_CLI"
    static let desktopAppDataDir = "antigravity"

    private let database: URL
    private let runner: any SQLiteQuerying

    public init(database: URL, runner: any SQLiteQuerying) {
        self.database = database
        self.runner = runner
    }

    public static func standard(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        runner: any SQLiteQuerying
    ) -> AntigravityActivitySource {
        AntigravityActivitySource(
            database: home.appendingPathComponent(
                ".gemini/antigravity/conversation_summaries.db"),
            runner: runner)
    }

    public func completedTasks() -> [AgentTask] {
        runner.query(database: database, sql: Self.sql).map(Self.parse) ?? []
    }

    /// Deleting a conversation removes its row.
    public func liveSessionIDs(processes: any ProcessInspecting) -> Set<String>? {
        guard
            let output = runner.query(database: database, sql: Self.liveSQL),
            let rows = (try? JSONSerialization.jsonObject(with: Data(output.utf8))) as? [Any]
        else { return nil }
        return Set(rows.compactMap { ($0 as? [String: Any])?["id"] as? String })
    }

    private static let desktopTopLevelWhere = """
        parent_conversation_id = ''
          and nesting_depth = 0
          and agent_name = ''
          and source != '\(cliSource)'
          and app_data_dir in ('', '\(desktopAppDataDir)')
        """

    /// `last_modified_time` is text such as `2026-11-30 01:21:14.416645+00:00`,
    /// which `julianday` reads, offset included. Filtering happens in SQL so a
    /// burst of CLI runs or subagents cannot push desktop conversations past
    /// `limit 100`.
    static let sql = """
        select conversation_id as id,
               title,
               status,
               step_count,
               not_fully_idle,
               killed,
               parent_conversation_id as parent,
               nesting_depth as depth,
               source,
               app_data_dir,
               agent_name,
               workspace_uris as workspaces,
               (julianday(last_modified_time) - 2440587.5) * 86400.0 as modified
        from conversation_summaries
        where status = '\(idle)'
          and step_count > 0
          and not_fully_idle = 0
          and killed = 0
          and \(desktopTopLevelWhere)
        order by last_modified_time desc
        limit 100;
        """

    static let liveSQL = """
        select conversation_id as id
        from conversation_summaries
        where \(desktopTopLevelWhere);
        """

    static func parse(_ output: String) -> [AgentTask] {
        guard let rows = (try? JSONSerialization.jsonObject(with: Data(output.utf8))) as? [Any]
        else { return [] }
        return rows.compactMap { $0 as? [String: Any] }.compactMap(task)
    }

    private static func task(_ row: [String: Any]) -> AgentTask? {
        func number(_ key: String) -> Double { (row[key] as? NSNumber)?.doubleValue ?? 0 }
        let appDataDir = row["app_data_dir"] as? String ?? ""
        guard let id = row["id"] as? String,
            row["status"] as? String == idle,
            number("step_count") > 0,
            number("not_fully_idle") == 0,
            number("killed") == 0,
            (row["parent"] as? String ?? "").isEmpty,
            number("depth") == 0,
            (row["agent_name"] as? String ?? "").isEmpty,
            (row["source"] as? String ?? "") != cliSource,
            appDataDir.isEmpty || appDataDir == desktopAppDataDir,
            let modified = (row["modified"] as? NSNumber)?.doubleValue
        else { return nil }
        let cwd = directory(workspaces: row["workspaces"] as? String)
        return AgentTask(
            agent: .antigravity,
            sessionID: id,
            title: TaskTitle.resolve(title: row["title"] as? String, lastMessage: nil, cwd: cwd),
            cwd: cwd,
            completedAt: Date(timeIntervalSince1970: modified),
            host: .desktop(bundleID: bundleID),
            resumeCommand: nil
        )
    }

    /// The first local folder of `workspace_uris`, a JSON array of URIs.
    static func directory(workspaces: String?) -> String? {
        guard let workspaces,
            let uris = (try? JSONSerialization.jsonObject(with: Data(workspaces.utf8))) as? [Any]
        else { return nil }
        return uris.lazy.compactMap { $0 as? String }.compactMap(URL.init(string:))
            .first(where: \.isFileURL)?.path
    }

    /// Whether the app's window, titled `windowTitle`, shows the conversation
    /// island lists as `title`. Antigravity titles the page
    /// `<title> - <project> - Antigravity` (or `<title> - Antigravity`), cuts
    /// it to 25 characters with "...", and may append an SSH/WSL badge; island
    /// cuts at 72 with "…".
    public static func windowShows(_ windowTitle: String?, _ title: String) -> Bool {
        guard var shown = windowTitle else { return false }
        shown = stripRemoteBadge(shown)
        let cut = shown.hasSuffix("...")
        if cut { shown.removeLast(3) }
        shown = shown.trimmingCharacters(in: .whitespaces)
        guard !shown.isEmpty else { return false }
        var listed = title
        if listed.hasSuffix("…") { listed.removeLast() }
        if cut {
            return listed.hasPrefix(shown)
                || shown == listed + " -"
                || shown.hasPrefix(listed + " - ")
        }
        return shown == title
            || (shown.hasPrefix(title + " - ") && shown.hasSuffix(" - Antigravity"))
    }

    /// Whether Antigravity's focused window shows `sessionID` / `title`:
    /// prefers the Hub web area's `/c/<id>` URL when present (exact, immune to
    /// title truncation, project suffix and renames), and falls back to the
    /// window title otherwise.
    public static func shows(
        windowTitle: String?,
        webURLs: [String],
        sessionID: String,
        title: String
    ) -> Bool {
        if let openID = AntigravitySidebar.openConversationID(in: webURLs) {
            return openID == sessionID
        }
        return windowShows(windowTitle, title)
    }

    private static func stripRemoteBadge(_ title: String) -> String {
        guard title.hasSuffix(")") else { return title }
        for marker in [" (SSH: ", " (WSL: "] {
            if let range = title.range(of: marker, options: .backwards) {
                return String(title[..<range.lowerBound])
            }
        }
        return title
    }
}

/// How island picks a conversation in Antigravity's sidebar, read and pressed
/// through Accessibility: each conversation's row holds a link whose URL is
/// `https://127.0.0.1:<port>/c/<conversation id>`.
public enum AntigravitySidebar {
    private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1", "[::1]"]

    public static func linkOpens(_ url: String?, _ conversationID: String) -> Bool {
        guard let url, let components = URLComponents(string: url) else { return false }
        return components.path == "/c/\(conversationID)"
    }

    /// The conversation id open in the Hub `AXWebArea`, ignoring built-in
    /// browser tabs and non-conversation Hub pages.
    public static func openConversationID(in urls: [String]) -> String? {
        for url in urls {
            guard let components = URLComponents(string: url),
                let scheme = components.scheme?.lowercased(),
                scheme == "http" || scheme == "https",
                let host = components.host?.lowercased(),
                loopbackHosts.contains(host),
                components.path.hasPrefix("/c/")
            else { continue }
            let id = String(components.path.dropFirst(3))
            if !id.isEmpty && !id.contains("/") { return id }
        }
        return nil
    }
}
