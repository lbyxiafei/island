import AppKit
import IslandCore

/// Opens one Antigravity conversation: its `antigravity://` links open no
/// single conversation, so the app is brought forward and the conversation's
/// link in the sidebar is pressed through Accessibility. Without the grant
/// (asked for once, shared with DeepSeek) it stays at bringing the app forward.
///
/// Runs on the reopen queue: it waits for the sidebar to render.
extension AgentReopenExecutor {
    func openAntigravityConversation(conversationID: String) {
        let bundleID = AntigravityActivitySource.bundleID
        activate(bundleID: bundleID)
        guard mayUseAccessibility(for: "Antigravity"),
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first
        else { return }
        let sidebar = AXSidebar(pid: app.processIdentifier)
        if sidebar.pressLink(
            waiting: 3, where: { AntigravitySidebar.linkOpens($0, conversationID) })
        {
            log("Antigravity: opened conversation \(conversationID)")
        } else {
            log(
                "Antigravity: conversation \(conversationID) is not in the sidebar; left the app in front"
            )
        }
    }
}
