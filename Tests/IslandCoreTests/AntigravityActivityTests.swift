import XCTest

@testable import IslandCore

final class AntigravityActivityTests: XCTestCase {
    private let database = URL(fileURLWithPath: "/agy/conversation_summaries.db")

    private func row(
        id: String = "c-1",
        title: String = "Notion UX Feedback",
        status: String = "CASCADE_RUN_STATUS_IDLE",
        steps: Int = 12,
        notFullyIdle: Int = 0,
        killed: Int = 0,
        parent: String = "",
        depth: Int = 0,
        workspaces: String = #"[\"file:///Users/me/Repos/buddy%20q\"]"#,
        modified: Double = 1_796_001_674.417
    ) -> String {
        """
        {"id":"\(id)","title":"\(title)","status":"\(status)","step_count":\(steps),\
        "not_fully_idle":\(notFullyIdle),"killed":\(killed),"parent":"\(parent)",\
        "depth":\(depth),"workspaces":"\(workspaces)","modified":\(modified)}
        """
    }

    private func parse(_ rows: String...) -> [AgentTask] {
        AntigravityActivitySource.parse("[" + rows.joined(separator: ",") + "]")
    }

    func testAnIdleConversationIsACompletedRun() {
        let tasks = parse(row())

        XCTAssertEqual(
            tasks,
            [
                AgentTask(
                    agent: .antigravity, sessionID: "c-1", title: "Notion UX Feedback",
                    cwd: "/Users/me/Repos/buddy q",
                    completedAt: Date(timeIntervalSince1970: 1_796_001_674.417),
                    host: .desktop(bundleID: "com.google.antigravity"), resumeCommand: nil,
                    scenario: AgentScenario.antigravityApp.id)
            ])
    }

    func testConversationsStillWorkingAreSkipped() {
        XCTAssertEqual(parse(row(status: "CASCADE_RUN_STATUS_RUNNING")), [])
        XCTAssertEqual(parse(row(notFullyIdle: 1)), [])
        XCTAssertEqual(parse(row(killed: 1)), [])
        XCTAssertEqual(parse(row(steps: 0)), [])
    }

    /// Subagents a conversation spawns are steps of its run, not conversations
    /// the user opens.
    func testChildConversationsAreSkipped() {
        XCTAssertEqual(parse(row(parent: "c-0")), [])
        XCTAssertEqual(parse(row(depth: 1)), [])
    }

    func testAnUntitledConversationFallsBackToItsFolder() {
        XCTAssertEqual(
            parse(row(title: "  ")).map(\.title),
            [AgentTask.fallbackTitle(cwd: "/Users/me/Repos/buddy q")])
    }

    func testAConversationWithNoLocalWorkspaceHasNoDirectory() {
        XCTAssertEqual(parse(row(workspaces: "[]")).map(\.cwd), [nil])
        XCTAssertEqual(parse(row(workspaces: #"[\"vscode-remote://ssh/x\"]"#)).map(\.cwd), [nil])
        XCTAssertEqual(parse(row(workspaces: "not json")).map(\.cwd), [nil])
    }

    /// Columns an older schema may lack read as their defaults.
    func testARowWithOnlyTheEssentialColumnsStillCounts() {
        let tasks = AntigravityActivitySource.parse(
            #"[{"id":"c-2","status":"CASCADE_RUN_STATUS_IDLE","step_count":3,"modified":10}]"#)

        XCTAssertEqual(tasks.map(\.sessionID), ["c-2"])
        XCTAssertEqual(tasks.map(\.cwd), [nil])
        XCTAssertEqual(tasks.map(\.completedAt), [Date(timeIntervalSince1970: 10)])
    }

    func testMalformedOutputYieldsNothing() {
        XCTAssertEqual(AntigravityActivitySource.parse(""), [])
        XCTAssertEqual(AntigravityActivitySource.parse("not json"), [])
        XCTAssertEqual(AntigravityActivitySource.parse(#"[3, {"id":"x"}]"#), [])
    }

    func testReadsTheSummaryTableThroughTheRunner() {
        let runner = StubSQLite(rows: "[" + row() + "]")
        let source = AntigravityActivitySource(database: database, runner: runner)

        XCTAssertEqual(source.completedTasks().map(\.sessionID), ["c-1"])
        XCTAssertEqual(runner.lastDatabase, database)
        XCTAssertTrue(runner.lastSQL?.contains("from conversation_summaries") == true)
    }

    /// `last_modified_time` is text like `2026-11-30 01:21:14.416645+00:00`;
    /// SQLite turns it into epoch seconds.
    func testTheQueryConvertsTheModifiedTimeToEpochSeconds() throws {
        let sql = AntigravityActivitySource.sql
        XCTAssertTrue(sql.contains("julianday(last_modified_time)"))
    }

    func testNoDatabaseMeansNoRuns() {
        let source = AntigravityActivitySource(database: database, runner: StubSQLite(rows: nil))

        XCTAssertEqual(source.completedTasks(), [])
        XCTAssertNil(source.liveSessionIDs(processes: NoProcessInspecting()))
    }

    /// Deleting a conversation in Antigravity removes its summary row.
    func testTheOpenConversationsAreTheOnesStillListed() {
        let source = AntigravityActivitySource(
            database: database, runner: StubSQLite(rows: #"[{"id":"a"},{"id":"b"},{"x":1},3]"#))

        XCTAssertEqual(source.liveSessionIDs(processes: NoProcessInspecting()), ["a", "b"])
    }

    func testTheStandardDatabaseLivesUnderGemini() {
        let runner = StubSQLite(rows: "[]")
        _ = AntigravityActivitySource.standard(
            home: URL(fileURLWithPath: "/Users/me"), runner: runner
        ).completedTasks()

        XCTAssertEqual(
            runner.lastDatabase?.path, "/Users/me/.gemini/antigravity/conversation_summaries.db")
    }

    func testTheStandardScannerWatchesAntigravity() {
        let rows = "[" + row(id: "agy") + "]"
        let tasks = AgentActivityScanner.standard(
            home: URL(fileURLWithPath: "/nonexistent"), sqlite: StubSQLite(rows: rows)
        ).completedTasks()

        XCTAssertTrue(tasks.contains { $0.agent == .antigravity && $0.sessionID == "agy" })
    }

    // MARK: - Sidebar and window

    func testASidebarLinkOpensTheConversationItsURLNames() {
        let opens = AntigravitySidebar.linkOpens
        XCTAssertTrue(opens("https://127.0.0.1:57880/c/c-1", "c-1"))
        XCTAssertTrue(opens("https://127.0.0.1:57880/c/c-1?pane=x", "c-1"))
        XCTAssertFalse(opens("https://127.0.0.1:57880/c/c-10", "c-1"))
        XCTAssertFalse(opens("https://127.0.0.1:57880/p/c-1", "c-1"))
        XCTAssertFalse(opens(nil, "c-1"))
        XCTAssertFalse(opens("not a url", "c-1"))
    }

    /// The window is titled after the open conversation, cut to about 25
    /// characters with a trailing "...".
    func testTheWindowShowsAConversationWhoseTitleItAbbreviates() {
        let shows = AntigravityActivitySource.windowShows
        XCTAssertTrue(shows("AGENTS Handof Reading and...", "AGENTS Handof Reading and Tasks"))
        XCTAssertTrue(shows("Short title", "Short title"))
        XCTAssertFalse(shows("Short title", "Short title, longer"))
        XCTAssertFalse(shows("Notion UX Feedback BuddyQ...", "AGENTS Handof Reading and Tasks"))
        XCTAssertFalse(shows("Antigravity", "AGENTS Handof Reading and Tasks"))
        XCTAssertFalse(shows("...", "AGENTS"))
        XCTAssertFalse(shows(nil, "AGENTS"))
    }

    /// island cuts long titles to 72 characters plus "…"; the window cuts
    /// sooner, so the window's prefix still matches.
    func testAWindowTitleMatchesAConversationTitleIslandTruncated() {
        let long = String(repeating: "x", count: 80)
        let listed = TaskTitle.resolve(title: long, lastMessage: nil, cwd: nil)

        XCTAssertTrue(
            AntigravityActivitySource.windowShows(String(repeating: "x", count: 25) + "...", listed)
        )
    }

    /// Antigravity formats `document.title` as `<title> - <project> - Antigravity`
    /// (or `<title> - Antigravity`), then cuts at 25 characters with "..." and
    /// may append an SSH/WSL badge. Titles shorter than 25 characters keep part
    /// or all of that suffix in the window title.
    func testAWindowTitleWithProjectAndAppSuffixStillMatchesShortTitles() {
        let shows = AntigravityActivitySource.windowShows
        XCTAssertTrue(shows("脆弱正则 -> 智能化 - buddy-q - A...", "脆弱正则 -> 智能化"))
        XCTAssertTrue(shows("Trase 面试信息同步与 Notion 总结 -...", "Trase 面试信息同步与 Notion 总结"))
        XCTAssertTrue(shows("Fix bug - Antigravity", "Fix bug"))
        XCTAssertTrue(shows("Hi - app - Antigravity", "Hi"))
        XCTAssertTrue(shows("脆弱正则 -> 智能化 - buddy-q - A... (SSH: devbox)", "脆弱正则 -> 智能化"))
        XCTAssertTrue(shows("Fix bug - Antigravity (WSL: Ubuntu)", "Fix bug"))
        XCTAssertTrue(shows("Fix bug (v2)", "Fix bug (v2)"))
        XCTAssertFalse(shows("Foo - Bar", "Foo"))
        XCTAssertFalse(shows("Other - buddy-q - Antigra...", "脆弱正则 -> 智能化"))
    }

    /// The Hub web area exposes `https://127.0.0.1:<port>/c/<id>` alongside
    /// built-in browser tabs; only loopback `/c/<id>` URLs identify the open
    /// conversation.
    func testOpenConversationIDReadsOnlyLoopbackHubURLs() {
        let open = AntigravitySidebar.openConversationID
        XCTAssertEqual(
            open([
                "https://chatgpt.com/c/not-antigravity",
                "about:blank",
                "data:text/html,<html></html>",
                "https://127.0.0.1:56157/c/5b43c120-3aff-4cf8-bc16-99006744cfad?project=p-1",
            ]),
            "5b43c120-3aff-4cf8-bc16-99006744cfad")
        XCTAssertEqual(open(["http://localhost:8080/c/c-2"]), "c-2")
        XCTAssertEqual(open(["https://[::1]:56157/c/c-3"]), "c-3")
        XCTAssertNil(open(["https://127.0.0.1:56157/"]))
        XCTAssertNil(open(["https://127.0.0.1:56157/c/"]))
        XCTAssertNil(open(["https://127.0.0.1:56157/c/a/b"]))
        XCTAssertNil(open(["ftp://127.0.0.1:56157/c/c-1"]))
        XCTAssertNil(open(["not a url"]))
    }

    /// When the Hub URL is available, conversation id wins over the window
    /// title — surviving renames and distinguishing colliding prefixes; when no
    /// Hub conversation URL is present, it falls back to window title matching.
    func testHubURLMatchesByConversationIDAndFallsBackToWindowTitle() {
        let hubURL = ["https://127.0.0.1:56157/c/c-1?project=p"]
        // Renamed after island ingested it: title disagrees, id matches.
        XCTAssertTrue(
            AntigravityActivitySource.shows(
                windowTitle: "脆弱正则 -> 智能化 - buddy-q - A...",
                webURLs: hubURL,
                sessionID: "c-1",
                title: "Meta HR Interview Brief"))
        // Two conversations share a 25-char prefix: title would collide, id rejects.
        XCTAssertFalse(
            AntigravityActivitySource.shows(
                windowTitle: "AGENTS Handof Reading and...",
                webURLs: hubURL,
                sessionID: "c-2",
                title: "AGENTS Handof Reading and Tasks"))
        // No Hub URL yet: falls back to title matching.
        XCTAssertTrue(
            AntigravityActivitySource.shows(
                windowTitle: "脆弱正则 -> 智能化 - buddy-q - A...",
                webURLs: [],
                sessionID: "c-1",
                title: "脆弱正则 -> 智能化"))
    }
}

private struct StubSQLite: SQLiteQuerying {
    let rows: String?
    final class Box: @unchecked Sendable {
        var sql: String?
        var database: URL?
    }
    let box = Box()

    var lastSQL: String? { box.sql }
    var lastDatabase: URL? { box.database }

    func query(database: URL, sql: String) -> String? {
        box.sql = sql
        box.database = database
        return rows
    }
}
