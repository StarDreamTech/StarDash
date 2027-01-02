# StarDash

星盘在屏幕顶部显示 CPU、内存、磁盘、网速和电池状态。在 Mac 的灵动岛或 Windows 的顶部胶囊上停留即可展开，移开后自动收起。展开面板左下角的「系统 / 浅色 / 深色」控制外观，默认跟随系统，下次启动时保留选择。

## Windows 顶部胶囊

下载 [Windows ZIP](https://github.com/StarDreamTech/StarDash/releases/download/v0.7.2/StarDash-0.7.2-windows.zip)，完整解压后运行 `StarDash.exe`。需要 .NET Framework 4.8，目标为 Windows 10 / 11。应用未做 Windows 代码签名，首次运行可能出现系统提示。可用 [SHA256SUMS](https://github.com/StarDreamTech/StarDash/releases/download/v0.7.2/SHA256SUMS) 核对安装包。

- 胶囊位于主显示器工作区顶部中央。左侧显示 CPU 和系统盘已用比例，右侧显示上下行速率和最近 20 秒的曲线。
- 展开后可以查看 60 秒曲线、内存和磁盘用量，有电池时显示电量。点击标题或托盘图标切换固定，右键菜单可退出。精简模式隐藏大曲线。
- 网速合计活动网卡的增量，排除回环和隧道接口。虚拟网卡可能影响合计结果。外观与精简偏好保存在当前用户的 `Software\StarDreamTech\StarDash` 注册表项中。
- 本版 Windows 提供状态胶囊。下文的菜单栏收纳、终端快捷命令、定时防休眠、可拖动悬浮窗口、自启、更新与 CLI 属于 macOS 版。

在装有 .NET SDK 与 .NET Framework 4.8 开发包的 Windows 上，通过 PowerShell 执行 `./Windows/build.ps1` 构建，运行自检并输出 ZIP 和界面截图到 `build/windows`。

## macOS · 通过 Homebrew 安装

[星盘 0.7.2](https://github.com/StarDreamTech/StarDash/releases/tag/v0.7.2) 适用于 **Apple Silicon Mac，macOS 13 及以上**。安装来自[星梦科技维护的 Tap](https://github.com/StarDreamTech/homebrew-tap)，包含应用和 `stardash` 命令。

> 本版使用临时签名（ad-hoc），没有 Developer ID 签名，**未经 Apple 公证**。macOS 可能阻止首次打开。已手动安装的用户请先退出并保留旧版备份，避免两个副本同时运行，不要强制覆盖。

```sh
brew install --cask stardreamtech/tap/stardash
open -a StarDash
```

若 Homebrew 提示未信任，请先核对 [Cask 内容](https://github.com/StarDreamTech/homebrew-tap/blob/main/Casks/stardash.rb)，确认后运行 `brew trust --cask stardreamtech/tap/stardash` 再安装。也可直接下载 [arm64 ZIP](https://github.com/StarDreamTech/StarDash/releases/download/v0.7.2/StarDash-0.7.2-macos-arm64.zip) 和 [SHA256SUMS](https://github.com/StarDreamTech/StarDash/releases/download/v0.7.2/SHA256SUMS)。

将指针移到屏幕顶部中央或点击菜单栏的星形仪表盘，临时展开灵动岛。移开指针自动收起。需要常驻时点面板右上角的图钉，再点取消固定。再次点击菜单栏入口可直接收起。运行 `stardash show floating` 打开可拖动的悬浮窗口。

从 0.4.1 或 0.5.0 升级时，建议先退出星盘，在终端执行以下命令。0.5.1 修复了旧版在查询 Homebrew 安装信息时可能一直停留在“正在更新”的问题。

```sh
brew update
brew upgrade --cask stardreamtech/tap/stardash
```

卸载前请先退出应用，再运行 `brew uninstall --cask stardreamtech/tap/stardash`。普通卸载保留本机偏好和快捷命令。

## macOS 功能

- 收起时左侧蓝色条为 CPU 使用率，橙色条为启动磁盘已用比例。右侧 ↓ 下载、↑ 上传各显示当前速率和最近 20 秒的走势。刘海较窄时优先保留进度条和网速数字。
- 展开后可查看 CPU 仪表、内存、可用和总磁盘容量、上下行最近 60 秒的曲线。两张图各自按峰值缩放，采样点只保存在内存里。电量和供电状态位于标题栏。
- 在“显示”菜单里单独开关 CPU、内存、存储空间、网速和电池。精简模式保留速率数字，隐藏大图。
- 菜单栏展开面板与可拖动悬浮窗口，共享数据和设置。
- 精简／展开、窗口置顶、显示项目选择；保存窗口位置、显示方式及防休眠时长。
- 15 分钟、30 分钟、1 小时、2 小时定时防休眠；显示倒计时，可随时结束，精简状态下也能结束。
- CPU 和网速约每 2 秒更新，首次启动需等待两次采样。启动磁盘容量约每 30 秒刷新。
- 自定义命令快捷图标：设置名称、图标和命令，点击后打开系统终端执行；右键编辑或删除，重启保留。
- macOS 登录自启动开关、自动和手动检查更新、通过 Homebrew 更新、单独重启。
- `stardash` CLI：读取状态和指标、切换面板、控制设置与防休眠、管理和运行命令、自启与更新；提供 JSON 输出。
- 随应用打包的 AI Skill，可安装到 Codex 或 Claude 的技能目录。

无内置电池时隐藏电池信息。暂时没有数据的指标显示“—”或状态提示。音量、音频设备切换和锁屏按需求不提供。

## macOS 菜单栏收纳

1. 展开灵动岛或悬浮窗，点击「菜单栏收纳 → 选择应用」。首次使用时，请在「系统设置 → 隐私与安全性 → 辅助功能」中允许星盘。更新后如系统要求，请重新授权。
2. 勾选正在运行的第三方应用。选择按应用保存，同一应用的多个图标一起收纳。面板显示应用图标，图标较多时可横向滚动。
3. 左键或右键点击面板图标，星盘读取应用提供的标准菜单，在图标旁显示可操作的副本。选择菜单项后，操作交给原应用。未固定时，移出灵动岛与菜单区域后会自动收起。星盘会保留仍在运行的应用入口，即使应用暂时没有返回图标。自绘弹窗由原应用处理，可能无法打开或无法在图标旁出现。
4. 在「管理」中取消勾选、点击「全部恢复」或退出星盘即可恢复。退出会记住选择，下次运行时重新应用。「全部恢复」会清空选择。

**收起原图标是实验功能**，只在检测到兼容接口的 macOS 27.0 至 27.3 上提供，已在 27.2.1 实测。该功能使用未公开的系统接口，可能暂时影响通知中心，系统升级也可能让它失效。可关闭「收起原图标」，保留星盘内的菜单入口。其他版本仅提供面板入口。星盘不会写入控制中心的偏好设置，也不会在未选择应用时请求隐藏。若检测到其他图标意外消失，星盘会解除收纳。遇到这种情况，请先确认应用位于「应用程序」目录。

实现参考了 Cloche 和 CapyBar，见[第三方许可](Resources/ThirdPartyNotices.txt)。

## macOS 构建与运行

需要 macOS 和 Swift 工具链（Xcode 或 Command Line Tools）。

```sh
./scripts/build.sh
open build/StarDash.app
```

脚本构建 release、组装应用、进行本地临时签名并运行自检。面板底部的“更多”提供自启、更新、重启和退出。也可在未运行时直接打开悬浮窗口：

```sh
open build/StarDash.app --args --show-window
```

设置保存在本机 UserDefaults；重启恢复显示设置和窗口位置，防休眠任务不会在重启后自动恢复。

## 自启动、更新与 Homebrew 状态

“更多 → 开机自启动”使用 macOS 登录项服务，默认关闭。系统要求审批时，在“系统设置 → 通用 → 登录项”中允许星盘；只有服务状态为 `enabled` 才算开启。此处“开机”指用户登录后启动，不是在登录前运行。

“更多 → 自动检查更新”默认开启。星盘启动时检查一次，运行期间每 24 小时检查一次。GitHub API 限流时，星盘会查询项目的公开发布页。检查失败后会在一小时后重试。关闭自动检查后，仍可点击“检查更新”。

发现新版时，收起的灵动岛会出现红点，展开后可在标题旁看到“更新到 v…”按钮。自动检查只获取版本信息。点击更新按钮才会执行 Homebrew 升级。

“更多 → 通过 Homebrew 更新”适用于通过官方 Cask 安装在 `/Applications/StarDash.app` 或 `~/Applications/StarDash.app` 的星盘。**只有安装了更高版本才会自动重启**。如果已是最新版，星盘会提示无需重启，正在运行的防休眠计时会继续。升级失败或 Homebrew 尚未同步已知新版时，星盘会保持运行并提示原因。日志保存在 `~/Library/Logs/StarDash/update.log`。手动或自动重启都会结束当前防休眠任务。

手动安装的副本需自行下载新版或迁移到 Homebrew。打包和发布步骤见 [发布说明](docs/releasing.md)。

## CLI 与 AI Skill

源码构建后，可以直接调用包内入口，或将它链接为 `stardash`：

```sh
build/StarDash.app/Contents/Resources/stardash-cli help
./scripts/install-cli.sh
stardash status
stardash metrics
stardash show floating
stardash awake start --minutes 30
stardash awake stop
```

安装脚本只链接到 `~/.local/bin/stardash`，不会覆盖已有的其他文件；该目录需要在 PATH 中。包内入口放在 Resources，避免 macOS 不区分大小写导致 `stardash` 覆盖 `StarDash` 主程序。通过 Homebrew 安装时无需运行此脚本。若曾手动链接，可用 `which -a stardash` 检查当前命令指向的副本。

AI 调用说明随软件放在 `Contents/Resources/skills/stardash/SKILL.md`，仓库源文件见 [StarDash Skill](skills/stardash/SKILL.md)。安装到当前用户的 AI 工具：

```sh
stardash skill install codex
stardash skill install claude
```

Codex 使用 `$CODEX_HOME/skills/stardash`，未设置时使用 `~/.codex/skills/stardash`；Claude 使用 `~/.claude/skills/stardash`。已有不同内容不会被覆盖。AI 重新加载技能后，可按自然语言需求调用 CLI。完整命令、JSON 结果和异步任务规则见 [CLI 说明](docs/cli.md)。

## 命令快捷图标

在面板“快捷命令”右侧点击加号，输入名称、选择图标、填写命令后保存。保存只创建图标；点击图标时才打开系统终端执行，输出与交互都留在终端。右键图标可编辑或删除，删除前会确认。精简模式也保留命令图标。

添加或编辑命令时，窗口在指针所在屏幕居中，灵动岛暂停展开。若编辑窗口与收起的灵动岛重叠，灵动岛会暂时隐藏。保存、取消或关闭窗口后，恢复之前的固定或悬停状态。

每次点击会新开一个 macOS 终端窗口，把命令原文交给当前配置的交互式 Shell 直接执行。命令正常结束后可在同一窗口继续输入。Shell 和起始目录由终端设置决定。要固定项目目录，可以在命令中使用 `cd`。

```sh
cd ~/git_pro/StarDash && swift build
```

支持管道、引号、中文和多行输入。星盘通过终端的 `do script` 发送命令，不生成临时脚本，也不追加 `exit`。命令保存在本机 UserDefaults，运行时可能进入 Shell 历史。请勿写入密钥。保存、恢复配置和启动星盘不会执行命令。

首次运行时，请允许星盘控制“终端”。若此前拒绝，可在“系统设置 → 隐私与安全性 → 自动化”中开启。发送失败时面板会显示错误，命令的执行结果请在终端查看。

## 验证

```sh
build/StarDash.app/Contents/MacOS/StarDash --self-test
build/StarDash.app/Contents/MacOS/StarDash --power-test
build/StarDash.app/Contents/MacOS/StarDash --diagnostics
python3 scripts/test-cli.py
```

- `--self-test`：原有 16 项指标检查，加上磁盘容量、速率格式、曲线时间范围和采样中断、命令校验、保存／编辑／删除／恢复、损坏数据保护、终端新窗口事件、命令原文、授权提示、灵动岛和应用图标检查。
- `--power-test`：短时创建实际防休眠任务，检查系统超时、到期和手动清理；结束后释放。
- `--diagnostics`：输出一次真实采集的 JSON，不打开界面。
- `scripts/test-cli.py`：验证包内／符号链接入口、JSON 与错误、真实应用通信、设置、命令增改删、防休眠、更新查询、Skill 安装保护和重启退出；恢复测试设置并删除测试条目。

本机验证记录见 [验证记录](docs/verification.md)，产品范围和历史依据见 [需求文档](docs/product-requirements.md)。

## 当前限制

- Windows 版在 GitHub Actions 的 Windows Server 2022 上进行构建、自检和渲染检查。尚未在 Windows 10 / 11 实机上验证多屏和缩放。

- Mac 版在 Apple Silicon、macOS 27.2.1 上构建和实测。最低 macOS 13 是项目声明，其他系统版本与 Intel 尚未验证。Mac ZIP 仅含 arm64 应用。
- 本地临时签名（ad-hoc），尚未进行 Apple 开发者签名或公证，下载后可能被系统拦截。
- 内存为扣除可回收缓存后的估算，可能与活动监视器不同；网速合计活动的 `en` 以太网／Wi-Fi 接口，不重复累计 VPN 虚拟接口。
- 防休眠仅阻止空闲导致的系统睡眠，允许屏幕熄灭；不改变合盖、手动睡眠或系统电量保护行为。
- 后台自动下载更新尚未实现。
- 收纳仅支持第三方应用。依赖系统版本及应用提供的菜单信息。全局快捷键尚未实现。
- 多屏、全屏应用及长时间资源占用尚未专项验证。

## 许可证 / License

本项目采用 [MIT](LICENSE) 许可证。

This project is licensed under the [MIT License](LICENSE).
