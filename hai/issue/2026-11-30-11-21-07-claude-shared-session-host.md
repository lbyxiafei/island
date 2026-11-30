---
type: bug
name: claude-shared-session-host
title: "同一 Claude 会话被终端与 remote-control 同时占用时，点击跳到无窗口的进程"
status: solved
created_ts: 2026-11-30T11:21:07-08:00
updated_ts: 2026-11-30T11:23:27-08:00
---

> 总纲：[ISSUES.md](../ISSUES.md)

## 背景

用户（2026-11-30）复现：pet 上点 compounding 的 Claude Code 任务，回不到终端，只复制了 `claude --resume`。日志：`no app hosts pid 30531: chain [30531, 19706, 19701, 19700]`。

根因：会话 `7cb18192…` 同时有两个进程、两份 `~/.claude/sessions/<pid>.json`，sessionId 相同：
- 23092：tmux `job:1.1` 里的 `claude --resume`（entrypoint `cli`，updatedAt 1796066396652）
- 30531：后台 `claude remote-control`（`tmux -L rc`，无 client）spawn 的子进程（entrypoint `sdk-cli`，updatedAt 1795900247628）

`liveHosts` / `completedTasks` 按目录顺序遍历，同一 sessionId 后读到的覆盖先读到的，结果把宿主定成了无窗口的 30531。

## 期望结果

同一 sessionId 有多份活着的 session 文件时，取 `updatedAt` 最新的那份（用户正在用的那个）作为宿主与任务来源。

## 备注

- 全程在独立 worktree（`../.worktree/<repo>-<slug>`）中完成，合回 master 前 `make verify` 全过，流程见 AGENTS.md / Workflow / Worktree 与 Ship

# History

## 2026-11-30T11:21:16-08:00: new -> in-progress

Scope-check: PLAN § Scope（回到任务）；用户复现。

## 2026-11-30T11:23:27-08:00: in-progress -> solved

同一 sessionId 有多份 ~/.claude/sessions/<pid>.json 时（终端 claude --resume 与后台 claude remote-control 子进程同时持有），completedTasks 与 liveHosts 改为只取 updatedAt 最新的一份（无 updatedAt 视为最旧）；之前按目录顺序后读者覆盖，宿主落到无窗口的 remote-control 进程。真机：--scan-agents 下 7cb18192 的宿主由 30531 变为 23092（tmux job:1.1），scenario 为 claude-code.terminal。未覆盖：两份文件都在被用户交替驱动时，宿主跟随最近一次更新切换。make verify 全过、覆盖率 100%。
