# island

[English](README.md) | **简体中文**

监视本机 AI Agent 的运行活动，在 session / task 完成时于屏幕中央上方弹出一个悬浮窗。

![island：任务完成时弹出，点一下跳回对应终端 tab；或按 ⌃⌘, 输入过滤，回车直达对应 tmux 窗口](docs/demo.gif)

▶ [在 YouTube 上看 60 秒介绍视频](https://youtu.be/1aLZ_5ponIc) · [English](https://youtu.be/0XrcqU0VyXI)

> **当前处于 MVP 阶段**：POC（app 流程、global hotkey、菜单栏、开机自启、快捷键配置）已完成；MVP 正在做 agent 检测与展示 UX，详见 `hai/PLAN.md`。

## 现在能做什么

- **检测本机已完成的 agent run**：支持 Claude Code（terminal）、Claude 桌面版（聊天）、pi（terminal）、Codex（CLI + 桌面）、DeepSeek Harness 与 Antigravity（桌面；点击经辅助功能在侧栏选中该对话）；完成信号、任务身份、标题、宿主进程的调研见 `hai/reference/agents/README.md`
- 任务完成时自动弹出悬浮窗，里面是任务列表（未读优先，未读左侧有红点）；hover 会暂停自动隐藏
- 任务标题优先用 agent 自己的 title，没有就显示**最后一条消息**，再没有才回退到目录名
- 点击任务后**悬浮窗随即收起**，并直接跳到那个任务所在的 tab：tmux 切到对应 session/window/pane，cmux / Ghostty / Terminal / iTerm2 切到对应 tab，VS Code 切到对应终端 tab（island 启动时自动安装配套扩展，无需配置），桌面 app 打开对应对话；无法定位时把 resume 命令（如 `claude --resume <id>`）贴到剪贴板。首次跳到某个终端 app 时 macOS 会询问一次是否允许 island 控制它。点过后红点消失但条目保留
- 菜单栏图标右侧显示**未读任务数**，菜单里也有一份同样的任务列表（点击即跳回）
- 只统计 island 启动之后完成的 run，不看历史
- 按 `⌃⌘,` 全局召唤屏幕顶部中央的悬浮窗，**不需要任何系统权限授权**（不弹输入监控 / 辅助功能对话框）；悬浮窗显示期间再按一次即可立即收起（toggle）
- 自动弹出的悬浮窗 5 秒后消失（`Settings…` → `Notifications` 里可改秒数，也可以整个关掉弹出；hover 暂停）；用快捷键召唤的则一直停留到你关闭
- **你正看着的任务不打扰**：任务完成时如果它所在的 tab / 窗口就在最前面（tmux 当前 pane、cmux / Ghostty / Terminal / iTerm2 当前 tab、VS Code 当前终端、桌面 app 在前台），不弹出、不计数，列表里照样有它但没有红点；你自己切回一个未读任务的窗口后，几秒内红点和计数也会自动消掉
- 「岛」式外观：面板贴着菜单栏下沿垂下，底部大圆角；标题行：自动弹出时是 `● N new`（没有未读是 `All caught up`）+ 快捷键；召唤时整行就是搜索框，右侧是 `N new` 小胶囊；每行是数字键帽 + agent 图标（未读在图标角上带红点）+ 标题 + `目录 • agent` + 右侧短时间（now / 3m / 2h）；选中行是半透明描边胶囊
- 用快捷键 / 菜单召唤时可以直接打字过滤任务，`↑↓` 选择、`↩` 打开、`⌘1–9` 直达、`⌘,` 打开设置、`esc` 或点别处关闭；任务完成自动弹出时不抢焦点，只能鼠标点
- `Settings…` 分 `General`（快捷键）/ `Appearance`（主题、键盘提示）/ `Notifications`（弹出）/ `Agents` / `Updates` / `Feedback` 六个 tab
- `Settings…` → `Feedback`：写几句话，用邮件发出、打开预填好的 GitHub issue，或者复制下来；会自动附上 island 与 macOS 版本
- `Settings…` → `Agents` 列出 island 支持的每个 agent 及其场景（如 Claude Code 的终端 CLI / 编辑器扩展 / Claude app 内 / SDK，Codex 的桌面 app / 终端 CLI / `codex exec`），写明怎么检测、点击后会怎样；每个场景、每个 agent 都可以单独关掉，关掉的场景不计数、不弹出、不进列表
- `Settings…` → `Appearance` 里可以关掉底部的键盘提示（`Show keyboard hints`）；可选主题：System（浅色 Sand / 深色 Lagoon）/ Lagoon / Coral / Sand / Midnight，立即生效
- 悬浮窗不会出现在窗口切换器里
- 菜单栏常驻一个 island 图标：一眼看出它在跑，可手动召唤、开关召唤快捷键、改快捷键、切换开机自启、退出
- 快捷键可以随时 on / off：关掉后键位还给系统，配置仍然保留，随时可以再打开
- 改快捷键时直接**按组合键录制**（不用记语法），并有一键 `Clear` 清空
- 支持开机 / 登录自启（`SMAppService`，可在系统设置的登录项里关掉）
- 构建与运行只需要本机 Xcode，**不需要 Apple Developer 账号**（没有证书时 ad-hoc 签名，只能本机用）；有 Developer ID 证书时 `scripts/release.sh` 产出**已签名 + 已公证**的 dmg，别人下载后可直接打开，不会被 Gatekeeper 拦

## 安装

```bash
brew install lbyxiafei/tap/island
```

升级 `brew upgrade island`，也可以在 app 里升级：有新版本时 `Settings…` → `Updates` 会带红点，点一下就升级并重启。卸载 `brew uninstall island`（`brew uninstall --zap island` 连设置一起清掉）。app 已签名并公证，装完直接从「应用程序」启动即可。

## 从源码构建

要求 macOS 13+ 与 Xcode（本机在 macOS 26.6.2 / Xcode 26.6 / Swift 6.3.3 上验证过）。零第三方依赖。

```bash
git clone https://github.com/lbyxiafei/island.git
cd island

./scripts/build-app.sh      # 编译并打包成 build/Island.app（有 Developer ID 证书就用它签，否则 ad-hoc）
open build/Island.app       # 启动，无日志输出

# 或者前台运行，配置与事件日志直接打在终端：
./build/Island.app/Contents/MacOS/Island
```

启动时会先自动弹一次悬浮窗，之后按快捷键即可再次召唤。退出：点菜单栏 island 图标 → `Quit island`，或 `pkill -x Island`。

> 想长期使用，建议把 `Island.app` 拷到 `/Applications` 再从那里启动——登录项记的是 app 的路径，放在构建目录里容易被后续构建或清理打扰。

## 打包发布（给别人用）

```bash
./scripts/release.sh 0.2.0  # -> build/dist/island-0.2.0.dmg，已签名、已公证、已 staple
./scripts/publish.sh 0.2.0  # release.sh + 上传到 homebrew tap + 更新 cask + 打 tag v0.2.0
```

dmg 和 cask 放在 [`lbyxiafei/homebrew-tap`](https://github.com/lbyxiafei/homebrew-tap)：dmg 是它的 Release `island-v<version>`，cask 是 `Casks/island.rb`。`publish.sh` 要在已 push 的干净 master 上跑。

需要钥匙串里有 `Developer ID Application` 证书，以及 notarytool 的钥匙串 profile（默认名 `notary`，可用 `ISLAND_NOTARY_PROFILE` 改）。脚本最后用 `spctl` 按 Gatekeeper 的标准检查 app 和 dmg，两者都应是 `accepted, source=Notarized Developer ID`。别人拿到 dmg：打开 → 把 Island 拖进 Applications → 启动即可。

## 配置快捷键

菜单栏图标 → `Settings…` → `General`：点一下录制框，直接按下想要的组合键即可录入（至少含一个 `⌘⌃⌥⇧` 修饰键）。`Apply` 立即生效并记住；`Clear` 清空并关掉快捷键；`Reset to default` 回到内置默认。失败的换绑会自动保留旧快捷键。

快捷键也可以随时停用：录制框上方的 `Enabled` 勾选框、菜单里的 `Summon hotkey` 勾选项，效果一致（关掉后配置保留，随时可再打开）。

快捷键本身是 toggle：悬浮窗已经显示时再按一次会立刻收起，而不是把 5 秒计时重新开始（菜单里的 `Summon overlay` 则始终是“显示”）。

另外两种方式，**应用内设置优先**：

| 方式 | 说明 |
|---|---|
| 菜单栏图标 → `Settings…` | 立即生效并记住；非法组合会当场提示，改坏了会自动保留旧快捷键 |
| 环境变量 `ISLAND_HOTKEY` | 启动时读取，适合一次性试用；被应用内设置覆盖 |

内置默认是 `cmd+ctrl+,`。清掉应用内设置即回到环境变量或默认：

```bash
# 恢复默认快捷键，并重新打开
defaults delete com.commallama.island IslandHotkeyText
defaults delete com.commallama.island IslandHotkeyEnabled
```

## 配置

时长通过环境变量，改完即生效，无需重新构建。

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `ISLAND_HOTKEY` | `cmd+ctrl+,` | 召唤快捷键 |
| `ISLAND_OVERLAY_SECONDS` | `5` | 自动弹出的停留秒数（`Settings…` 里改过则以设置为准） |
| `ISLAND_TASK_LIMIT` | `10` | 悬浮窗展示的任务条数 |
| `ISLAND_AGENT_HOME` | `~` | 从哪个目录读各 agent 的会话数据（`~/.claude`、`~/.pi`、`~/.codex` 等） |

看一下本机现在检测到哪些已完成 run（不会开窗，纯调试）：

```bash
./build/Island.app/Contents/MacOS/Island --scan-agents        # 每行带场景 id（如 claude-code.terminal），被关掉的标 (off)
./build/Island.app/Contents/MacOS/Island --reopen-plan <pid>   # 某个 agent 进程会被怎么跳回
```

任务条数用 `ISLAND_TASK_LIMIT` 调，默认 10。

## 菜单栏

点开菜单栏的 island 图标：

| 菜单项 | 作用 |
|---|---|
| `Summon overlay (⌃⌘,)` | 手动召唤一次（快捷键之外的备用入口） |
| `Summon hotkey` | 召唤快捷键的 on / off 开关，勾选状态即真实状态 |
| `hotkey ⌃⌘, · default` | 当前快捷键及其来源（应用内设置 / 环境变量 / 默认），关掉时显示 `hotkey off` |
| `Settings…` | 分 tab：录制快捷键、开关、清空；选择悬浮窗主题；任务完成时是否弹出、停留几秒；按 agent / 场景开关检测；升级；反馈 |
| `Launch at login` | 开机自启开关，勾选状态即系统真实状态 |
| `Quit island` | 退出 |

图标右侧的数字是未读 agent 任务数（同微信那种角标）。

登录项也可以用命令行检查与开关（必须调用 `.app` 包内的可执行文件）：

```bash
./build/Island.app/Contents/MacOS/Island --login-item-status
./build/Island.app/Contents/MacOS/Island --login-item-enable
./build/Island.app/Contents/MacOS/Island --login-item-disable
```

关闭自启后，也可以在「系统设置 → 通用 → 登录项」里确认。

modifier 可写 `cmd`/`command`/`⌘`、`ctrl`/`control`/`⌃`、`opt`/`option`/`alt`/`⌥`、`shift`/`⇧`；key 是 US 布局的单字符，或 `space` / `tab` / `return` / `escape`（这条语法只有写环境变量 / `defaults` 时才需要，应用内录制不涉及）。

```bash
ISLAND_HOTKEY=cmd+shift+k ISLAND_OVERLAY_SECONDS=2 ./build/Island.app/Contents/MacOS/Island
```

配置值写错时不会崩：回落到默认值，并在 stderr 打一行 `warning`。想只检查配置解析结果：

```bash
./build/Island.app/Contents/MacOS/Island --print-config
```

## 开发

```bash
make verify        # 全部 gate：build / fmt / lint / test / coverage / cycles / issue-check
make help          # 所有可用 target
swift test         # 只跑测试
./scripts/demo.sh  # 用假的 agent 会话跑 island（录演示用）；--check 只打印检测结果
```

| 文件 | 内容 | 维护者 |
|---|---|---|
| `hai/PLAN.md` | goal / non-goal / scope / design / key decisions | 人 |
| `hai/CONTEXT.md` | setup / test / layout / conventions / gotchas，面向 AI Agent | Agent |
| `hai/ISSUES.md` | issue 索引，由 `make issue-sync` 生成 | 工具 |

代码分两层：`Sources/IslandCore`（纯逻辑，不与 UI 框架耦合，测试完整覆盖）与 `Sources/Island`（AppKit / Carbon 装配）。

## 隐私

island 只在本机读取各 agent 的 session / transcript 文件来判断任务是否完成，代码里没有任何网络请求，不上传、不收集数据。

## 支持

island 免费开源（MIT）。如果它帮你省了时间，欢迎在 GitHub 上[赞助](https://github.com/sponsors/lbyxiafei)。

## License

[MIT](LICENSE)
