# Linky Improvement Roadmap


Status: `M1 complete; M2 instant/options/Wi-Fi/failed-scan pending verification; M3 playback pending; M4 playlist verified, gallery pending; M5 partially started`
Last updated: 2026-11-29

Legend: `[ ]` pending · `[x]` done

Update this file after each completed item. Keep the status line in sync with the
first unfinished milestone. Do not mark an item done until its tests and build
checks pass.

---

## Milestone 1 — Engine, safety, and foundations

**Outcome:** detection stays accurate over time, settings survive crashes, users
can back up and go incognito.

### Device verification (2026-11-28)
- Device: `25053PC47I` (arm64-v8a), release APK installed.
- `libqjs.so` is executable and reports `0.18.0`.
- Shared `https://www.youtube.com/watch?v=dQw4w9WgXcQ` → 23 media items, including 2160p, audio M4A/WEBM and English subtitles.
- UI verification: preset chips, clipboard banner, share Instant/Options actions.

### Tasks
- [x] Add `JsonFileStore` (atomic temp+rename, debounce, schema version, corruption recovery).
- [x] Migrate `SettingsService._save` to `JsonFileStore`.
- [x] Migrate `BrowserSessionService` to `JsonFileStore`.
- [x] Migrate `HistoryService` to `JsonFileStore`.
- [x] Add engine manager UI: yt-dlp / EJS / QuickJS versions, stable/nightly channel, check, update, rollback.
- [x] Implement OTA download of official `yt-dlp` + `yt-dlp-ejs` wheels with SHA-256 verification.
- [x] Unpack OTA wheels to app support storage and write `active_engine.json` pointer.
- [x] Add `linky_ytdlp.py` bootstrap that loads the active engine before importing `yt_dlp`.
- [x] Prompt for restart after an engine update; keep bundled fallback.
- [x] Add automatic rollback after repeated extraction failures.
- [x] Add auto-check interval setting (off / daily / weekly) for engine updates.
- [x] Run the auto-check on startup and update only when a newer version exists.
- [x] Add backup/restore JSON: settings, history, bookmarks, folders, queue.
- [x] Extend backups with presets, site rules, observers and archive when those land.
- [x] Exclude cookies and proxy credentials from default backups.
- [x] Add export to public Downloads and SAF import with `file_selector`.
- [x] Add incognito mode gating history, browser session, detection logs, and playback positions.
- [x] Add incognito indicator and setting.
- [x] Add diagnostics: engine/QJS status, last update, last extraction error, export log.
- [x] Add tests: atomic store round-trip, backup schema validation, incognito gates, checksum verifier.

### Acceptance
- [x] QuickJS runs on the device (`libqjs.so --version` → 0.18.0).
- [x] yt-dlp + QuickJS extraction verified on the device: a shared YouTube link returned 23 items including 2160p, audio M4A/WEBM, and subtitles.
- [x] Engine updates and rolls back successfully on a device.
- [x] Settings survive process kill and corrupted-file recovery.
- [x] Backup restores on a clean install. (device 2026-11-29: fresh install, restore rebuilt history/bookmarks/archive)
- [x] Incognito leaves no history/logs/positions.
- [x] `flutter analyze` clean, tests pass, debug + release APKs build.

---

## Milestone 2 — Instant/powerful download flow

**Outcome:** one-tap downloads, per-download control, organised files, no repeated setup.

### Tasks
- [x] Add `DownloadPreset` model + `PresetService` (Best video, 1080p, 720p, Audio M4A, Ask).
- [x] Add preset picker to Home and Settings.
- [x] Add `Instant` action to the share sheet using the active preset.
- [x] Make long-press Extract use the active preset.
- [x] Add `DownloadOptions` model (quality, container, audio-only, subtitles, thumbnail, metadata, folder, filename, Wi-Fi-only).
- [x] Add per-download options bottom sheet and remember last-used values.
- [x] Apply options to batch selections.
- [x] Persist `DownloadOptions` fields in `DownloadRecord` with backward-compatible defaults.
- [x] Add `FilenameTemplate` resolver (`{title}`, `{uploader}`, `{site}`, `{date}`, `{quality}`, `{ext}`, `{format_id}`).
- [x] Add live filename preview, sanitisation, and collision suffix.
- [x] Add auto-subfolders by site/type.
- [x] Add `SiteRule` model + `SiteRulesService` (types, minimum size, quality, folder, skip).
- [x] Apply site rules in Home/Share filtering and quick presets.
- [x] Add a Site rules editor UI in Settings.
- [x] Add clipboard link banner with Download/Open/Dismiss; setting to disable.
- [x] Add persisted failed scans with Retry/Open.
- [x] Add Wi-Fi-only flag for all engines (native network-state channel for HLS/chunked/yt-dlp).
- [x] Add per-download priority and `background_downloader` priority mapping.
- [x] Add reorderable active download queue.
- [x] Add live speed and ETA text to active download cards (stage text pending).
- [x] Add "Video + separate audio file" output mode.
- [x] Add download-history search and clipboard export.
- [x] Add download-history import from JSON/CSV.
- [x] Add a per-download details page (files produced, source, metadata, open/share/delete).
- [x] Add scheduled downloads by date and time (while Linky is running; WorkManager later).
- [x] Add container preference (original / MP4 / WebM where supported).
- [x] Add audio format preference (M4A / AAC / Opus; MP3 is deferred until an encoder is bundled).
- [x] Add format sorter preference (quality / size / title).
- [x] Add tests: template resolver, preset/options serialisation, site-rule filtering.
- [x] Add queue-ordering test.

### Acceptance
- [ ] Share → Instant downloads with the saved preset.
- [ ] Options sheet controls the output file and metadata.
- [x] Template preview matches the saved filename.
- [ ] Wi-Fi-only tasks wait on cellular.
- [ ] Failed scans retry successfully.
- [x] Active queue can be reordered. (device test: reorderQueue moves and clamps; up/down wired in downloads)

---

## Milestone 3 — Media Studio

**Outcome:** premium playback and editing without ffmpeg.

### Tasks
- [x] Add `SponsorBlockService` (segments by YouTube video ID, cache).
- [x] Add SponsorBlock auto-skip in the player with an Undo toast.
- [x] Capture `chapters` from yt-dlp into `DownloadRecord`.
- [x] Write a metadata/chapter sidecar JSON next to downloaded files.
- [x] Add player chapter sheet and chapter seek.
- [x] Add subtitle parser for VTT/SRT.
- [x] Add automatic subtitle overlay in the player.
- [x] Add subtitle language picker and on/off control.
- [x] Add Media3 dependencies (`media3-transformer`, `media3-effect`).
- [x] Add Kotlin `Media3Editor` trim with progress and timeout.
- [x] Add crop and split-by-chapters to `Media3Editor`.
- [x] Add Flutter media editor screen with preview and trim range.
- [x] Add crop sliders and split-by-chapters controls to the editor screen.
- [x] Add entry point from playback.
- [x] Add `mutagen` to Chaquopy.
- [x] Add Python `linky_tags.py` for title/artist/comment and cover art (MP3/M4A).
- [x] Pass metadata from `DownloadRecord` at enqueue.
- [x] Add "Save thumbnail to gallery" action for downloaded video.
- [x] Add share-thumbnail action.
- [x] Add auto-translated subtitle selection where yt-dlp exposes it.
- [x] Add subtitle format conversion (VTT/SRT/ASS) and export.
- [x] Add multi-cut editing (join chapter ranges into one file).
- [x] Add "Extract audio from a saved video" action without re-fetching the link.
- [x] Add multiple audio-track selection where the source exposes them.
- [x] Add embedded chapter metadata where the output container supports it.
- [x] Add tests: VTT/SRT parser, chapter model, trim range validation, tag writer.

### Acceptance
- [ ] Sponsor segments skip automatically and can be undone.
- [ ] Chapter seek works offline.
- [ ] Trim/crop outputs play on device.
- [ ] Tags/cover art appear in the library.
- [ ] Original file fallback is used when Media3 cannot process a format.

---

## Milestone 4 — Discovery and deduplication

**Outcome:** playlists, galleries, and duplicate-free downloads.

- [x] Add Python `extractPlaylist` using `extract_flat` with entries, thumbnails, and duration.
- [x] Add `PlatformExtractor.extractPlaylist` channel method.
- [x] Add Flutter playlist picker with multi-select, ranges, sort, and select-all.
- [x] Enqueue selected playlist items through the existing download service.
- [x] Add `DownloadArchiveService` with URL+format keys and SHA-256 content hashes.
- [x] Add `crypto` dependency and stream hashing after completion.
- [x] Show "Already downloaded" on enqueue.
- [x] Add a re-download action for archived items (Download anyway).
- [x] Add gallery-dl to Chaquopy and a `linky_gallery.py` URL/metadata lister.
- [x] Merge gallery-dl results for gallery-heavy hosts.
- [x] Add GPL-2.0 and third-party license notices.
- [x] Add `.txt` / clipboard-list bulk link import and processing.
- [x] Add bulk playlist editing (type, quality, folder, filename template) before enqueue.
- [x] Add gallery minimum resolution and image count cap.
- [x] Add gallery ZIP export from Library selection.
- [x] Add library auto-grouping by site/type/playlist.
- [x] Add archive key/hash tests.
- [x] Add playlist diffing and recorded gallery fixture tests.

### Acceptance
- [x] A 100-item playlist loads fast and can be selectively queued. (device 2026-11-29: 182 entries in ~3 s; picker selects subset)
- [x] Duplicate URL or hash prompts correctly.
- [ ] Instagram carousel/Pixiv gallery returns full image sets.
- [ ] Gallery-dl is optional and disclosed.

---

## Milestone 5 — Automation and polish

**Outcome:** set-and-forget downloads and a finished, localised app.
### Tasks
- [x] Add cookies manager: host list, counts, Netscape export, cookies.txt import, clear per host.
- [x] Add observer sources model + service (playlist/channel, last seen IDs, preset, interval).
- [x] Check observers on app start and manually first.
- [x] Add WorkManager background checks after foreground flow is stable.
- [x] Enqueue only new observer items and respect Wi-Fi-only.
- [x] Add `flutter_localizations`, `l10n.yaml`, and ARB files.
- [ ] Migrate strings to localization incrementally.
- [x] Add optional system-accent matching with brand-accent fallback.
- [x] Add optional WebDAV/Nextcloud upload after completion (off by default).
- [x] Add cookie expiry detection and per-cookie enable/disable in the cookies manager.
- [x] Add YouTube PO token generation (BGUtils/WebView) for stubborn formats.
- [ ] Add optional `curl-cffi` impersonation support in the embedded engine.
- [x] Add Android Quick Settings tile that opens Linky for clipboard/instant download.
- [x] Add Android 16 live notification with thumbnail, uploader, Open, and Share.
- [x] Add background audio playback mode with a media notification.
- [x] Add large-screen/tablet layout support (side rail at 840 dp).
- [x] Add predictive back animation support.
- [x] Add customizable bottom navigation tabs.
- [x] Add file manager: clear caches, temporary files, and leftover work directories.
- [x] Add in-app update check for Linky releases (GitHub channel).
- [x] Add "Set as ringtone/notification sound" for downloaded audio.
- [x] Add optional lyrics lookup and `.lrc` export for downloads.
- [x] Add TikTok no-watermark detection path via hidden WebView.
- [x] Add Tasker/automation deep links (`linky://download?url=...`, `linky://share?url=...`).
- [x] Add optional encrypted cookie export.
- [ ] Add optional GPG/signature verification for engine updates in addition to SHA-256.
- [x] Add GitHub Actions CI: analyze, Dart tests, Python tests, debug APK, release build.

### Acceptance
- [ ] Cookie export/import works with yt-dlp.
- [ ] Observers download new uploads exactly once.
- [x] App runs in a second language.
- [ ] CI catches regressions on every push.

---

## Cross-cutting engineering

- [x] Add `DownloadPreset`, `DownloadOptions`, `SiteRule`, `Chapters`, `ObserverSource`, `ArchiveEntry`, `FailedScan` models with safe `fromJson` defaults.
- [x] Put every new persisted service behind `JsonFileStore` with `version` + migration.
- [ ] Reuse `app_ui.dart`, `motion.dart`, skeletons, and haptics in all new screens.
- [x] Verify OTA updates with SHA-256; never expose arbitrary yt-dlp flags.
- [x] Exclude cookies and secrets from backups by default; never log secrets.
- [x] Add fixture-based extraction tests and widget tests for new sheets.
- [x] Keep `flutter analyze` clean after every milestone.
- [x] Keep `flutter build apk --release` green after every milestone.

---

## Decisions

- [x] Include gallery-dl (GPL-2.0; personal/sideloaded use, add notices).
- [x] Use AndroidX Media3 for editing; do not bundle ffmpeg.
- [x] SponsorBlock is playback-skip only, not file cutting.
- [x] Observer starts manual/on-open; background is a later sub-step.
- [x] Cookies are excluded from backup unless a separate encrypted export is added.
- [x] No new state-management framework; keep singleton services + JSON files.

---

## Research references

- Seal — https://github.com/JunkFood02/Seal
- YTDLnis — https://github.com/deniscerri/ytdlnis
- Grab — https://github.com/Asta39/grab
- Hoard — https://github.com/Md-nexus/Hoard
- GDL-Android — https://github.com/RenX86/GDL-Android
- Gabi — https://github.com/Hotaro26/gabi
- godlo — https://github.com/eggplants/godlo
- Kheench — https://github.com/bangash40/kheench
- DBase Downloader — https://github.com/DBase-In-Rs/Downloader
- Vidra — https://github.com/chomusuke-mk/vidra
- gallery-dl — https://github.com/mikf/gallery-dl

---

## Feature parity audit

Every notable feature from the researched projects is listed below with a
status: **Already present**, **Planned (milestone)**, **Deferred**, or
**Excluded** (with reason).

### Seal
| Feature | Status |
|---|---|
| yt-dlp universal downloads | Already present |
| Playlist download | Already present (basic); picker in M4 |
| Custom output template | Planned M2 |
| Metadata/thumbnail embedding in audio | Planned M3 (`mutagen`) |
| Subtitle embedding / burn-in | Deferred (needs ffmpeg) |
| Download archive / skip duplicates | Planned M4 |
| Re-download unavailable videos | Planned M4 |
| Auto-translated subtitles | Planned M3 |
| Subtitle format conversion | Planned M3 |
| Remux to MKV | Planned M2 (container preference) |
| Multiple audio stream merge | Deferred |
| Format sorter | Planned M2 |
| Audio codec/quality preference | Planned M2 |
| Custom yt-dlp command templates | Excluded (security; curated options instead) |
| Cookies count + export | Planned M5 |
| yt-dlp auto-update + interval | Planned M1 |
| SponsorBlock | Planned M3 (playback skip); cut/mark M3 optional |
| Clip/split by chapters | Planned M3 |
| Thumbnail save/share | Planned M3 |
| History search/export/import | Already present (search); export/import M2 |
| Incognito | Planned M1 |
| Large-screen support | Planned M5 |
| Predictive back | Implemented M5 |

### YTDLnis
| Feature | Status |
|---|---|
| Share-to-app download card | Already present |
| Quick download mode | Planned M2 |
| Playlist bulk edit (type/quality/path/filename) | Planned M4 |
| `.txt` link-list import | Planned M4 |
| Scheduling by date/time | Planned M2 |
| Queue pause/resume/retry | Already present |
| Observe playlist/channel sources | Planned M5 |
| Duplicate checking | Planned M4 |
| Failed data fetches saved + retry | Planned M2 |
| Cloud upload (Nextcloud/WebDAV) | Implemented M5 (optional) |
| Android 16 live notifications | Planned M5 |
| Cut by timestamps/chapters, merge cuts | Planned M3 |
| Crop video | Planned M3 |
| Split by chapters | Planned M3 |
| SponsorBlock remove/mark as chapters | Planned M3 (skip default; cut/mark optional) |
| Embed subtitles/metadata/chapters/thumbnails | Metadata/thumbnail M3; chapters M3; subtitle embedding deferred |
| Edit title/author before download | Planned M2 (metadata fields) |
| Burn subtitles | Deferred (needs ffmpeg) |
| Lyrics lookup (lrclib) | Implemented M5 (optional) |
| Compatible re-encode mode | Deferred |
| Filename templates + subfolders | Planned M2 |
| Terminal with bash/yt-dlp/FFmpeg | Excluded (security/size) |
| Command templates | Excluded (security) |
| Cookies via built-in browser | Already present |
| YouTube PO tokens (BGUtils/WebView) | Planned M5 |
| NewPipe / cobalt extractor engines | Excluded (extra engines, scope) |
| curl-cffi impersonation | Planned M5 (optional) |
| Custom yt-dlp sources | Planned M1 (channel/source selection) |
| Tasker/automation intents | Implemented M5 (deep links) |
| Material You / dynamic color | Implemented M5 (system accent matching) |
| Customizable bottom navigation | Planned M5 |
| Incognito | Planned M1 |
| Download logs + history layouts | Logs already present; history search/export M2 |
| Backup/restore everything | Planned M1 |
| Files manager / cache cleanup | Planned M5 |

### Grab
| Feature | Status |
|---|---|
| Video, audio, subs modes | Already present (video/audio/subs) |
| Video + separate audio file | Planned M2 |
| Formats and sizes before download | Already present |
| Preview before save | Already present |
| Trim bar with frame preview | Planned M3 (trim; frame-preview refinement) |
| Playlists/profiles picker | Planned M4 |
| Pause/resume, retries | Already present |
| Live speed/ETA/stage | Planned M2 |
| Subtitles saved alone | Already present |
| Subtitles embedded | Deferred |
| Share/clipboard detection | Share already; clipboard banner M2 |
| Quick Settings tile | Implemented M5 |
| Library sort/group, multi-select | Multi-select present; sort/auto-group M4 |
| Per-download details page | Planned M2 |
| Extract audio later from saved video | Planned M3 |
| Self-updating daily | Planned M1 (auto-check interval) |

### Hoard
| Feature | Status |
|---|---|
| Transparent share target | Already present |
| Live notifications with thumbnail/uploader | Planned M5 |
| MediaStore/gallery save | Already present |
| Optional login via cookies | Already present (WebView cookies) |
| Encrypted cookie storage/export | Planned M5 (optional encrypted export) |
| Library grid + player | Already present |
| Clipboard banner | Planned M2 |
| Self-updating engine | Planned M1 |

### GDL-Android / Gabi / godlo
| Feature | Status |
|---|---|
| gallery-dl image engine | Planned M4 |
| Gallery mode + ZIP export | Planned M4 |
| Gallery min-resolution / count cap | Planned M4 |
| Cookie import for gallery sites | Planned M5 |
| Built-in gallery/library | Already present |
| Playlist/channel observation | Planned M5 |
| Library grouping by site/type/playlist | Planned M4 |
| Manga reader / getjmanga | Excluded (different product) |
| NewPipe extractor | Excluded |
| Cobalt API engine | Excluded (stale, needs backend) |
| Background audio playback | Planned M5 |
| Dynamic color / i18n | Planned M5 |

### Kheench
| Feature | Status |
|---|---|
| Media3 Transformer trim/crop/split | Planned M3 |
| WorkManager background downloads | Already present via background_downloader; observers M5 |
| TikTok no-watermark hidden WebView | Planned M5 |
| WhatsApp status/story saver | Excluded (different product) |
| Split into status-length parts | Excluded |
| Drift/Riverpod architecture | Excluded (keep existing architecture) |

### DBase Downloader
| Feature | Status |
|---|---|
| MP3/M4A/MP4/original output | M4A/MP4/original present; audio format choice M2; MP3 deferred |
| Merge best audio | Already present (native muxer) |
| Playlists/albums/channels | Planned M4 |
| Queue persistence | Already present |
| Live speed/ETA/stage | Planned M2 |
| History search/filter/open/share/show-in-folder | Search present; filter/show-in-folder M2 |
| Trim editor | Planned M3 |
| MP3 tag editing | Planned M3 (audio tags) |
| Ringtone setup | Implemented M5 |
| SAF/MediaStore saves | Already present |
| Encrypted cookies import + expiry detection | Expiry M5; encrypted export M5 |
| Engine self-update + diagnostics | Planned M1 |
| In-app app update notifications | Planned M5 |
| Provider QA / supported-site matrix | Planned M1 (diagnostics) |

### Vidra
| Feature | Status |
|---|---|
| OTA yt-dlp/EJS updates | Planned M1 |
| SHA-256 verification | Planned M1 |
| GPG/signature verification | Planned M5 (optional) |
| i18n | Planned M5 |
| Engine diagnostics | Planned M1 |
| Python backend/REST | Excluded (unnecessary) |

---

## Deferred or excluded features (with reasons)

| Feature | Decision | Reason |
|---|---|---|
| Arbitrary yt-dlp command input / terminal | Excluded | Can execute dangerous options; curated settings are safer |
| ffmpeg-dependent MP3 transcode | Deferred | Adds 20–40 MB and licensing complexity; M4A/AAC/Opus cover most needs |
| Burn-in subtitles | Deferred | Requires ffmpeg; subtitle overlay is implemented instead |
| Subtitle embedding into container | Deferred | Media3 support is limited; sidecar + overlay first |
| Multiple audio stream merge | Deferred | Rare need; native muxer currently pairs one audio track |
| Compatible re-encode mode | Deferred | Media3 handles common formats; full re-encode is a later addition |
| NewPipe extractor engine | Excluded | yt-dlp + QuickJS already covers target sites |
| Cobalt API engine | Excluded | Public API is not intended for third-party use and is stale |
| Manga reader / getjmanga | Excluded | Different product category |
| WhatsApp status/story saver | Excluded | Different product category |
| QR code scanning | Excluded | Low value versus share sheet/clipboard |
| Cast/Chromecast | Deferred | Possible later playback addition |
| Desktop/iOS clients | Excluded | Android-first product |

---

## What is explicitly covered by the milestones

- Engine freshness and rollback (M1)
- Backup/restore and incognito (M1)
- Quick presets, options, templates, site rules, clipboard, Wi-Fi, scheduling (M2)
- SponsorBlock, chapters, trim/crop/split, subtitle overlay, metadata tags (M3)
- Playlists, galleries, archive/hash dedupe, `.txt` import (M4)
- Cookies, observers, live notifications, QS tile, i18n, dynamic color, app update (M5)



- [x] Add gallery minimum resolution and image count cap.



