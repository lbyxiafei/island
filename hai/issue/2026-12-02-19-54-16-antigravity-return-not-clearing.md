---
type: bug
name: antigravity-return-not-clearing
title: "Antigravity: 自己返回对话页面时 pet 气泡不消失"
status: solved
created_ts: 2026-12-02T19:54:16-08:00
updated_ts: 2026-12-02T19:59:50-08:00
---

> 总纲：[ISSUES.md](../ISSUES.md)

## 背景

用户（2026-12-02）反馈：自己切回 Antigravity（agy）页面时，pet 上对应的未读气泡不消失，只能手动点开或点 × 关掉。

真机 AX 实测根因（Antigravity 2.37.0，Electron `BaseWindow`）：

1. Antigravity 前端的 `document.title` 实际格式是 `<对话标题> - <项目名> - Antigravity`（无项目时为 `<对话标题> - Antigravity`），`dist/utils.js` 的 `handleTitleUpdate` 再按 25 字符截断加 `...`（远程窗口还会拼 ` (SSH: …)` / ` (WSL: …)`）。
   - 实测打开对话「`脆弱正则 -> 智能化`」（11 字）时，窗口标题为 `脆弱正则 -> 智能化 - buddy-q - A...`。
   - 此前 `AntigravityActivitySource.windowShows` 假设窗口标题只有对话标题本身，去掉 `...` 后做 `listed.hasPrefix(shown)`；仅当对话标题 ≥ 25 字把后缀截掉时碰巧命中，所有 < 25 字的标题（特别是中文标题）全军覆没。
2. 同一个聚焦窗口内，Hub 的 `AXWebArea`（浅层遍历 23 个节点，实测约 2.2 ms，不进入页面 DOM）直接暴露了当前打开的 URL：`https://127.0.0.1:<port>/c/<conversation_id>?project=...`，自带精确的 `conversation_id`——不受标题截断、项目后缀、重命名或同前缀冲突影响。

## 期望结果

1. Antigravity 在前台时，优先读取聚焦窗口内 Hub `AXWebArea` 的 URL（`/c/<conversation_id>`）与 `task.sessionID` 精确比对；
2. 拿不到 Hub URL 时回落到 `windowShows`，正确处理 ` - <project> - Antigravity` / ` - Antigravity` 后缀（含 25 字符截断边界）及 ` (SSH: …)` / ` (WSL: …)` 尾标；
3. 单次可见性探测对同一个聚焦窗口只查一次 AX；
4. 切回对应 Antigravity 对话后，pet 气泡与菜单栏未读数自动消除。

## 备注

- 全程在独立 worktree（`../.worktree/<repo>-<slug>`）中完成，合回 master 前 `make verify` 全过，流程见 AGENTS.md / Workflow / Worktree 与 Ship

# History

## 2026-12-02T19:54:16-08:00: new -> in-progress

Scope-check: PLAN § Scope（已支持的 agent 的可见性与未读消除）；用户复现。

## 2026-12-02T19:59:50-08:00: in-progress -> solved

根因：Antigravity 将窗口标题写成 <对话标题> - <项目> - Antigravity（或 <对话标题> - Antigravity）并按 25 字符截断加 ...，短于 25 字的标题（尤其是中文标题）会把后缀带进窗口标题导致 windowShows 前缀匹配失败。修复：TaskViewPlan.checkWindow 携带 sessionID，TaskVisibilityProbe 对 Antigravity 聚焦窗口浅层读取 AXWebArea URL（https://127.0.0.1:<port>/c/<id>，单次 poll 缓存结果、不进入页面 DOM），优先按 conversation_id 精确匹配；拿不到 Hub URL 时回落到修正后的 windowShows（支持项目/应用后缀、25 字截断边界及 SSH/WSL 尾标）。真机验证：对真实 Antigravity 窗口跑 tasksInView，当前打开的「脆弱正则 -> 智能化」准确判为 IN-VIEW，其余 21 个对话均为 hidden。未覆盖：Antigravity 刚启动尚未建立 AXWebArea 的首轮冷启动（此时走已修复的 windowShows 回落）。make verify-strict 全过、覆盖率 100%，随 0.2.17 发布。
