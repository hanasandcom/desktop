# Local Windows video backend patch

This is video_player_win 3.3.2 (BSD-3-Clause; see LICENSE) with a narrowly scoped
Windows robustness patch. If the Flutter-provided D3D adapter returns
DXGI_ERROR_UNSUPPORTED while creating a video-capable device, the backend
retries through D3D11 WARP so Media Foundation can use its software video
pipeline. If the software adapter has no physical DXGI output, decoded frames
are polled with a paced timer instead of dereferencing a missing output.

The public Dart API and normal hardware-adapter path are unchanged. When
updating this vendored plugin, reapply and retest the fallback against the
Windows H.264 smoke test before changing this override.
