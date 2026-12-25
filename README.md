# roze-phase2 — 灰姑娘 Boss 第二阶段专用本地调试服务端 / Phase-2-only Cinderella Boss debug server

> 本项目是 **roze 的 fork**（[roze 源头仓库](https://git.xeondev.com/roze/roze)）——一个非官方、实验性的修改版。roze 是 Silver Palace 的开源本地模拟服务端；本 fork 只为一件事而改：**让游戏客户端直接进入第五幕「炉芯、她心」灰姑娘 Boss 战的第二阶段（战场 `107`），并支撑打完这一阶段。**
>
> **本项目作为 roze 的 fork，按设计必须搭配 bloom 使用。** [bloom 源头仓库](https://git.xeondev.com/roze/bloom) 是让游戏客户端与本地模拟服务端通信所必需的客户端补丁/代理；没有 bloom，仅启动本服务端并不能让客户端连接进来。bloom 不包含在本仓库内，需从上游仓库自行获取并按其说明安装。
>
> This project is a **fork of roze** ([upstream roze repository](https://git.xeondev.com/roze/roze)) — an unofficial, experimental modified version. roze is an open-source local server emulator for Silver Palace; this fork has exactly one purpose: **let the game client enter Phase 2 of the Act V "炉芯、她心" Cinderella boss fight (battlefield `107`) directly, and serve that phase.**
>
> **As a fork of roze, this project is by design required to be used together with bloom.** The [upstream bloom repository](https://git.xeondev.com/roze/bloom) provides the client-side patch/proxy needed for the game client to communicate with the local server emulator; without bloom, starting this server alone will not let the client connect. bloom is not included in this repository; obtain and install it from upstream following its instructions.
>
> 本项目仅用于本地单机调试与学习，不修改官方存档，不包含游戏客户端、启动器、代理 DLL 或任何官方资源的分发；与上游及游戏版权方均无关联。原始 `LICENSE`（AGPL-3.0）与上游 README（`UPSTREAM_README.md`）已保留。
>
> For local, single-player debugging and study only. It does not modify official saves and does not ship the game client, launcher, proxy DLL or any official game assets. Not affiliated with upstream or the game's rights holders. The original `LICENSE` (AGPL-3.0) and upstream README (`UPSTREAM_README.md`) are preserved.

---

## 上游源头仓库与配套要求 / Upstream repositories and companion requirement

| 项目 / Project | 源头仓库 / Upstream repository | 在本项目中的角色 / Role here |
|---|---|---|
| **roze** | <https://git.xeondev.com/roze/roze> | Silver Palace 的开源本地模拟服务端；本仓库是它的 **fork**（修改版）。 / Open-source local server emulator for Silver Palace; this repository is a **fork** of it. |
| **bloom** | <https://git.xeondev.com/roze/bloom> | 让游戏客户端与本地模拟服务端通信所需的客户端补丁/代理；**按设计必须搭配使用**，不在本仓库内。 / Client-side patch/proxy required for the game client to talk to the local server; **required by design**, not included here. |

- **中文**：本仓库是 roze 的 fork。roze 负责服务端逻辑，bloom 负责客户端侧；**作为 roze 的 fork，本项目按设计必须搭配 bloom 使用**。只编译、启动本仓库的 `roze.exe` 而不安装 bloom，游戏客户端无法与本地服务端建立通信。请从上面的 bloom 源头仓库获取并按上游说明安装；本仓库不分发 bloom、游戏客户端或任何官方资源。
- **English**: This repository is a fork of roze. roze provides the server side and bloom provides the client-side patch/proxy; **as a fork of roze, this project is by design required to be used together with bloom**. Building and starting this repository's `roze.exe` alone, without bloom installed on the game client, will not let the client communicate with the local server. Obtain bloom from the upstream repository linked above and follow its instructions; this repository does not distribute bloom, the game client or any official assets.

---

## 中文说明

### 1. 项目目的与范围

- **唯一目标**：绕过第一阶段，直接进入并服务灰姑娘 Boss 战的**第二阶段**。
- **不包含**：第一阶段（战场 `106`）的回放、第三阶段（步骤 `11030011` / 临时队 `1054`）的完整流程、**转阶段会卡住这是预期之内的问题**。
- 适用客户端：本地实测于 Silver Palace `1.0.1.21`（Global）Windows 客户端，配合 bloom 代理 DLL 与本地启动工具。其他版本未验证。
- 本仓库只包含服务端源码和脚本；**不包含**游戏客户端、`SilverPalaceClient-Win64-ShippingBase.dll`、也不包含本机的存档或日志。

### 2. 环境要求

- Windows 10/11 x64（脚本为 PowerShell 5.1+，使用 `powershell` 运行）。
- 编译器: **Zig `0.18.0-dev.2015+515fccac4`**（`build.zig` 会校验主版本 0.18；其他版本会直接编译报错）。Zig 仅用于编译，无需安装其他依赖；`build.zig` 会调用 `build/compile-proto.zig` 从 `proto/` 生成协议代码。
- **bloom（必需）**：本仓库是 roze 的 fork，按设计必须搭配 [bloom](https://git.xeondev.com/roze/bloom) 使用——它负责客户端侧的补丁/代理，本仓库只负责服务端。请自行从 bloom 源头仓库获取并按上游说明安装（不在本仓库内）。服务端默认监听 `127.0.0.1:30001`（SDK HTTP）、`127.0.0.1:30002`（DIR HTTP）、`127.0.0.1:30150`（场景 TCP）。

### 3. 编译

先克隆本仓库并进入目录，然后调用 Zig 编译（把 `<path-to-zig>` 换成本机 Zig 解压目录；`-j32` 为并行任务数，可按 CPU 调整）：

```powershell
git clone https://github.com/HeMu32/SilverCinde-Phase2.git
cd .\SilverCinde-Phase2
& '<path-to-zig>\zig.exe' build -j32
```

- 产物：`zig-out\bin\roze.exe`；中间文件在 `.zig-cache\`（两者都已被 `.gitignore` 忽略）。
- **重新编译前必须先停止正在运行的 roze**（Windows 会锁定 exe，否则安装阶段报 `Access Denied`）：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Stop
  ```
- 版本信息：若目录是 git 仓库，`roze version` 会附带提交数与短哈希；否则显示 `0.1.0`。

### 4. 运行

以下命令均在仓库根目录执行：

| 操作 | 一行命令 |
|---|---|
| **启动** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1` |
| **停止** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Stop` |
| **重启** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Restart` |
| **查看状态** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Status` |

脚本行为与约定：

- 只管理**本仓库** `zig-out\bin\roze.exe` 启动的进程；不会结束游戏客户端、bloom、其他目录的 `roze.exe` 或任何别的进程。
- 启动前检查三个端口；若被其他进程占用则直接报错退出，不会杀占用者。若本仓库的 roze 已在运行，则只报告状态（不重复启动）；需要重启用 `-Restart`。
- 启动后等待三个端口就绪并打印 PID；日志写到 `logs\roze-phase2.out.log` 与 `logs\roze-phase2.err.log`（每次启动会先清空这两个文件，需要保留旧日志请自行先备份）。
- 默认存储目录为 `<repo>\roze-storage`（首次启动自动创建，`roze-storage/`、`roze-storage-*/`、`logs/` 均被 `.gitignore` 忽略）。如需复用已有的调试存储：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -StorageDir 'D:\roze-debug\roze-storage-boss-phase2'
  ```
- 其他可选参数：`-LogDir <dir>`、`-SdkPort <port>`、`-DirPort <port>`、`-ScenePort <port>`。相对路径以仓库根目录为基准。
- 也可以直接运行二进制（等价于脚本启动的进程）：
  ```powershell
  .\zig-out\bin\roze.exe serve --storage-dir=.\roze-storage
  ```
- 看实时日志（另开一个 PowerShell 窗口）：
  ```powershell
  Get-Content .\logs\roze-phase2.err.log -Encoding UTF8 -Wait -Tail 30
  ```
- 服务端启动后，在游戏里选择 `Roze` → `确定` 登录即可。**修改服务端后需要重新登录（或重启游戏）**，旧连接不会自动重新拉取任务/性别等数据。

### 5. 调试日志

本构建在保留上游日志的基础上增加了统一时间戳（UTC+8，精确到毫秒）和排障输出，全部写到 stderr（即 `logs\roze-phase2.err.log`）：

- `info(roze-diag): alive rx_packets=... rx_proto=... tx_packets=... hb_rx=... active_conns=...`：每 5 秒一条存活计数，用于区分“服务端空闲/断线”与“客户端卡住”。
- `debug(roze-net): -> <CMD> (<id>) body_len=... frame_len=...`：每个出站 proto 包；`debug(roze-scene): recv proto head cmd=... body_len=...`：每个入站包。
- `info(roze-cmd): <- <CMD> (<id>) len=...` 与 `debug(roze-cmd): head ... body_hex=...`：入站命令及原始 body。
- `info(roze-task)` / `info(roze-temp-team)` / `info(roze-battle)` / `info(roze-login)`：任务快照、临时队、战斗与登录请求的字段摘要。
- 注意：日志较啰嗦（每个包都有 debug 行）。需要更安静时，可在 `src/main.zig` 的 `logFn` 处调整级别过滤，或直接重定向 stderr。

### 6. 相对上游的改动

以本机 `roze-upstream` 工作树（上游 `d7b2cdf` + 本地 Zig 0.18 适配）为基线，本副本的主要改动：

| 文件 | 改动 |
|---|---|
| `src/task_state.zig`（新增） | 内存任务状态：任务 `11030`/类型 `1` 默认种子在步骤 `11030003`，对应动作 `1103000300..1103000303`；`CS_TASK_RESET_REQ` 重置回 `11030003`；步骤 `11030011`（第三阶段）仅保留动作表，未完整实现。 |
| `src/commands/task.zig`（新增） | `CS_REQ_TASK_LIST`、`CS_TASK_ACTION_UPDATE`、`CS_TASK_ACTIVATE_REQ`、`CS_TASK_RESET_REQ`、`CS_TASK_TRACK_DATA_REQ`、`CS_TASK_TRACK_REQ`、`CS_TASK_CANCEL_TRACK_REQ`、`CS_TASK_GET_REQ` 的任务回包，让客户端按步骤 `11030003` 加载。 |
| `src/commands/temp_team.zig`（新增） | 响应 `CS_SET_TMP_TEAM_REQ`：返回 `team_type=7`、`team_id=1053`、`inst_id=900000001`、`character_id=1001`、槽位 1、36 条属性。 |
| `src/commands/stub.zig` | `CS_TMP_CHARACTER_LIST_REQ` 返回临时角色 `100160`（`inst_id=900000001`）；重连用 `CS_ACCOUNT_INFO_QUERY_REQ` 处理器保留并调整。 |
| `src/commands/login.zig` | `SC_FIN_ENTER_MAP` 携带任务快照（任务 `11030`/步骤 `11030003`）；角色性别设为女主（`ENM_GENDER_FEMALE`）；进图无存档点、默认出生点。 |
| `src/commands/battle.zig` | 新增 `CS_CLEAR_BATTLE_DATA_REQ`、`CS_REQ_CHECK_TELEPORT` 处理器；补充战斗进入/开始/离开/查数据的字段日志（`CS_REQ_CHECK_TELEPORT` 解码失败时仅告警、不回包）。 |
| `src/commands/character_team.zig` | 仅增加回包摘要日志。 |
| `src/commands.zig` | 注册 `temp_team` 命名空间；命令日志与 `body_hex` 调试输出。 |
| `src/diag.zig`（新增） | 时间戳日志函数 `logFn`（UTC+8）与每 5 秒存活计数 `monitor`。 |
| `src/main.zig`、`src/main/serve.zig`、`src/roze.zig` | 接入 `diag`（`std_options.logFn`、`monitor` 协程）并导出 `diag`。 |
| `src/main/serve/scene.zig` | 新增重连首包 `CS_ACCOUNT_INFO_QUERY_REQ` 分支（角色 1、`ENM_GENDER_FEMALE`）；连接建立/握手/登录/每包/断线原因日志。 |
| `src/SilverConnectionTcp.zig` | 出站 proto 日志与收/发/心跳计数。 |
| `scripts/start-phase2.ps1`（新增） | 自包含的一行命令启停脚本（不依赖仓库外的工具）。 |

补充说明：

- 角色性别：`RoleBaseInfo.gender` 在 `login.zig`、`stub.zig`、`scene.zig` 三处均为 `.ENM_GENDER_FEMALE`（女主，角色 ID `1001`，Munin）。这是角色级全局性别，会影响主角模型、剧情称呼/语音/立绘等；要换回男主需三处同时改为 `.ENM_GENDER_MALE` 并重新编译。
- 任务与进度是**进程内内存状态**（`task_state.current_step_id`），不写入磁盘；重启服务端后总是回到第二阶段 `11030003`。
- 服务端玩家存储（`roze-storage` 或 `-StorageDir` 指定的目录）是 roze 自己的本地调试存档，与官方服务器存档无关。

### 7. 已验证与已知限制（2026-12-25，本地 Windows 10）

已验证（在本地用 bloom + QuickLaunch 启动 Silver Palace `1.0.1.21`，配合本构建）：

- 登录后任务快照为任务 `11030`/步骤 `11030003`，客户端上报动作 `1103000300`、`1103000303`、`1103000301`、`1103000302`，并发出 `CS_ENTER_BATTLE`/`CS_START_BATTLE`（战场 `107`）；临时队 `1053` 返回成功。
- 第二阶段本身大致可正常进行（“二阶段本身大致是正常的”）。
- 已知限制：第二阶段结束后转第三阶段时，客户端会显示“网络重连中”；通往第三阶段（步骤 `11030011`、临时队 `1054`）的网络流程尚未实现。第一阶段（战场 `106`）被直接跳过。

### 8. 许可证与致谢

- **roze 源头仓库**：<https://git.xeondev.com/roze/roze>，作者 xeondev 及贡献者。本仓库是 roze 的 fork（修改版），保留 `LICENSE`（GNU AGPL-3.0）与 `UPSTREAM_README.md`，按 AGPL-3.0 分发。
- **bloom 源头仓库**：<https://git.xeondev.com/roze/bloom>。bloom 是客户端侧补丁/代理，本 fork 按设计必须搭配它使用；bloom 不属于本仓库，需从上游获取。
- 感谢 bloom 与 QuickLaunch 等社区工作，它们不属于本仓库。

---

## English

### 1. Purpose and scope

- **Single goal**: skip Phase 1 and serve **only Phase 2** of the Cinderella boss fight in Act V ("炉芯、她心").
- How: the server seeds main quest `11030` at step `11030003` (the Phase-2 entry) and answers the requests that step needs: task list/action updates, temporary team `1053`, temporary character `100160`, battle data, teleport/clear-battle acks, etc.
- **Out of scope**: replaying Phase 1 (battlefield `106`), and the complete Phase-3 flow (step `11030011`, temporary team `1054`). Phase 3 is not implemented.
- Known limitation: Phase 2 itself plays roughly normally, but **when Phase 2 ends and the client tries to move to Phase 3 it gets stuck at "网络重连中" (reconnecting)**; the network responses needed for that transition are not implemented yet.
- Tested against the local Silver Palace `1.0.1.21` (Global) Windows client with the bloom proxy DLL and a local launcher. Other versions are unverified.
- This repository contains server source only. It does **not** contain the game client, `SilverPalaceClient-Win64-ShippingBase.dll`, QuickLaunch, Alya, local logs or saves.

### 2. Requirements

- Windows 10/11 x64 with PowerShell 5.1+.
- **Zig `0.18.0-dev.2015+515fccac4`** (required by `build.zig`; other versions fail at compile time). No other build dependencies; the protocol code is generated from `proto/` by `build/compile-proto.zig`.
- **bloom (required)**: this repository is a fork of roze and is by design required to be used together with [bloom](https://git.xeondev.com/roze/bloom), which provides the client-side patch/proxy; this repository provides the server side only. Obtain and install bloom from its upstream repository following its instructions (not included here). Default listen addresses: `127.0.0.1:30001` (SDK HTTP), `127.0.0.1:30002` (DIR HTTP), `127.0.0.1:30150` (scene TCP).

### 3. Building

Clone the repository, enter its root and invoke Zig (replace `<path-to-zig>` with your own Zig installation directory; `-j32` is the parallel job count):

```powershell
git clone https://github.com/HeMu32/SilverCinde-Phase2.git
cd .\SilverCinde-Phase2
& '<path-to-zig>\zig.exe' build -j32
```

- Output: `zig-out\bin\roze.exe`; intermediate files go to `.zig-cache\` (both git-ignored).
- **Stop any running roze from this repository before rebuilding** (Windows locks the exe; otherwise install fails with `Access Denied`):
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Stop
  ```
- `roze version` appends commit count and short hash when built inside a git checkout; otherwise it prints `0.1.0`.

### 4. Running (one-liners)

Run from the repository root:

| Action | One-line command |
|---|---|
| **Start** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1` |
| **Stop** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Stop` |
| **Restart** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Restart` |
| **Status** | `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -Status` |

Script behaviour and defaults:

- Manages **only** `roze.exe` built from this repository (`zig-out\bin\roze.exe`). It never stops the game client, bloom, or `roze.exe` from other directories.
- Before starting it checks the three ports; if another process holds one, it fails with an error instead of killing that process. If this repository's roze is already running it just reports status (use `-Restart` to replace it).
- Waits until all three ports are listening, prints the PID, and writes logs to `logs\roze-phase2.out.log` and `logs\roze-phase2.err.log`. Both log files are truncated on each start, so back up any log you want to keep.
- Default storage is `<repo>\roze-storage` (created on first start; git-ignored along with `roze-storage-*/` and `logs/`). To reuse an existing debug storage directory, pass `-StorageDir`:
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-phase2.ps1 -StorageDir 'D:\roze-debug\roze-storage-boss-phase2'
  ```
- Other options: `-LogDir <dir>`, `-SdkPort <port>`, `-DirPort <port>`, `-ScenePort <port>`. Relative paths are resolved against the repository root.
- Manual equivalent (foreground; Ctrl+C to stop):
  ```powershell
  .\zig-out\bin\roze.exe serve --storage-dir=.\roze-storage
  ```
- Follow the logs in another PowerShell window:
  ```powershell
  Get-Content .\logs\roze-phase2.err.log -Encoding UTF8 -Wait -Tail 30
  ```
- After the server is up, choose `Roze` → `确定` in the game client to log in. **After changing server code, log in again (or restart the client)** so the new task/gender data is sent.

### 5. Diagnostics

All logs go to stderr (`logs\roze-phase2.err.log` when started by the script). This build adds:

- A UTC+8 timestamp with milliseconds to every log line (`src/diag.zig`, installed via `std_options.logFn` in `src/main.zig`).
- `info(roze-diag): alive rx_packets=... rx_proto=... tx_packets=... hb_rx=... active_conns=...` every 5 seconds, useful to tell an idle/disconnected server apart from a stuck client.
- Per-packet debug lines: `debug(roze-net): -> <CMD> (<id>) body_len=... frame_len=...` for every outgoing protobuf and `debug(roze-scene): recv proto head cmd=... body_len=...` for every incoming packet; `debug(roze-cmd)` also dumps the inbound `body_hex`.
- High-level summaries for login (`roze-login`), task snapshots/actions (`roze-task`), temporary team/character (`roze-temp-team`), battle data (`roze-battle`), teams (`roze-team`) and connection lifecycle (`new client`, handshake, disconnect reason).
- The log is verbose because of per-packet debug lines. Adjust the level filter in `logFn` (`src/diag.zig`) or redirect stderr if you need quieter output.

### 6. Changes relative to upstream

Baseline: local `roze-upstream` working tree (upstream `d7b2cdf` plus local Zig 0.18 compatibility adaptations). Main changes in this repository:

| File | Change |
|---|---|
| `src/task_state.zig` (new) | In-memory quest state for task `11030`/type `1`: seeded at step `11030003` with actions `1103000300..1103000303`; `CS_TASK_RESET_REQ` resets to `11030003`. Step `11030011` (Phase 3) has an action table only and is not fully implemented. |
| `src/commands/task.zig` (new) | Task replies (`CS_REQ_TASK_LIST`, `CS_TASK_ACTION_UPDATE`, `CS_TASK_ACTIVATE_REQ`, `CS_TASK_RESET_REQ`, `CS_TASK_TRACK_DATA_REQ`, `CS_TASK_TRACK_REQ`, `CS_TASK_CANCEL_TRACK_REQ`, `CS_TASK_GET_REQ`) so the client loads at step `11030003`. |
| `src/commands/temp_team.zig` (new) | `CS_SET_TMP_TEAM_REQ` handler returning `team_type=7`, `team_id=1053`, `inst_id=900000001`, `character_id=1001`, slot 1 and 36 attribute entries. |
| `src/commands/stub.zig` | `CS_TMP_CHARACTER_LIST_REQ` advertises temporary character `100160` (`inst_id=900000001`); reconnect handler `CS_ACCOUNT_INFO_QUERY_REQ` kept. |
| `src/commands/login.zig` | `SC_FIN_ENTER_MAP` carries the task snapshot (task `11030`, step `11030003`); role gender is female (`ENM_GENDER_FEMALE`); map entry uses no savepoint and the default spawn position. |
| `src/commands/battle.zig` | Adds handlers for `CS_CLEAR_BATTLE_DATA_REQ` and `CS_REQ_CHECK_TELEPORT`; more battle logging. A `CS_REQ_CHECK_TELEPORT` decode failure only warns and sends nothing. |
| `src/commands/character_team.zig` | Summary logging only. |
| `src/commands.zig` | Registers the `temp_team` namespace; command log and `body_hex` debug dump. |
| `src/diag.zig` (new) | UTC+8 timestamped `logFn` and 5-second alive counter `monitor`. |
| `src/main.zig`, `src/main/serve.zig`, `src/roze.zig` | Wire up `diag` (`std_options.logFn`, `monitor` coroutine) and export it. |
| `src/main/serve/scene.zig` | Handles a reconnect first packet `CS_ACCOUNT_INFO_QUERY_REQ` (role 1, `ENM_GENDER_FEMALE`); logs connection lifecycle, handshake, login and per-packet reads. |
| `src/SilverConnectionTcp.zig` | Outgoing protobuf log plus rx/tx/heartbeat counters. |
| `scripts/start-phase2.ps1` (new) | Self-contained one-line start/stop/restart/status script (does not depend on files outside this repository). |

Notes:

- Gender: all three `RoleBaseInfo.gender` sites (`login.zig`, `stub.zig`, `scene.zig`) are `.ENM_GENDER_FEMALE` (female protagonist, character ID `1001`, Munin). This is a role-wide setting: the protagonist model, cutscene forms of address/voice/portraits, tutorial and shop/gacha voice all follow it. To switch to the male protagonist, change all three to `.ENM_GENDER_MALE`, rebuild and re-login. It is not persisted in roze's player storage.
- Quest progress is in-memory only (`task_state.current_step_id`) and is not saved; restarting the server always starts again at Phase 2 (`11030003`).
- Player storage under `roze-storage` (or `-StorageDir`) is roze's own local debug storage, unrelated to official server saves.

### 7. Verified status and known limitations (2026-12-25, local Windows 10)

Observed locally with bloom + QuickLaunch + Silver Palace `1.0.1.21`:

- After login the task snapshot is task `11030`, step `11030003`. The client reports actions `1103000300`, `1103000303`, `1103000301`, `1103000302` and sends `CS_ENTER_BATTLE`/`CS_START_BATTLE` with battlefield `107`; temporary team `1053` succeeds.
- Phase 2 itself plays roughly normally.
- Known limitation: the transition from Phase 2 to Phase 3 stalls at "网络重连中" (reconnecting). Network handling for Phase 3 (step `11030011`, temporary team `1054`) is not implemented. Phase 1 (battlefield `106`) is skipped.

### 8. License and credits

- **Upstream roze repository**: <https://git.xeondev.com/roze/roze> by xeondev and contributors. This repository is a fork (modified version) of roze, keeps the upstream `LICENSE` (GNU AGPL-3.0) and `UPSTREAM_README.md`, and is distributed under AGPL-3.0.
- **Upstream bloom repository**: <https://git.xeondev.com/roze/bloom>. bloom is the client-side patch/proxy that this fork is by design required to be used together with; it is not part of this repository and must be obtained from upstream.
- Credits to bloom and QuickLaunch and the other community projects for local client launching; they are not part of this repository.
