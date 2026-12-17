# Research notes — before the upstream fix

These files are the evidence and experimental artifacts from the investigation that happened **before** we found the upstream fix in Whisky's Wine Libraries v4.9.0-beta.1. They are kept for history and for anyone debugging a similar Media Foundation / NV12 issue.

They are **not required** to run the game. The working, recommended setup is:

- Whisky 3.10.6
- Wine Libraries **v4.9.0-beta.1** (which already includes the clean upstream fix)
- DXVK graphics backend (the configuration verified end-to-end here)

## What was tried

The investigation started on CrossOver Preview 27.0.0.41303 / Wine 11.19:

1. **Remove `CW HACK 26265`** so the H.264 decoder MFT offers NV12 (`proposed-fix-nv12.patch`).
   - `nv12-decode-proof.txt` shows the probe then gets NV12 output and decodes frames.
   - `update-validation.md` records the validation.
2. **Make D3D11 NV12 frames reach the game** by patching `mfplat` to fall back to `UpdateSubresource` when D3DMetal cannot create an NV12 staging texture (`proposed-fix-mfplat-nv12.patch`).
   - Frames appeared, but the in-game video was green.
   - A small D3D11 probe found that on D3DMetal the Y plane (R8 SRV) sampled normally while the NV12 UV plane (R8G8 SRV) sampled as zero. An independent R8G8 texture worked.
3. **Use Whisky's Wine Libraries v4.9.0-beta.1 instead.** Upstream PR #9 had already fixed the same problem in a much cleaner way:
   - offer NV12 at the end of the list instead of hiding it;
   - disable D3D awareness on macOS so UE consumes CPU NV12 samples directly.

The upstream approach avoids the D3D11 NV12 staging and UV-plane sampling path entirely.

## Files

| File | Description |
|---|---|
| `proposed-fix-nv12.patch` | Source diff for `dlls/winegstreamer/video_decoder.c` (remove the macOS NV12 skip), against Wine 11.19-era source. **Experimental; superseded by upstream patch 0009.** |
| `proposed-fix-mfplat-nv12.patch` | Source diff for `dlls/mfplat/buffer.c`: fallback to `UpdateSubresource` when a D3D11 NV12 staging texture cannot be created. **Experimental; not part of the final setup.** |
| `repro-mftprobe.c` | Minimal probe that drives Wine's H.264 decoder MFT directly and prints the offered output types and decode results. Built in the CrossOver-era investigation. |
| `nv12-decode-proof.txt` | Probe output: with the NV12 skip removed, NV12 is offered, `SetOutputType` succeeds and frames come out. |
| `update-validation.md` | Notes from validating the NV12-skip removal on the old engine. |
| `trace-excerpt.txt` | Excerpt of the Wine `mfplat` trace showing the failed NV12 staging / `ProcessOutput` path. |
| `system-info.txt` | The test machine and the old CrossOver Preview configuration. |

## What is **not** included

- CrossOver Preview binaries / DLLs. Those are proprietary and must not be redistributed.
- Any Wine/Whisky build output. Only source diffs and notes are included.
- Apple GPTK / D3DMetal files.
- Steam data, game files, credentials, or bottle data.

## Experimental forks

These branches are kept for history only and are not used by the working setup:

- [KryptonKara/winecx `media-nv12-macos`](https://github.com/KryptonKara/winecx/tree/media-nv12-macos)
- [KryptonKara/winecx-gptk `media-nv12-macos`](https://github.com/KryptonKara/winecx-gptk/tree/media-nv12-macos)

## Upstream references

- [frankea/winecx-gptk#9](https://github.com/frankea/winecx-gptk/pull/9)
- Commit [`46940ae`](https://github.com/frankea/winecx-gptk/commit/46940ae5c78dd01c34c6b8186776c2ed68a6a127)
- [Whisky v4.9.0-beta.1 release](https://github.com/frankea/Whisky/releases/tag/v4.9.0-beta.1)
