## Update: removing the skip makes NV12 work (validated on the engine binary)

We tested whether `CW HACK 26265` is still needed by patching the built engine
(`winegstreamer.dll` from the CrossOver Preview 20261111 engine) so that
`transform_GetOutputAvailableType` no longer skips NV12 on macOS
(one conditional jump turned into an unconditional one; the source-level diff
is `proposed-fix-nv12.patch`, a single hunk in
`dlls/winegstreamer/video_decoder.c`).

Result with the patched engine, using a small probe that drives the H.264
decoder MFT directly (H.264 input with avcC in MF_MT_USER_DATA, caller-provided
output samples):

- `GetOutputAvailableType(0, 0)` now returns **NV12** (then YV12, IYUV, I420, YUY2)
- `SetOutputType(NV12)` succeeds; `GetOutputCurrentType` = NV12
- decoding a 1280x720 H.264 elementary stream: 40 input packets -> **30 output
  frames** (NV12) from the MFT; the same probe with YV12 requested gets 29 frames
- no crash, no hang

So in this engine the NV12 output path (h264parse -> vtdec -> videoconvert ->
NV12) does work through the MFT; the macOS skip hides a working path rather than
avoiding a broken one. Suggest retrying without the hack in this fork's CI.

(For completeness: a first probe run crashed inside winegstreamer because it
called ProcessOutput without providing an output sample on a non-provides-samples
MFT; that is a probe bug, and with proper samples everything works.)
