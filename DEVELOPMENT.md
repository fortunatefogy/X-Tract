# Development setup

## Run Linky on an Android device

Install Flutter and Android Studio, connect the phone, then run from the repository root:

```powershell
flutter pub get
flutter run
```

The app runs extraction on the phone and does not require a separate server. It embeds yt-dlp using Chaquopy for supported site links, and falls back to public HTML/WebView inspection. Paste or share one or more links; multiple URLs are deduplicated and checked in sequence, up to 20 at a time. Yt-dlp playlist links are capped at 20 entries. Results include extracted thumbnails, duration/uploader metadata, and progressive quality choices when the site exposes them. In the in-app browser, actively playing HTML5 videos appear in a strip above the page and at the top of the Videos results. HTML inspection also covers common image, video, audio, subtitle, and document formats; page tags and links; responsive and lazy image sources; inline/computed CSS backgrounds; Open Graph/Twitter metadata; JSON-LD; browser resource requests; and fetch/XHR responses. Results are deduplicated and grouped by type.

Selected media downloads stay in Linky's app storage. Open Downloads to play saved video files, view images, delete files, or select items and save copies to the phone Gallery.

Site support varies with the embedded yt-dlp version and each site's current behavior. `yt-dlp-ejs` is installed alongside yt-dlp for YouTube challenge solving, and a QuickJS-NG 0.18.0 arm64 runtime is bundled as `android/app/src/main/jniLibs/arm64-v8a/libqjs.so` (16 KB page aligned, MIT licensed). The Python extractor passes it to yt-dlp as `js_runtimes`, so YouTube can solve JavaScript challenges without Deno or Node. To rebuild it, compile QuickJS-NG's `qjs` with NDK clang for `aarch64-linux-android24` and name the executable `libqjs.so`. Login-only media, DRM, and encrypted streams are not bypassed. HLS and DASH manifests exposed by yt-dlp or the page are surfaced as selectable qualities and downloaded with Linky's native HLS/DASH downloaders (AES-128, fMP4 init segments, byte ranges, SegmentTemplate/SegmentBase). Split adaptive streams that need re-encoding are still limited by the device muxer. A browser `blob:` video can be saved when the page exposes it as a readable Blob, up to 512 MB; MediaSource streams and protected player data remain unavailable. WebView request monitoring also has platform limits and cannot see every service worker or protected player request. Static extraction covers Open Graph/Twitter metadata, typed JSON-LD, `srcset` (largest candidate), `<picture>` sources, inline player configs, CSS backgrounds, platform iframes, and magic-byte sniffing for extensionless links. URL warnings identify suspicious patterns but are not a full threat scanner.

Telegram integration remains deferred. Its bot token must stay on the backend.
