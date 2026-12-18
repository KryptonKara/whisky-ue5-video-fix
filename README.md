# Whisky UE5 H.264 / NV12 Video Fix on macOS

**Documentation, evidence and reproducible setup for the Media Foundation NV12 fix included in Whisky's Wine Libraries v4.9.0-beta.1.**

[One-click installer](#one-click-installer-v010-preview) · [安装说明（中文）](docs/INSTALL.zh-CN.md) · [中文完整文章（PDF）](docs/article.pdf) · [DOCX](docs/article.docx) · [Markdown](docs/article.md) · [Research notes](research/README.md)

![After the fix: the opening credits video renders in full colour](docs/images/04-fixed-credits.jpg)

## TL;DR

On macOS, UE5's Media Foundation video pipeline (WmfMedia / Electra) asks the H.264 decoder MFT for **NV12** output. Two bugs in the macOS Wine engine break that negotiation:

1. `CW HACK 26265` in `winegstreamer` skips `MFVideoFormat_NV12` in `GetOutputAvailableType()`. The caller never sees an acceptable output type, so `SetOutputType()` is never called and the video never starts. There is also an off-by-one that makes `YV12` appear twice.
2. Even after NV12 is offered, the decoder advertises `MF_SA_D3D11_AWARE=1`. UE then passes an `IMFDXGIDeviceManager` and expects D3D11 NV12 surfaces. `mfplat` needs a CPU-readable NV12 **staging texture** to upload the CPU-decoded frame, but D3DMetal rejects planar staging textures. `ProcessOutput` fails and Electra tears the pipeline down.

The upstream fix is in **Wine Libraries v4.9.0-beta.1 (Wine 11.23)**, built by the community Whisky fork:

- `0009-winegstreamer-offer-NV12-last-instead-of-hiding-it-on-macOS.patch` — offer NV12 **last** instead of hiding it (YV12, IYUV, I420, YUY2, NV12), remove the duplicate YV12; `WINE_MF_HIDE_NV12=1` restores the old behaviour.
- `0010-winegstreamer-disable-D3D-awareness-on-macOS.patch` — report `MF_SA_D3D_AWARE` and `MF_SA_D3D11_AWARE` as `FALSE` on macOS. The decoder outputs CPU NV12 samples and UE consumes them directly, so the D3D11 NV12 staging path is never used.

The actual fix is **not authored in this repository**. This repository documents, reproduces and tests the upstream community fix. See [Credits](#credits).

## One-click installer (v0.1.0 preview)

**[Download WhiskyFix-0.1.0.zip](https://github.com/KryptonKara/whisky-ue5-video-fix/releases/download/v0.1.0/WhiskyFix-0.1.0.zip)** (preview) or clone this repository. The installer is **[`install.command`](install.command)** — a self-contained shell script. Unzip it and double-click `install.command` in Finder.

What it does:

- checks for Apple Silicon and macOS 15 or later, and installs Rosetta 2 if it is missing;
- installs **Whisky 3.10.6** from the official community-fork DMG (SHA-256 pinned) if Whisky is missing or older;
- downloads **Wine Libraries v4.9.0-beta.1**, verifies its SHA-256, backs up an older engine, installs the new engine and writes Whisky's beta-engine record;
- creates a Whisky bottle (default name **`WhiskyFix`**) configured with the **DXVK** backend and Launcher Compatibility;
- downloads Valve's official Windows `SteamSetup.exe` and installs it silently (`/S`) into the bottle;
- opens Whisky when finished.

What it cannot do:

- **It cannot sign in to Steam, buy/install the game, or handle Steam Guard.** After the installer finishes, open Whisky → `WhiskyFix` → launch Steam, sign in, install your game, and launch it. This is the one manual step; it is intentional and unavoidable.
- It does not bundle Apple GPTK/D3DMetal, Steam, game files, or your account. The D3DMetal path is available separately through Whisky's own GPTK import.

Usage:

```bash
./install.command                                      # default bottle "WhiskyFix", Steam included
./install.command --skip-steam                         # engine + bottle only
./install.command --bottle "MyGames"                   # choose a bottle name
./install.command --engine-tarball ./Libraries.tar.gz  # use a local engine archive
./install.command --whisky-dmg ./Whisky-3.10.6.dmg     # use a local Whisky DMG
```

macOS Gatekeeper may block a downloaded `.command` the first time. Right-click it → **Open**, or go to **System Settings → Privacy & Security → Open Anyway**. The script may ask for your administrator password when installing Rosetta 2 or copying Whisky into `/Applications`.

**Testing status:** On 2026-12-17 the v0.1.0 preview was tested on the M5 Pro machine with an existing Whisky 3.10.6: engine detection and beta-record handling, creation of a fresh test bottle with DXVK + Launcher Compatibility, running a Windows command in that bottle, and silent Steam installation all completed. The engine download path on a completely clean macOS user account is still pending verification; treat this as a **preview**.

## Verified configuration

| Component | Value |
|---|---|
| Machine | Apple M5 Pro, arm64 |
| OS | macOS 27.2.1 (26B131) |
| App | Whisky 3.10.6 (`com.franke.Whisky`) |
| Engine | Wine Libraries **v4.9.0-beta.1**, Wine 11.23 |
| Engine SHA-256 | `bf9808ec714ee516a0265dd5cf9f82a39291ca246b331e5ad39022e20c97e4ec` |
| Graphics backend in this test | **DXVK** |
| Apple GPTK | not installed for this run |

`Libraries.tar.gz` was downloaded from the [v4.9.0-beta.1 release](https://github.com/frankea/Whisky/releases/tag/v4.9.0-beta.1) and its SHA-256 matched the release page.

> The community PR author verified the same fix with **D3DMetal** on UE 5.8: `MF_SA_D3D11_AWARE=0`, NV12 selected at index 4, 2560×1440 dynamic format change, 24 fps NV12 frames, zero `mfplat`/D3DMetal errors. My own end-to-end test was on **DXVK**; the fix lives in `winegstreamer`'s format negotiation and applies to both backends. D3DMetal is not required to run this game.

## Screenshots

| Before: no video | Before: wrong colours | After: working video |
|---|---|---|
| ![](docs/images/02-black-video.jpg) | ![](docs/images/03-green-video.jpg) | ![](docs/images/04-fixed-credits.jpg) |

All five screenshots, with captions, are in [docs/images](docs/images) and in the [Chinese article](docs/article.pdf).

## Timeline — and this is not a "first" claim

- **2026-12-09** — I bought 《酒鬼女神的酒诡》 (*PUKEY GODDESS SHOT TRICK* / *Drunken Goddess Reflux*, Steam AppID 4150720, UE5) for macOS and could not get it to load/play. The video path was broken.
- **The following days** — I tried to get it working, without a complete solution.
- **2026-12-16** — With help, I reproduced the fix with Whisky 3.10.6 + Wine Libraries 4.9.0-beta.1. The opening credits video and the character in the opening bar scene rendered correctly, with no green screen. This was the first day *my own* copy worked, not the first day anyone got it working.
- **2026-12-17** — Published this repository and the installer.

**I was not the first person to report this game running successfully on macOS.** Other people had already reported successful runs before me. This repository is not a priority or "world's first" claim: it is my reproduction, technical write-up, investigation evidence, and automation. Credit for earlier successful reports belongs to those who made them.

## Reproduce it manually

> The [one-click installer](#one-click-installer-v010-preview) automates these steps. Below are the manual steps I originally performed for the verified run.

1. Use an **Apple Silicon Mac** with macOS 15 or later. Whisky's Wine engine is x86_64; Rosetta 2 is required.
2. Install **Whisky 3.10.6** (community fork `frankea/Whisky`).
3. Install the beta engine: in Whisky, go to **Settings → Beta Engine → Try Beta Engine…** and choose **4.9.0-beta.1**. The stable 4.8.11 engine does not include the fix. (I installed the same `Libraries.tar.gz` manually into `~/Library/Application Support/com.franke.Whisky/Libraries`.)
4. Create a bottle and choose the **DXVK** graphics backend. Apple GPTK is not needed for the DXVK path.
5. In the bottle, install the Windows Steam client, log in to Steam, install the game, and launch it. With a Whisky bottle already configured, the CLI launch is:
   ```bash
   /Applications/Whisky.app/Contents/Resources/WhiskyCmd launch 4150720 --bottle <bottle-name>
   ```
   The Steam start-up can take 30–60 seconds; Steam's login window is hidden when started in the background. If the game does not appear, make sure Steam is logged in first.
6. Expected result: the opening credits show the character in colour, and the bar scene is playable.

Manual reproduction with a **CrossOver Steam bottle** is not recommended: I temporarily registered an existing 95 GB CrossOver bottle to test and that modified its registry/DLLs. A clean Whisky bottle is the right starting point for a new Mac.

## Root cause details

For full code snippets, logs and the debugging story, read the [Chinese article](docs/article.md) / [PDF](docs/article.pdf). The short version:

- The game UI works; the H.264 video area is black (or green after force-enabling NV12). `winegstreamer` logs `Skipping NV12 output format`; `SetOutputType` is never called.
- The `CW HACK 26265` code path, with the current type list, returns `YV12` for index 0 and `YV12` again for index 1, and never returns `NV12`.
- The GStreamer decoder already decodes into CPU memory. D3D awareness was an unnecessary promise that pulled UE into the broken NV12 texture path on macOS.
- Green-screen experiments: forcing NV12 through D3D11 textures (messing with `mfplat` staging / `UpdateSubresource`) made frames appear, but D3DMetal sampled the NV12 UV plane (R8G8 SRV) as zero while Y worked. Avoiding the D3D path entirely is the robust fix.

## Upstream links

- PR: [frankea/winecx-gptk#9](https://github.com/frankea/winecx-gptk/pull/9)
- Commit: [46940ae5c78dd01c34c6b8186776c2ed68a6a127](https://github.com/frankea/winecx-gptk/commit/46940ae5c78dd01c34c6b8186776c2ed68a6a127)
- Engine release: [Wine Libraries v4.9.0-beta.1 (GPTK, Wine 11.23)](https://github.com/frankea/Whisky/releases/tag/v4.9.0-beta.1)
- Whisky fork: [frankea/Whisky](https://github.com/frankea/Whisky)

## Repository layout

```text
install.command             One-click online installer (v0.1.0 preview)
docs/                       Technical article (PDF / DOCX / Markdown) and screenshots
research/                   Historical debugging notes, patches and probe source
  README.md                 What was tried before finding the upstream fix
  repro-mftprobe.c          H.264 decoder MFT output-type probe
  proposed-fix-nv12.patch   Experimental: remove the macOS NV12 skip
  proposed-fix-mfplat-nv12.patch  Experimental: mfplat NV12 staging fallback
  nv12-decode-proof.txt     Evidence that the decoder can output NV12
  update-validation.md      Notes from the pre-upstream investigation
  trace-excerpt.txt         Wine mfplat trace excerpt
  system-info.txt           Test machine information
```

My experimental source branches are kept separately for history only:

- [KryptonKara/winecx `media-nv12-macos`](https://github.com/KryptonKara/winecx/tree/media-nv12-macos)
- [KryptonKara/winecx-gptk `media-nv12-macos`](https://github.com/KryptonKara/winecx-gptk/tree/media-nv12-macos)

They are **not required** to reproduce the working setup. Use the upstream 4.9.0-beta.1 engine.

## Roadmap

- [x] Reproduce the fixed video path on Whisky 3.10.6 + Wine Libraries v4.9.0-beta.1
- [x] Publish the technical write-up and evidence
- [x] `install.command` v0.1.0 preview: Whisky + beta engine + DXVK bottle + silent Steam
- [ ] Clean-machine verification (fresh macOS user, empty Whisky engine directory)
- [ ] Optional offline DMG / custom Whisky release
- [ ] Independent D3DMetal reproduction on this game

## Credits

The real fix was done upstream:

- [frankea/Whisky](https://github.com/frankea/Whisky) — community Whisky fork and beta engine build
- [@ethancai858](https://github.com/ethancai858) — author of [winecx-gptk#9](https://github.com/frankea/winecx-gptk/pull/9): offer NV12 last and disable D3D awareness on macOS
- [dappermint/winecx](https://github.com/dappermint/winecx) and the Wine / CrossOver / GStreamer / D3DMetal maintainers

My contribution here is the reproduction, the investigation notes, the D3D11/NV12 probe findings, and the documentation.

## 中文简介

这里是《酒鬼女神的酒诡》在 Apple Silicon Mac 上用 Whisky 成功运行并正常播放 H.264 视频的复现记录。时间线：我于 **2026-12-09** 购买游戏，当时加载/播放失败；过了几天（**12 月 16 日**）才在协助下完成复现并解决。**我不是第一个报告该游戏在 macOS 上运行成功的人**——此前已经有人报告过成功运行。这里只是我自己的复现记录、技术文章和安装脚本，不是首发或“世界第一个”的声明；更早成功报告的功劳属于他们。

根因是 macOS 版 Wine 的 `CW HACK 26265` 隐藏了 UE5 唯一接受的 NV12 输出，同时 `MF_SA_D3D11_AWARE` 把 UE 引向 D3DMetal 无法创建的 NV12 staging texture。最终修复来自社区的 **Whisky Wine Libraries v4.9.0-beta.1**（补丁 0009 + 0010）：NV12 改为最后提供，并在 macOS 上关闭 D3D awareness，让 UE 直接消费 CPU 的 NV12 样本。

完整中文长文见 [docs/article.pdf](docs/article.pdf) 或 [docs/article.docx](docs/article.docx)。我的实测环境是 Whisky 3.10.6 + v4.9.0-beta.1 + DXVK；D3DMetal 路径由 PR 作者验证。

一键安装脚本是 [`install.command`](install.command)（v0.1.0 预览版）：双击后会安装 Rosetta 2（如缺失）、Whisky 3.10.6、beta 引擎、创建一个 DXVK 瓶，并静默安装 Steam。**Steam 登录和游戏安装仍需手动完成**（无法自动化，也不应自动化）。脚本已在现有环境上做过一次新瓶验证；干净 macOS 用户下的完整测试仍在进行中。

## License

- Text, scripts and documentation in this repository: [MIT](LICENSE), © 2026 KryptonKara.
- The screenshots show the game and belong to their respective rights holders; they are included for technical commentary.
- Upstream projects and patch provenance: see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

This repository does **not** include Whisky, Wine, Apple GPTK/D3DMetal, Steam or game binaries.
