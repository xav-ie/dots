// Hardware video decode through VA-API on the Intel iGPU (intel-media-driver).
// Appended to each profile's user.js so it applies before the GPU process starts.
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("media.rdd-ffmpeg.enabled", true);
// Reset the overrides the NVIDIA setup needed; user.js values linger in prefs.js otherwise.
user_pref("media.hardware-video-decoding.force-enabled", false);
user_pref("widget.dmabuf.force-enabled", false);
user_pref("gfx.x11-egl.force-enabled", false);
user_pref("gfx.webrender.compositor.force-enabled", false);
user_pref("media.av1.enabled", true);
