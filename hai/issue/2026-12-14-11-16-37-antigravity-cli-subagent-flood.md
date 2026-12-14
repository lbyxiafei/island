---
type: bug
name: antigravity-cli-subagent-flood
title: "Antigravity: CLI 批量任务与子 agent 刷屏且挤占最近 100 条查询窗口"
status: solved
created_ts: 2026-12-14T11:16:37-08:00
updated_ts: 2026-12-14T11:19:55-08:00
---

> 总纲：[ISSUES.md](../ISSUES.md)

## 背景

用户（2026-12-14）截图反馈：菜单栏未读角标飙到 `123`，下拉列表前 10 条全是 `buddyq-agy-bare-workspace`，导致 island 基本不可用。

本机 `~/.gemini/antigravity/conversation_summaries.db` 实测根因：

1. **CLI 批量任务与具名 agent 混入桌面会话列表**：`agy` CLI（如 BuddyQ 评测脚本调用的无头 `agy --agent buddyq-bare`、`agy-ab-*`、`buddyq-agy-empty-*` 等）与 Antigravity 桌面版共用同一张 `conversation_summaries` 表，但字段特征截然不同：
   - 桌面版顶层对话（80 条）：`source = ""`、`app_data_dir = "antigravity"`、`agent_name = ""`、`parent_conversation_id = ""`、`nesting_depth = 0`；
   - 桌面版子 agent（116 条，`research` / `image-generator` / `self` / `browser`）：`parent_conversation_id != ""`、`nesting_depth = 1`、`agent_name != ""`（此前 Swift 侧已按 `parent` / `depth` 跳过）；
   - `agy` CLI 批量运行（629 条，其中 `buddyq-bare` 328 条、其余无标题 CLI 300 条）：`source = "CORTEX_TRAJECTORY_SOURCE_CLI"`、`app_data_dir = "antigravity-cli"`、`project_id = "default-cli-project"`，但 `parent_conversation_id = ""`、`nesting_depth = 0`。此前 `AntigravityActivitySource` 未过滤 `source`、`app_data_dir` 和 `agent_name`，全部被当成 `antigravity.app` 桌面任务入库；且这些会话不存在于桌面版侧栏，点击无法跳转。
2. **SQL `LIMIT 100` 发生在过滤之前**：`AntigravityActivitySource.sql` 原先不带 `WHERE` 直接 `ORDER BY last_modified_time DESC LIMIT 100`。当最近 100 条被 CLI 批量任务或大量子 agent 占满时（实测当前 100 条里 95 条为 `buddyq-agy-bare-workspace`、0 条为桌面版对话），真正的 Antigravity 桌面版对话会被完全挤出查询窗口而漏检。

## 期望结果

1. `AntigravityActivitySource` 仅采集 Antigravity 桌面版顶层对话：过滤 `source == "CORTEX_TRAJECTORY_SOURCE_CLI"`、非桌面 `app_data_dir`（只接受空或 `"antigravity"`）、以及非空 `agent_name`（与既有的 `parent_conversation_id` / `nesting_depth` 双重兜底）；
2. 上述条件前置进 SQL `WHERE`（在 `ORDER BY last_modified_time DESC LIMIT 100` 之前执行），避免 CLI 任务或子 agent 挤占最近 100 条窗口；`liveSessionIDs` 同步保持一致过滤；
3. `parse(_:)` 侧保留等价校验，兼容缺省列的旧 schema JSON；
4. 真机 `--scan-agents` 验证只返回桌面版顶层对话，不再出现 `buddyq-agy-bare-workspace` 等 CLI/子 agent 条目。

## 备注

- 全程在独立 worktree（`../.worktree/<repo>-<slug>`）中完成，合回 master 前 `make verify` 全过，流程见 AGENTS.md / Workflow / Worktree 与 Ship

# History

## 2026-12-14T11:16:37-08:00: new -> in-progress

Scope-check: PLAN § Scope（已支持的 agent 的完成检测与未读准确度）；用户截图复现。

## 2026-12-14T11:19:55-08:00: in-progress -> solved

根因：agy CLI 批量任务（source=CORTEX_TRAJECTORY_SOURCE_CLI、app_data_dir=antigravity-cli、agent_name=buddyq-bare 等）与桌面版共用 conversation_summaries 表且 parent_conversation_id 为空、nesting_depth 为 0，全部被当成 antigravity.app 入库；同时原 SQL 在过滤前执行 ORDER BY last_modified_time DESC LIMIT 100，导致 629 条 CLI/子 agent 记录把全部桌面版对话挤出前 100 条窗口（实测 95/100 为 buddyq-agy-bare-workspace，0 条桌面对话）。修复：在 SQL WHERE 阶段（LIMIT 100 之前）与 parse(_:) 同步过滤 parent_conversation_id=''、nesting_depth=0、agent_name=''、source!='CORTEX_TRAJECTORY_SOURCE_CLI'、app_data_dir in ('','antigravity')；liveSessionIDs 同步加相同过滤。真机验证：--scan-agents 从 95 条全为 buddyq-agy-bare-workspace 恢复为 76 条真实桌面版对话（0 条 CLI/子 agent），--live-sessions 报 80 open。未覆盖：未来若引入非 CLI 的其他无头 source 值且复用 app_data_dir='antigravity' 且不设 agent_name。make verify-strict 全过、覆盖率 100%，随 0.2.18 发布。
