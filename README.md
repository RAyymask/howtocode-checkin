# howtocode-checkin

macOS 自动签到脚本：用 `launchd` 每天在固定时段调用 HowToCode CLI 的 `howtocode checkin` 领取当日额度；如果 CLI 版本过旧被服务端拒绝，会自动升级 CLI 后补签一次。

> 本仓库只放定时调度封装。签到本身由 HowToCode CLI（npm 包 [`howtocode`](https://www.npmjs.com/package/howtocode)，主页 <https://howtofix.si>）完成，仓库内**不包含**任何账号凭据。

## HowToCode 签到是什么

HowToCode 是一个 coding agent 命令行工具。登录后每天可以执行一次 `howtocode checkin` 领取当日额度（实测返回 `+$5.00`，具体以官方为准）。当天领过之后再运行会提示 `already claimed today`，不会重复领取。

直接用 cron/launchd 跑 `howtocode checkin` 有两个坑，这个脚本就是为它们写的：

1. **别漏签**：一天里排多个时段尝试，成功一次就收工，防止某次网络抖动或电脑刚唤醒时错过当天额度。
2. **CLI 过期自动处理**：服务端升级校验后，旧版 CLI 会报 `check-in requires a signed device request; update the CLI and run /connect`。脚本识别到这类版本错误后会自动 `npm install -g howtocode@latest` 并补签一次，不用人工盯着。

## 功能特性

- 每天 **12:00 / 12:30 / 14:00 / 18:00 / 22:00**（Asia/Shanghai）以及开机/加载 LaunchAgent 时运行。
- 12:00 前不签到；当天已成功签到则后续时段直接跳过（不重复请求）。
- 互斥锁防止两次运行重叠；超过 10 分钟的残留锁自动清理。
- 普通失败最多尝试 3 次，间隔 15 秒。
- **只在版本类报错时**自动更新 CLI，更新后只补签一次，绝不循环更新。
- 日志集中在 `logs/checkin.log`，状态文件 `state/last-checkin-date` 记录最近一次成功日期。

## 目录结构

```text
howtocode-checkin/
├── daily-checkin.sh                                # launchd 调用的主脚本
├── launchd/
│   └── com.user.howtocode-checkin.plist.example    # LaunchAgent 模板（替换 YOUR_USERNAME 后使用）
├── backups/                                        # 迁移前的旧脚本、旧 plist，仅作参考
├── logs/                                           # 运行日志（git 忽略，仅跟踪 .gitkeep）
│   ├── checkin.log                                 # 脚本自身的结构化日志
│   ├── launchd-checkin.out.log                     # launchd 标准输出
│   └── launchd-checkin.err.log                     # launchd 标准错误
├── state/                                          # 运行状态（git 忽略）
│   ├── last-checkin-date                           # 最近一次成功签到的日期 YYYY-MM-DD
│   └── .checkin.lock/                              # 运行期间的互斥锁目录
├── CHANGELOG.md
├── LICENSE
└── README.md
```

## 环境要求

| 依赖 | 说明 |
| --- | --- |
| macOS | 使用系统自带的 `zsh` 和 `launchd` |
| Node.js ≥ 22.19 | `howtocode` 包的 engines 要求；推荐用 nvm 安装 |
| npm 全局包 `howtocode` | `npm install -g howtocode@latest` |
| 已登录的 CLI | 凭据由 CLI 自己保存在 `~/.howtocode/agent/`，不在本仓库 |

当前验证环境：macOS、nvm Node v26.15.1、npm 11.21.3、howtocode 1.3.3。

脚本启动时会把最新的 `~/.nvm/versions/node/*/bin` 放到 `PATH` 最前面（用 nvm 的话不需要额外配置）；之后依次看 `~/.local/bin`、`/opt/homebrew/bin`、`/usr/local/bin` 和系统路径，仍找不到就用 `~/.nvm/versions/node/*/bin/howtocode` 兜底。

## 安装与部署

1. 安装并登录 HowToCode CLI（已装可跳过）：

   ```sh
   npm install -g howtocode@latest
   howtocode --version
   howtocode                     # 进入交互界面完成登录 / `/connect`
   howtocode checkin --status    # 能返回今日领取状态即可
   ```

2. 把本仓库放到固定位置（例如 `~/Projects/howtocode-checkin`），确保脚本可执行、日志与状态目录存在：

   ```sh
   cd ~/Projects/howtocode-checkin
   chmod +x daily-checkin.sh
   mkdir -p logs state
   ./daily-checkin.sh --status
   ```

3. 安装 LaunchAgent：复制模板并把 `YOUR_USERNAME` 换成当前用户名：

   ```sh
   sed "s/YOUR_USERNAME/$(whoami)/g" launchd/com.user.howtocode-checkin.plist.example \
     > ~/Library/LaunchAgents/com.user.howtocode-checkin.plist
   plutil -lint ~/Library/LaunchAgents/com.user.howtocode-checkin.plist
   ```

   模板默认假设项目在 `~/Projects/howtocode-checkin`，放在别处的话同步改 plist 里的脚本路径和日志路径。

4. 加载并首次触发：

   ```sh
   launchctl bootout gui/$(id -u)/com.user.howtocode-checkin 2>/dev/null || true
   launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.howtocode-checkin.plist
   launchctl kickstart -p gui/$(id -u)/com.user.howtocode-checkin
   ```

5. 验证：

   ```sh
   launchctl print gui/$(id -u)/com.user.howtocode-checkin | grep -E 'state =|runs =|last exit code'
   tail -n 20 logs/checkin.log
   ```

## LaunchAgent 示例

完整模板见 [`launchd/com.user.howtocode-checkin.plist.example`](launchd/com.user.howtocode-checkin.plist.example)：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>com.user.howtocode-checkin</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/zsh</string>
		<string>/Users/YOUR_USERNAME/Projects/howtocode-checkin/daily-checkin.sh</string>
	</array>
	<key>EnvironmentVariables</key>
	<dict>
		<key>HOME</key>
		<string>/Users/YOUR_USERNAME</string>
		<key>TZ</key>
		<string>Asia/Shanghai</string>
	</dict>
	<key>RunAtLoad</key>
	<true/>
	<key>ProcessType</key>
	<string>Background</string>
	<key>StandardOutPath</key>
	<string>/Users/YOUR_USERNAME/Projects/howtocode-checkin/logs/launchd-checkin.out.log</string>
	<key>StandardErrorPath</key>
	<string>/Users/YOUR_USERNAME/Projects/howtocode-checkin/logs/launchd-checkin.err.log</string>
	<key>StartCalendarInterval</key>
	<array>
		<dict><key>Hour</key><integer>12</integer><key>Minute</key><integer>0</integer></dict>
		<dict><key>Hour</key><integer>12</integer><key>Minute</key><integer>30</integer></dict>
		<dict><key>Hour</key><integer>14</integer><key>Minute</key><integer>0</integer></dict>
		<dict><key>Hour</key><integer>18</integer><key>Minute</key><integer>0</integer></dict>
		<dict><key>Hour</key><integer>22</integer><key>Minute</key><integer>0</integer></dict>
	</array>
</dict>
</plist>
```

说明：

- `RunAtLoad` 让 launchd 加载 plist 或开机登录时跑一次；12:00 前会自动跳过。
- LaunchAgent 只在用户登录的 GUI 会话里运行；电脑睡眠错过的时间点，launchd 会在唤醒后补跑一次。
- 环境变量 `TZ=Asia/Shanghai` 保证时间判断不受系统时区影响。

## 运行时间

| 触发 | 说明 |
| --- | --- |
| 每天 12:00、12:30、14:00、18:00、22:00（CST） | `StartCalendarInterval` 定时触发 |
| 开机登录 / launchd 加载 | `RunAtLoad` 触发一次（12:00 前会跳过） |

一天只会真正签到一次：第一次成功会写入 `state/last-checkin-date`，同一天的后续触发直接静默退出。

## 脚本逻辑

`daily-checkin.sh` 的流程：

1. **参数解析**：无参数 = 自动模式 `auto`；`--force` = 强制模式；`--status` = 只读查询（把参数透传给 `howtocode checkin --status`）。
2. **自动模式守卫**：
   - 当前小时早于 12 点 → 写一条 `SKIP: before 12:00 CST` 日志后退出 0；
   - `state/last-checkin-date` 等于今天 → 直接退出 0（不写日志）。
3. **互斥锁**：`mkdir state/.checkin.lock` 原子抢锁；已存在且超过 10 分钟视为残留并清理；抢不到则记录 `SKIP: another checkin process is already running` 退出 0；退出时由 `trap` 释放。
4. **定位 CLI**：构造 `PATH`，必要时 `source ~/.nvm/nvm.sh`，`command -v howtocode`，找不到再扫描 `~/.nvm/versions/node/*/bin/howtocode`；仍找不到记录 `ERROR: howtocode command not found` 并退出 127。
5. **尝试签到**：最多 3 次，间隔 15 秒。每次输出原样追加到 `logs/checkin.log`。退出码 0 视为成功：非 status 模式写入今天的日期戳，记录 `SUCCESS (exit 0)` 后结束。
6. **版本错误自动更新**（仅非 status 模式）：输出命中版本类错误时：
   - 调用 `howtocode` 同目录下的 `npm`（找不到再用 `PATH` 里的）执行 `npm install -g howtocode@latest --no-audit --no-fund`；
   - 用 `howtocode --version` 确认更新结果，记录 `UPDATE SUCCEEDED: 旧版本 -> 新版本`；
   - 紧接着再签一次（`Retrying check-in once after CLI update`），这次无论成败都不会再次触发更新：仍报版本错误则直接退出 1；
   - npm 更新失败或找不到 npm → 记录 `UPDATE FAILED` / `FAILED: automatic CLI update did not succeed`，退出 1。
7. **其他失败**：网络错误、账号限制等不视为版本问题，只按普通重试处理；3 次全失败记录 `FAILED: all 3 attempts failed` 并以最后一次的退出码退出。

版本类错误的匹配规则（不区分大小写）：

```text
check-in requires a signed device request
update the CLI and run /connect
CLI is outdated
no longer supported
needs a newer CLI
please update the CLI
outdated version
```

只保留服务端明确提示版本过旧的文案，避免把普通失败误判成需要升级。

## 手动使用

```sh
# 等同定时任务：12:00 前跳过、今天已成功则跳过、会抢锁
./daily-checkin.sh

# 强制签到：忽略“12 点前”和“今天已完成”两个守卫（仍会抢锁、重试和按需自更新）
./daily-checkin.sh --force

# 只读查询今日签到状态：不写日期戳、不触发更新、不抢锁
./daily-checkin.sh --status

# 也可以直接调用 CLI
howtocode checkin --status
```

## 日志与状态

`logs/checkin.log` 每条记录带本地时间戳，CLI 输出原样跟在后面，例如：

```text
[2026-12-30 14:00:04 CST] Running (auto): /Users/you/.nvm/versions/node/v26.15.1/bin/howtocode checkin (attempt 1/3)
HowToCode: check-in unavailable: check-in requires a signed device request; update the CLI and run /connect
[2026-12-30 14:00:07 CST] FAILED (exit 1)
...
[2026-12-30 14:48:55 CST] Running (force): /Users/you/.nvm/versions/node/v26.15.1/bin/howtocode checkin (attempt 1/3)
  already claimed today: +$5.00
[2026-12-30 14:48:56 CST] SUCCESS (exit 0)
```

| 路径 | 作用 |
| --- | --- |
| `logs/checkin.log` | 主日志：每次运行、CLI 输出、成功/失败、更新记录 |
| `logs/launchd-checkin.out.log` / `.err.log` | launchd 捕获的标准输出/错误；脚本自己写日志，这两个通常为空，出现异常时看这里 |
| `state/last-checkin-date` | 最近一次成功签到的日期（`YYYY-MM-DD`），用于当天去重 |
| `state/.checkin.lock/` | 运行期间的锁目录，正常退出会自动删除 |

`logs/`、`state/` 都在 `.gitignore` 里，不会被提交。

## 故障排查

| 现象（日志里看到） | 原因 | 处理 |
| --- | --- | --- |
| `check-in requires a signed device request; update the CLI and run /connect`，随后出现 `UPDATE SUCCEEDED` → `SUCCESS` | 旧版 CLI 被拒，脚本已自动升级并补签成功 | 无需处理 |
| 升级后仍报同样错误：`FAILED: version error persists after updating the CLI` | CLI 已是最新，但设备会话需要重新授权 | 在终端手动运行 `howtocode`，在交互界面执行 `/connect` 完成登录/设备授权，再 `./daily-checkin.sh --force` |
| `UPDATE FAILED` / `FAILED: automatic CLI update did not succeed` | 升级时网络异常或 npm 不可用 | 手动 `npm install -g howtocode@latest`，检查网络后重跑 |
| `ERROR: howtocode command not found`（退出码 127） | CLI 没装或不在预期路径 | `npm install -g howtocode@latest`；确认 `ls ~/.nvm/versions/node/*/bin/howtocode` |
| `UPDATE FAILED: npm not found` | `howtocode` 同目录和 `PATH` 里都找不到 npm | 重新安装 Node（nvm 或官网安装包） |
| `SKIP: before 12:00 CST` | 12 点前触发（典型是开机时 `RunAtLoad`） | 正常行为 |
| `SKIP: another checkin process is already running` | 上一次还没跑完 | 正常行为；若确认没有进程在跑，执行 `rmdir state/.checkin.lock` |
| 到了时间没运行 | LaunchAgent 没加载、路径不对，或当时未登录/关机 | `launchctl print gui/$(id -u)/com.user.howtocode-checkin`，检查 plist 路径，重新 `bootout` + `bootstrap` |
| 输出 `already claimed today: +$5.00` | 今天已经领过 | 也算成功（退出码 0），会正常写入日期戳 |

常用检查命令：

```sh
howtocode --version                              # 当前 CLI 版本
howtocode checkin --status                       # 直接查今日状态
launchctl print gui/$(id -u)/com.user.howtocode-checkin | grep -E 'state =|runs =|last exit code'
launchctl kickstart -p gui/$(id -u)/com.user.howtocode-checkin   # 立即触发一次
tail -n 30 logs/checkin.log
```

## 安全与隐私

- 仓库内**没有** token、cookie、邮箱、设备 ID 或密码等凭据，提交历史同样不含凭据。
- 登录凭据由 HowToCode CLI 自己存放在 `~/.howtocode/agent/`（如 `cli-credentials.json`，权限 600），脚本只调用 CLI，不读取也不复制这些文件。请不要把 `~/.howtocode` 提交或分享。
- 脚本唯一的网络动作是调用 CLI 自身的签到请求，以及出错时执行 `npm install -g howtocode@latest`；不下载、不执行任何远程脚本。
- `logs/`、`state/` 已加入 `.gitignore`。日志包含本机绝对路径和 CLI 输出，分享前请留意（仓库里只保留空的 `logs/.gitkeep`）。
- `backups/` 中是迁移前的旧脚本和旧 plist（路径还是 `~/.howtocode/...` 时期），仅为追溯保留，不含凭据。

## 卸载

```sh
launchctl bootout gui/$(id -u)/com.user.howtocode-checkin
rm ~/Library/LaunchAgents/com.user.howtocode-checkin.plist
# 可选：删除项目目录（先确认没有要保留的日志）
# rm -rf ~/Projects/howtocode-checkin
```

如果不再使用 CLI，可另外执行 `npm uninstall -g howtocode`；`~/.howtocode/` 是 CLI 的配置和登录凭据目录，确认不再需要后再自行删除。

## 许可证

[MIT](LICENSE)。HowToCode CLI 本身不包含在本仓库中，其使用受官方条款约束。

## 变更记录

见 [CHANGELOG.md](CHANGELOG.md)。
