# StarDash 发布流程

通过 [GitHub Release](https://github.com/StarDreamTech/StarDash/releases) 分发安装包，通过 [星梦科技的 Tap](https://github.com/StarDreamTech/homebrew-tap) 提供 Homebrew 安装。

## Windows 构建与校验

`Windows/StarDash.csproj` 的版本应与 `Resources/Info.plist` 一致。推送 Windows 代码后，在 GitHub Actions 里核对对应提交的 Windows capsule 任务。下载 StarDash-Windows 产物，查看自检记录、收起和展开截图，核对 ZIP 中的 EXE 和配置文件。Windows 版尚未签名。

## macOS 构建与校验

在 Apple Silicon Mac 上执行：

```sh
./scripts/package-release.sh
```

脚本读取 `Resources/Info.plist` 的版本，构建并验证应用，生成：

- `build/release/StarDash-VERSION-macos-arm64.zip`
- `build/release/SHA256SUMS`
- `build/release/stardash.rb`

文件名中的 VERSION 是实际版本号；生成的 Cask 包含该 ZIP 的真实 SHA256、正式下载 URL、最低 macOS 13 声明、arm64 限制、应用与 `stardash` CLI 入口。脚本不会创建标签、上传文件或修改 Homebrew 源。

当前构建使用本地临时签名，没有 Apple 开发者签名或公证。发布时在 README、发行说明和 Cask 中明确标注未公证及首次启动可能受阻。将来改用 Developer ID 签名并公证时，同步修改打包脚本的提示。若重签或重新归档导致 ZIP 变化，必须重新生成校验和并更新 Cask，不得沿用旧 SHA256。

## 合并校验和

将通过测试的 Windows ZIP 复制到 `build/release`，在该目录确认两个包版本相同，重新生成并验证合并的校验和。上传两个 ZIP 及一份 SHA256SUMS。Homebrew Cask 只使用 macOS 包的散列。

```sh
VERSION=0.6.1
shasum -a 256 "StarDash-$VERSION-macos-arm64.zip" "StarDash-$VERSION-windows.zip" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
```

## 正式发布顺序

1. 确认版本、提交、签名与公证状态、解包自检和安装说明，再为对应提交创建 `vVERSION` Release，上传同名 ZIP 与校验和。
2. 验证公开下载的 ZIP 与 SHA256，再把生成的 `stardash.rb` 加入官方 Homebrew 仓库的 `Casks/`；按该仓库流程审查并发布。
3. 在干净环境核对 Cask 来源并验证安装。

```sh
brew install --cask stardreamtech/tap/stardash
stardash version
stardash status
stardash skill path
```

4. 在旧版 Homebrew 安装中选择“通过 Homebrew 更新”。确认安装新版后 PID 变化，原设置和快捷命令保留，防休眠结束。
5. 在最新版启动防休眠，再次通过 Homebrew 更新。核实状态回到 `current`，PID 不变，计时继续，自动检查仍按设置调度。另验证升级失败或 Tap 尚未同步新版时进程继续运行。

应用内更新使用 Homebrew 的校验、安装和失败处理，不自行下载覆盖应用。从 0.4.1 起支持后台自动检查，不自动下载应用，不支持任意自定义 `appdir`。Cask 不含卸载前强制退出步骤，避免 Homebrew 自更新中途终止正在执行升级的进程；卸载应用时应先通过星盘或 `stardash quit` 退出。
