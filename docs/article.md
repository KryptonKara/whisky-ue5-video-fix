# Mac 上 UE5 游戏没视频？从 CW HACK 26265 到 Whisky 的 NV12 修复

**2026-12-16 · macOS 27.2.1 / Apple M5 Pro / Whisky 3.10.6 / Wine Libraries 4.9.0-beta.1**

我在 Mac 上用 Wine 环境玩《酒鬼女神的酒诡》（UE5 视觉小说）时遇到一个很典型的媒体 Bug：游戏逻辑正常，能进牌桌、能举杯、能继续剧情，但**人物的动画（mp4 / H.264 视频）完全出不来**——要么卡在开场，要么黑屏，要么整片绿色。排查了一圈，最终发现根因不在“解码器坏了”，而是 Wine 的 Media Foundation 和 macOS 图形后端之间的格式协商问题；而社区的 Whisky fork 已经通过两个小补丁修掉了它。

这篇文章把根因、弯路、以及 4.9.0-beta.1 的修复逻辑说清楚。

## 太长不看

1. UE5 的 Media Foundation 播放器（WmfMedia / Electra）只接受 **NV12** 格式的 H.264 解码结果。
2. macOS 版 Wine 的 `winegstreamer` 里有一个 `CW HACK 26265`，会在 `GetOutputAvailableType` 里**把 NV12 藏起来**；于是游戏枚举不到可用格式，根本不会调用 `SetOutputType`，视频永远不出现。
3. 即使把 NV12 放出来，Wine 解码器还声明自己支持 D3D（`MF_SA_D3D11_AWARE=1`）；UE 于是传入 `IMFDXGIDeviceManager`，让它往 D3D11 NV12 纹理里写。D3DMetal 不支持创建 CPU 可访问的 NV12 **staging texture**，这一步失败（`0x80070057`），`ProcessOutput` 返回 `0xC00D36BB`，视频还是空白。
4. Whisky 社区 fork 的 **Wine Libraries v4.9.0-beta.1**（Wine 11.23）包含两个补丁：
   - `0009`：macOS 上不再隐藏 NV12，而是把它放到输出类型列表的**最后**（YV12、IYUV、I420、YUY2、NV12），并修掉了重复出现 YV12 的 off-by-one；
   - `0010`：在 macOS 上关闭 `MF_SA_D3D_AWARE` / `MF_SA_D3D11_AWARE`，让解码器输出 **CPU 内存**的 NV12 样本，UE 直接消费 CPU 帧，完全绕开 D3DMetal 不擅长的 NV12 纹理上传路径。
5. 我用 **Whisky 3.10.6 + 4.9.0-beta.1 引擎**实测，游戏已经正常跑起来，开场字幕和牌桌场景里梵·醺儿都能看到（文末截图）。

---

## 症状

### 1. 视频根本不出现

修复之前，游戏最初卡在开场声明界面；真正的过场视频区域一直是黑色，右下角只有一个 `Skip` 按钮。

![游戏卡在开场声明界面，视频始终没有出现](images/01-stuck-warning.jpg)

*图 1：游戏停在开场声明，视频始终没有出现。*

![本该播放视频的区域全黑，只剩 Skip 按钮](images/02-black-video.jpg)

*图 2：视频区域全黑，只剩 Skip。游戏逻辑本身没有卡死。*

从 Wine 的 `winegstreamer` 日志能看到问题：

```
warn:mfplat:transform_GetOutputAvailableType Skipping NV12 output format
```

同类日志出现了好几次，而整个启动过程里 `SetOutputType` **一次都没有被调用**——调用方枚举完输出格式后，没有找到它要的类型，就把解码器释放了。

### 2. 强行恢复 NV12 后，变成整片绿色

后来我把 NV12 塞回输出类型，又试了 `mfplat` 里几条把 CPU 帧上传进 D3D11 NV12 纹理的路径（staging、`UpdateSubresource`、直接 `Map`）。帧确实能进纹理，但画面变成了整片绿色：

![强行走 D3D11 NV12 纹理路径时，整个视频区域变绿](images/03-green-video.jpg)

*图 3：帧已经来了，但颜色不对；这也是为什么会从“没有画面”变成“绿色画面”。*

图 2 和图 3 很能说明问题：**“解码出帧”和“把帧正确显示到屏幕上”是两件不同的事**。

---

## 根因一：NV12 被 macOS 专用补丁藏起来了

UE5 的 Media Foundation 播放器只接受 `MFVideoFormat_NV12`。在上游 Wine 的 `dlls/winegstreamer/video_decoder.c` 里，解码器支持的输出类型顺序是：

```
NV12 → YV12 → IYUV → I420 → YUY2
```

但 macOS 版源码里有一段：

```c
/* CW HACK 26265 */
if (is_macos() && IsEqualGUID(decoder->output_types[index], &MFVideoFormat_NV12))
{
    WARN("Skipping NV12 output format\n");
    index++;
    if (index >= decoder->output_type_count)
        return MF_E_NO_MORE_TYPES;
}
```

它在 `GetOutputAvailableType` 返回当前类型之前，如果发现当前是 NV12，就把 `index` 再加一。于是：

- 请求 index 0：跳过 NV12，返回 YV12；
- 请求 index 1：这一项本身是 YV12，不是 NV12，于是又返回 YV12——**YV12 重复了**；
- 后面才是 IYUV / I420 / YUY2。

结果就是：**调用者永远找不到 NV12**。UE 的 Electra 播放器只认 NV12，于是放弃；游戏界面正常，视频永不出现。日志里不断重试、单核空转，就是卡在这里。

---

## 根因二：D3D awareness 把 UE 引向了 D3DMetal 不支持的路径

只在 `GetOutputAvailableType` 里恢复 NV12 还不够。`winegstreamer` 的解码器会声明自己支持 D3D：

```
MF_SA_D3D_AWARE      = TRUE
MF_SA_D3D11_AWARE    = TRUE
```

UE 看到这个标记后，会传入 `IMFDXGIDeviceManager`，并期望解码器直接往 D3D11 的 NV12 纹理里写帧。Wine 的 `mfplat` 在把 CPU 解码结果复制进 DXGI 表面时，需要创建一个 NV12 的 staging texture：

```c
texture_desc.Usage = D3D11_USAGE_STAGING;
texture_desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ | D3D11_CPU_ACCESS_WRITE;
ID3D11Device_CreateTexture2D(device, &texture_desc, NULL, &rb_texture);
```

而 D3DMetal 对平面格式（planar format）的 staging texture 是拒绝的：

```
warn:mfplat:dxgi_surface_buffer_create_readback_texture Failed to create readback texture, hr 0x80070057
err:mfplat:transform_ProcessOutput Failed to output sample, hr 0xc00d36bb
```

（`0x80070057` 是 `E_INVALIDARG`，`0xC00D36BB` 是 Media Foundation 的 `MF_E_UNEXPECTED`。）

于是帧还是进不了纹理，UE 的 Electra 会拆掉视频和音频解码器；视频继续空白。

顺带一提，日志里那些 `aacparse: Need codec_data for raw AAC` 是**误导项**，AAC 解码器本身能协商、能解码，和视频问题无关。

---

## 一条弯路：为什么会出现绿屏

在找到社区修复之前，我试过“保留 D3D 纹理路径、修 `mfplat`”这条路：包括给 NV12 强制 `UpdateSubresource`、直接 `Map` 纹理等。帧能写进去，但画面是绿的（图 3）。

用最小 D3D11 探针可以看到其中一个很硬的问题：在 D3DMetal 上，NV12 纹理的 **Y 平面**（R8 SRV）可以正常采样，但 **UV 平面**（R8G8 SRV）采样到的是 0。Y 有值、UV 全 0，做 YUV→RGB 转换后自然就是整片绿色。

这也解释了为什么社区的修法更干净：**既然 `winegstreamer` 本来就是在 CPU 内存里解码，就不应该对 macOS 声称自己支持 D3D**。只要关掉 D3D awareness，UE 就会直接拿 CPU 的 NV12 样本，走自己的 NV12→RGB shader；既不会创建 staging texture，也不会碰上面那个有问题的 NV12 纹理采样路径。

---

## Whisky 的修复逻辑

修复在 `frankea/Whisky` 使用的 Wine 引擎里，具体是两个补丁：

- PR：[frankea/winecx-gptk#9](https://github.com/frankea/winecx-gptk/pull/9)
- 提交：[46940ae](https://github.com/frankea/winecx-gptk/commit/46940ae5c78dd01c34c6b8186776c2ed68a6a127)
- 发布：[Wine Libraries v4.9.0-beta.1 (GPTK, Wine 11.23)](https://github.com/frankea/Whisky/releases/tag/v4.9.0-beta.1)

### Patch 0009：NV12 放到最后，而不是隐藏

`0009-winegstreamer-offer-NV12-last-instead-of-hiding-it-on-macOS.patch`

- macOS 上不再跳过 NV12，而是把它移到输出类型列表的末尾：`YV12, IYUV, I420, YUY2, NV12`；
- 删除重复的 YV12；
- 取 index 0 的老调用者行为不变（还是 YV12），而寻找 NV12 的调用者能找到它；
- 如果某个游戏被这个变化影响，可以设置 `WINE_MF_HIDE_NV12=1` 恢复旧行为。

### Patch 0010：关闭 D3D awareness

`0010-winegstreamer-disable-D3D-awareness-on-macOS.patch`

- 在 macOS 上把 `MF_SA_D3D_AWARE` 和 `MF_SA_D3D11_AWARE` 设为 `FALSE`；
- 解码器明确告诉调用方：我输出的是 CPU/software samples；
- UE 的 Electra 播放器于是直接使用 CPU NV12 的 `IMFMediaBuffer`，不再请求一个它无法正确处理的 D3D11 NV12 表面；
- 作者验证时看到 `MF_SA_D3D11_AWARE=0`、选择 index 4 的 NV12、处理 2560×1440 的动态格式切换，并以 24 fps 输出 NV12 帧，`mfplat` / D3DMetal 零错误，画面正常。

这个修复的重点不是“让解码器更强”，而是**让解码器如实描述自己的能力**。

---

## 我的实测

- 环境：Whisky 3.10.6；引擎 Wine Libraries v4.9.0-beta.1（Wine 11.23）；下载的 `Libraries.tar.gz` SHA-256 与发布页一致。
- 为了验证，我把已有的 CrossOver Steam 瓶原地注册成了 Whisky 瓶（没有复制那个 95GB 的瓶），登录 Steam 后从 Whisky 启动游戏。
- 需要说明：我最终跑通的测试使用的是 **DXVK 后端**。4.9.0-beta.1 引擎包本身不含 Apple 的 GPTK 文件；我手工把 CrossOver 的 GPTK 拼到引擎里时，Steam 启动出现了 page fault，所以改用 DXVK。社区 PR 作者在 UE 5.8 上验证的是 D3DMetal 路径；修复本身在 `winegstreamer` 的格式协商层，对两个后端都有意义。
- 结果：开场字幕里的梵·醺儿正常出现，跳过开场后牌桌场景和人物也正常（图 4、图 5 来自这次 DXVK 运行）：

![修复后：开场字幕里的梵·醺儿](images/04-fixed-credits.jpg)

*图 4：修复后的开场字幕，梵·醺儿正常显示，颜色正确。*

![修复后：牌桌场景](images/05-fixed-gameplay.jpg)

*图 5：修复后进入牌桌场景，人物和背景都正常。*

## 如何尝鲜

- 安装 Whisky 3.10.4 或更高版本（社区 fork 的 cask：`brew install --cask frankea/whisky/whisky`）。
- 在 Whisky 里：**Settings → Beta Engine → Try Beta Engine…**，选择 4.9.0-beta.1。
- 稳定引擎 4.8.11 不含这个修复，Beta 引擎也不会自动安装。
- 如果遇到个别游戏不兼容，可以临时用 `WINE_MF_HIDE_NV12=1` 回到旧格式列表。

## 致谢

感谢 frankea/Whisky、dappermint/winecx 和这一修复的贡献者 @ethancai858（PR #9），以及 Wine / CrossOver / GStreamer / D3DMetal 的维护者。没有社区的引擎构建和这些补丁，这个游戏在 Mac 上的视频问题还会继续是个黑盒。

---

*本文写于 2026-12-16。测试环境：macOS 27.2.1，Apple M5 Pro。文中截图来自实际游戏运行画面；图 1–3 为修复前的阶段，图 4–5 为 4.9.0-beta.1 下的实际画面。*
