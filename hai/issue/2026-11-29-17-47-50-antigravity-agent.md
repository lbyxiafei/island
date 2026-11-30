---
type: feat
name: antigravity-agent
title: "接入 Antigravity：完成的对话进未读，点击打开该对话"
status: solved
created_ts: 2026-11-29T17:47:50-08:00
updated_ts: 2026-11-29T17:53:08-08:00
---

> 总纲：[ISSUES.md](../ISSUES.md)

## 背景

用户（2026-11-29）要求增加 Antigravity（Google，`/Applications/Antigravity.app`，bundle id `com.google.antigravity`，Electron）。对话方案已确认（"ok"）。

## 调研（本机实测，Antigravity language server 2.36.0）

- 完成信号：`~/.gemini/antigravity/conversation_summaries.db` 表 `conversation_summaries`，一行一个对话。`status` 运行中为 `CASCADE_RUN_STATUS_RUNNING`，结束为 `CASCADE_RUN_STATUS_IDLE`；另有 `not_fully_idle`、`killed`；`parent_conversation_id` / `nesting_depth` 标子对话
- 标题 `title`，工作区 `workspace_uris`（JSON 数组 `file://…`），完成时间 `last_modified_time`（`2026-11-30 01:21:14.416645+00:00`，UTC）。实测在 app 里切换/查看对话不会改它，只有 run 结束才会
- 深链：`antigravity://` 只认 `open?prompt=&project=`（回首页/新草稿）、`teleport/ai_studio`、插件市场，**没有单个对话的链接**
- 侧栏（AX）：每个对话一行，行内 `AXLink` 的 `AXURL` 为 `https://127.0.0.1:<port>/c/<conversation_id>`，对它 `AXPress` 即切到该对话（实测成功，窗口标题随之变化）
- 窗口标题 = 当前对话标题，超过约 25 字截断加 `...`（如 `AGENTS Handof Reading and...`）

## 期望结果 / 设计

1. `AgentKind.antigravity` + profile + scenario `antigravity.app`
2. `AntigravityActivitySource`：经 `SQLiteQuerying` 读上表；`IDLE`、非 `not_fully_idle`、非 `killed`、非子对话、`step_count > 0` 的行算一次完成的 run
3. 点击：把 app 拉到前台，再用 AX 按 URL 以 `/c/<id>` 结尾的侧栏链接；无辅助功能权限或找不到行时停在 app 前台。与 DeepSeek 共用「首次询问一次辅助功能权限」逻辑
4. 在看判定：Antigravity 在前台且窗口标题（去掉 `...`）是该对话标题的前缀，视为已读
5. 菜单栏辅助功能提示覆盖 Antigravity
6. 文档：`hai/reference/agents/README.md` 新增一节；CONTEXT / README 的 agent 列表

非目标：读 `conversations/*.db` 的正文；对话级通知内容摘要。

## 备注

- 全程在独立 worktree（`../.worktree/<repo>-<slug>`）中完成，合回 master 前 `make verify` 全过，流程见 AGENTS.md / Workflow / Worktree 与 Ship

# History

## 2026-11-29T17:48:03-08:00: new -> in-progress

Scope-check: PLAN § Scope（监视本机 AI AGENT、回到任务）；用户在会话中确认方案。

## 2026-11-29T17:53:08-08:00: in-progress -> solved

新增 AgentKind.antigravity + AntigravityActivitySource（经 sqlite3 读 ~/.gemini/antigravity/conversation_summaries.db，IDLE 且非子对话/非 killed/非 not_fully_idle 的行算一次完成的 run）。点击 = 激活 app + AX 按侧栏里 URL 为 /c/<id> 的链接（与 DeepSeek 共用一次辅助功能询问）；可见性按窗口标题前缀判断（TaskWindow）；菜单辅助功能提示覆盖 Antigravity。真机：--scan-agents 列出本机 3 个对话（标题/目录/完成时间正确）；--open-task 在两个对话间来回切换成功，窗口标题随之变化。未覆盖：折叠 project 下的对话、运行中被用户停止的一轮的 status、窗口标题前缀相同的两个对话。make verify 全过、覆盖率 100%。
