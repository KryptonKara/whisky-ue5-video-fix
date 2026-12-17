# WhiskyFix 一键安装说明

> 版本：v0.1.0 预览版  
> 适用：Apple Silicon Mac，macOS 15 或更新版本

## 它会做什么

双击 `install.command` 后，脚本会自动：

1. 检查 macOS 版本和架构，必要时安装 **Rosetta 2**；
2. 安装 **Whisky 3.10.6**（官方社区 fork 的 DMG，带 SHA-256 校验）——如果已安装更高版本则直接使用；
3. 下载 **Wine Libraries v4.9.0-beta.1**（Wine 11.23，带 NV12/H.264 修复），校验 SHA-256，备份旧引擎并安装；
4. 新建一个名为 **`WhiskyFix`** 的 Whisky 瓶，设置 **DXVK** 后端并打开 Launcher Compatibility；
5. 下载 Valve 官方的 Windows `SteamSetup.exe`，在瓶里静默安装 Steam（`/S`）；
6. 打开 Whisky。

## 它不会做什么

- **不能替你登录 Steam**，也不能处理 Steam Guard、购买或下载游戏。
  安装完成后，请打开 Whisky → `WhiskyFix` 瓶 → 启动 Steam，登录，再安装游戏。
- 不包含 Apple GPTK/D3DMetal、游戏文件、Steam 账号或存档。
  想要 D3DMetal 的人可以稍后在 Whisky 自己的 GPTK 导入功能里安装。

## 使用

在 GitHub Releases 下载发布压缩包并解压（或克隆仓库），双击 **`install.command`**。

如果 macOS 提示“无法打开，因为来自身份不明的开发者”：

- 右键 `install.command` → **打开** → 再点“打开”；或者
- 系统设置 → **隐私与安全性** → 仍要打开；或者
- 在终端执行：

```bash
xattr -dr com.apple.quarantine /path/to/install.command
```

脚本可能要求管理员密码：安装 Rosetta 2 时，以及把 Whisky 复制到 `/Applications` 时（如果当前用户没有写权限）。请用普通用户身份运行，不要 `sudo ./install.command`；脚本会在需要时自己调用 `sudo`。

需要约 4.5GB 可用磁盘空间和网络连接。首次下载的引擎压缩包约 460MB；下载缓存位于 `~/Library/Caches/WhiskyFix/`。

### 可选参数

```bash
./install.command --help
./install.command --bottle "MyGames"                  # 自定义瓶名
./install.command --skip-steam                        # 只装引擎和瓶
./install.command --engine-tarball ./Libraries.tar.gz # 离线引擎（SHA 必须匹配）
./install.command --whisky-dmg ./Whisky-3.10.6.dmg    # 离线 Whisky DMG
./install.command --no-open                           # 结束后不打开 Whisky
```

## 安装完成后

1. 在 Whisky 里进入 **`WhiskyFix`** 瓶。
2. 启动 Steam，登录你的账号。
3. 在 Steam 中安装游戏。本文验证的游戏：**《酒鬼女神的酒诡》**（Steam AppID `4150720`）。
4. 启动游戏，或使用：

```bash
/Applications/Whisky.app/Contents/Resources/WhiskyCmd launch 4150720 --bottle WhiskyFix
```

Steam 第一次启动可能需要 30–60 秒；如果它从后台启动，登录窗口可能是隐藏的。请先确保 Steam 已经登录，再启动游戏。

## 测试状态

v0.1.0 预览版于 2026-12-17 在 Apple M5 Pro / macOS 27.2.1 上验证了以下路径（机器上已预装 Whisky 3.10.6 和引擎）：

- 引擎版本检测与 beta 记录；
- 新建测试瓶、写入 DXVK 后端与 Launcher Compatibility；
- 在该瓶里运行 Windows `cmd.exe`（前缀初始化）；
- 静默安装 Steam，并检测到 `steam.exe`。

**还没有在全新 macOS 用户 / 完全空的 Whisky 环境里从零跑通整条链路**，因此目前是预览版。正式发布前应补做这项验证。

## 日志与恢复

- 安装日志：`~/Library/Logs/WhiskyFix/install-*.log`
- Steam 安装 Wine 日志：`~/Library/Logs/WhiskyFix/steam-install.log`
- 旧引擎会被移到：`~/Library/Application Support/com.franke.Whisky/Libraries.backup-<时间>`
- 旧 Whisky 应用（如果替换）会被移到：`/Applications/Whisky.app.backup-<时间>`（或 `~/Applications` 下）

如果 Steam 自动安装未成功：

- 先看 `~/Library/Logs/WhiskyFix/steam-install.log`；
- 也可以在 Whisky 里手动运行瓶中的 `C:\WhiskyFix\SteamSetup.exe`；
- 或重新运行：`./install.command --skip-steam` 只补齐引擎和瓶。

## 卸载

本脚本没有自动卸载器。可以手动删除：

- 引擎：`~/Library/Application Support/com.franke.Whisky/Libraries`（如果升级过，保留 `.backup-*` 可恢复旧版）
- 测试/安装产生的瓶：在 Whisky 里删除 `WhiskyFix` 瓶
- 缓存：`~/Library/Caches/WhiskyFix`
- 日志：`~/Library/Logs/WhiskyFix`

以及如不再使用，可将 `/Applications/Whisky.app` 移到废纸篓。

---

最终修复来自社区 Whisky fork 的 Wine Libraries v4.9.0-beta.1（PR #9）；本脚本只负责自动化安装和校验。
