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
