"""On-device media extraction and downloading through yt-dlp.

yt-dlp exposes every format a site offers. Most high quality streams are
video-only; this module pairs them with the best compatible audio stream and
merges the two with Android's native MediaMuxer, so no external ffmpeg binary
is required.
"""

import base64
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from html import unescape
from urllib.parse import parse_qs, quote, urljoin, urlparse

_ENGINE_FOLDER = "linky_engines"
_ENGINE_POINTER = "active_engine.json"
_ENGINE_PACKAGES = ("yt_dlp", "yt_dlp_ejs")


def _app_files_dir():
    override = os.environ.get("LINKY_FILES_DIR")
    if override:
        return override
    try:
        from java import jclass

        context = jclass("com.chaquo.python.android.AndroidPlatform").getApplication()
        return context.getFilesDir().getAbsolutePath()
    except Exception:
        return tempfile.gettempdir()


def _engine_root():
    override = os.environ.get("LINKY_ENGINE_ROOT")
    if override:
        return override
    return os.path.join(_app_files_dir(), _ENGINE_FOLDER)


def _read_engine_pointer(root=None):
    root = root or _engine_root()
    path = os.path.join(root, _ENGINE_POINTER)
    if not os.path.isfile(path):
        return None
    try:
        with open(path, "r", encoding="utf-8") as handle:
            data = json.load(handle)
        return data if isinstance(data, dict) else None
    except Exception:
        return None


def _write_engine_pointer(pointer, root=None):
    root = root or _engine_root()
    os.makedirs(root, exist_ok=True)
    path = os.path.join(root, _ENGINE_POINTER)
    temporary = path + ".tmp"
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump(pointer, handle)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temporary, path)


def _activate_engine():
    pointer = _read_engine_pointer()
    if not pointer:
        return None
    activated = dict(pointer)
    paths = []
    for key in _ENGINE_PACKAGES:
        value = pointer.get(key)
        if not isinstance(value, str) or not value:
            continue
        full = value if os.path.isabs(value) else os.path.join(_engine_root(), value)
        if os.path.isdir(full):
            paths.append(full)
    for path in reversed(paths):
        if path in sys.path:
            sys.path.remove(path)
        sys.path.insert(0, path)
    if paths:
        for name in list(sys.modules):
            if name == "yt_dlp" or name.startswith("yt_dlp."):
                sys.modules.pop(name, None)
            elif name == "yt_dlp_ejs" or name.startswith("yt_dlp_ejs."):
                sys.modules.pop(name, None)
    return activated if paths else None


_ACTIVE_ENGINE = _activate_engine()

from yt_dlp import YoutubeDL

_DIRECT_EXTENSIONS = {
    "mp4",
    "m4v",
    "webm",
    "mkv",
    "mov",
    "3gp",
    "flv",
    "mp3",
    "m4a",
    "aac",
    "ogg",
    "oga",
    "opus",
    "wav",
    "flac",
}

# Formats that need a manifest downloader. Linky has native HLS/DASH
# downloaders, so these are surfaced instead of being discarded.
_MANIFEST_EXTENSIONS = {"m3u8", "m3u", "mpd"}
_MANIFEST_PROTOCOLS = {
    "m3u8",
    "m3u8_native",
    "dash",
    "http_dash_segments",
    "m3u8+http_dash_segments",
}

# Android can play these in ExoPlayer and MediaMuxer can write the container
# without re-encoding. Anything else (HLS/DASH manifests, DRM) is skipped.
_IMAGE_EXTENSIONS = {"jpg", "jpeg", "png", "webp", "gif", "avif", "heic", "heif"}

_MP4_VIDEO_CODECS = ("avc1", "h264", "hev1", "hvc1")
_WEBM_VIDEO_CODECS = ("vp9", "vp09", "vp8")
_MP4_AUDIO_CODECS = ("mp4a", "aac")
_WEBM_AUDIO_CODECS = ("opus", "vorbis")


def _mime_for(kind, extension):
    extension = (extension or "").lower()
    if kind == "video":
        return {
            "webm": "video/webm",
            "mov": "video/quicktime",
            "mkv": "video/x-matroska",
            "3gp": "video/3gpp",
        }.get(extension, "video/mp4")
    return {
        "m4a": "audio/mp4",
        "aac": "audio/aac",
        "ogg": "audio/ogg",
        "oga": "audio/ogg",
        "opus": "audio/ogg",
        "webm": "audio/webm",
        "wav": "audio/wav",
        "flac": "audio/flac",
    }.get(extension, "audio/mpeg")


def _is_direct_format(fmt):
    extension = str(fmt.get("ext") or "").lower()
    protocol = str(fmt.get("protocol") or "").lower()
    if extension not in _DIRECT_EXTENSIONS:
        return False
    if not protocol:
        return True
    return protocol in ("http", "https")


def _is_manifest_format(fmt):
    extension = str(fmt.get("ext") or "").lower()
    protocol = str(fmt.get("protocol") or "").lower()
    return extension in _MANIFEST_EXTENSIONS or protocol in _MANIFEST_PROTOCOLS


def _manifest_url(fmt, kind):
    extension = str(fmt.get("ext") or "").lower()
    protocol = str(fmt.get("protocol") or "").lower()
    if extension in ("m3u8", "m3u") or protocol.startswith("m3u8"):
        if kind == "audio":
            # Audio renditions are their own media playlists.
            return fmt.get("url") or fmt.get("manifest_url")
        # Video: prefer the master playlist so the downloader can attach a
        # separate audio rendition and select the requested height.
        return fmt.get("manifest_url") or fmt.get("url")
    # DASH: representations share one MPD; the downloader selects by format id.
    return fmt.get("manifest_url") or fmt.get("url")


def _manifest_mime(fmt):
    extension = str(fmt.get("ext") or "").lower()
    protocol = str(fmt.get("protocol") or "").lower()
    if extension in ("m3u8", "m3u") or protocol.startswith("m3u8"):
        return "application/vnd.apple.mpegurl"
    return "application/dash+xml"


def _quality_height(fmt):
    height = _height_for(fmt)
    if height is not None:
        return height
    note = str(fmt.get("format_note") or fmt.get("resolution") or "")
    match = re.search(r"(\d{3,4})[pP]", note)
    return int(match.group(1)) if match else None


def _js_runtime_options():
    """Locate a JavaScript runtime so yt-dlp can solve YouTube challenges.

    QuickJS is bundled as ``libqjs.so`` in Android's native library directory
    because Android 10+ forbids executing binaries extracted into app data.
    """
    candidates = []
    for env_name in ("LINKY_QJS", "LINKY_JS_RUNTIME"):
        value = os.environ.get(env_name)
        if value:
            candidates.append(value)
    candidates.extend(
        [
            shutil.which("qjs"),
            shutil.which("quickjs"),
            "/system/bin/qjs",
        ]
    )
    try:
        from java import jclass

        context = jclass("com.chaquo.python.android.AndroidPlatform").getApplication()
        native_dir = context.getApplicationInfo().nativeLibraryDir
        candidates.extend(
            [
                os.path.join(native_dir, "libqjs.so"),
                os.path.join(native_dir, "qjs"),
            ]
        )
    except Exception:
        pass
    for path in candidates:
        if path and os.path.isfile(path) and os.access(path, os.X_OK):
            return {"quickjs": {"path": path}}
        if path and os.path.isfile(path):
            return {"quickjs": {"path": path}}
    return None


def _cache_dir():
    try:
        path = os.path.join(tempfile.gettempdir(), "linky-ytdlp-cache")
        os.makedirs(path, exist_ok=True)
        return path
    except Exception:
        return None


def _runtime_version(path):
    if not path:
        return None
    try:
        result = subprocess.run(
            [path, "--version"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        text = (result.stdout or result.stderr or "").strip()
        return text[:120] if text else None
    except Exception:
        return None


def engine_info():
    info = {
        "yt_dlp": None,
        "yt_dlp_ejs": None,
        "qjs": None,
        "qjs_path": None,
        "active": "bundled",
        "channel": "stable",
        "pending_restart": False,
    }
    try:
        import yt_dlp.version

        info["yt_dlp"] = yt_dlp.version.__version__
    except Exception:
        pass
    try:
        import yt_dlp_ejs

        version = getattr(yt_dlp_ejs, "version", None)
        info["yt_dlp_ejs"] = str(version) if version is not None else "bundled"
    except Exception:
        info["yt_dlp_ejs"] = "bundled"
    runtimes = _js_runtime_options()
    if runtimes and "quickjs" in runtimes:
        path = runtimes["quickjs"].get("path")
        info["qjs_path"] = path
        info["qjs"] = _runtime_version(path)
    pointer = _read_engine_pointer()
    if pointer:
        if _ACTIVE_ENGINE:
            info["active"] = "downloaded"
        info["channel"] = pointer.get("channel") or "stable"
        info["updated_at"] = pointer.get("updated_at")
        info["pending_restart"] = (
            pointer.get("yt_dlp_version") != info.get("yt_dlp")
            or not _ACTIVE_ENGINE
        )
    return json.dumps(info)


def _engine_failures_path():
    return os.path.join(_engine_root(), "engine_failures.json")


def _reset_engine_failures():
    try:
        os.remove(_engine_failures_path())
    except OSError:
        pass


def _record_engine_failure():
    if not _ACTIVE_ENGINE:
        return False
    count = 0
    try:
        with open(_engine_failures_path(), "r", encoding="utf-8") as handle:
            count = int(json.load(handle).get("count") or 0)
    except Exception:
        count = 0
    count += 1
    if count >= 3:
        rollback_engine()
        _reset_engine_failures()
        print("linky-ytdlp: rolled back after repeated failures", flush=True)
        return True
    try:
        with open(_engine_failures_path(), "w", encoding="utf-8") as handle:
            json.dump({"count": count}, handle)
    except Exception:
        pass
    return False


def latest_engine_version(channel="stable"):
    channel = "nightly" if str(channel).lower() == "nightly" else "stable"
    data = _pypi_json("yt-dlp")
    return json.dumps(
        {
            "yt_dlp": _pick_release(data, channel),
            "channel": channel,
        }
    )


def _pypi_json(package):
    url = f"https://pypi.org/pypi/{package}/json"
    request = urllib.request.Request(
        url,
        headers={"User-Agent": "Linky Android"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.loads(response.read().decode("utf-8", "ignore"))


def _version_key(value):
    parts = []
    for part in re.split(r"[.\-+]", str(value)):
        if part.isdigit():
            parts.append((0, int(part)))
        elif part:
            parts.append((1, part.lower()))
    return tuple(parts)


def _pick_release(data, channel):
    releases = data.get("releases") or {}
    versions = [version for version, files in releases.items() if files]
    if channel == "nightly":
        candidates = versions
    else:
        candidates = [
            version
            for version in versions
            if re.fullmatch(r"\d{4}\.\d{1,2}\.\d{1,2}", version)
        ]
        if not candidates:
            candidates = versions
    if not candidates:
        raise ValueError("The package index returned no releases.")
    return max(candidates, key=_version_key)


def _wheel_for(data, version):
    files = (data.get("releases") or {}).get(version) or []
    wheels = [
        entry
        for entry in files
        if entry.get("packagetype") == "bdist_wheel"
        and not entry.get("yanked")
        and isinstance(entry.get("url"), str)
    ]
    wheels.sort(
        key=lambda entry: (
            not entry.get("filename", "").endswith("py3-none-any.whl"),
            entry.get("filename", ""),
        )
    )
    if not wheels:
        raise ValueError(f"No wheel is available for {version}.")
    wheel = wheels[0]
    if urlparse(wheel["url"]).scheme != "https":
        raise ValueError("The package URL is not HTTPS.")
    return wheel


def _download_verified(entry, destination):
    expected = (entry.get("digests") or {}).get("sha256")
    request = urllib.request.Request(
        entry["url"],
        headers={"User-Agent": "Linky Android"},
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        data = response.read()
    if len(data) > 40 * 1024 * 1024:
        raise ValueError("The engine package is unexpectedly large.")
    if expected and hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("The engine package failed its SHA-256 check.")
    with open(destination, "wb") as handle:
        handle.write(data)


def _safe_extract(wheel, target):
    os.makedirs(target, exist_ok=True)
    with zipfile.ZipFile(wheel) as archive:
        for name in archive.namelist():
            parts = name.replace("\\", "/").split("/")
            if name.startswith("/") or ".." in parts:
                raise ValueError("The engine package contains an unsafe path.")
        archive.extractall(target)


def _required_ejs_version(wheel):
    try:
        with zipfile.ZipFile(wheel) as archive:
            for name in archive.namelist():
                if not name.endswith(".dist-info/METADATA"):
                    continue
                text = archive.read(name).decode("utf-8", "ignore")
                match = re.search(
                    r"Requires-Dist:\s*yt-dlp-ejs\s*==\s*([^\s;]+)",
                    text,
                    re.I,
                )
                return match.group(1) if match else None
    except Exception:
        pass
    return None


def update_engine(channel="stable"):
    channel = "nightly" if str(channel).lower() == "nightly" else "stable"
    root = _engine_root()
    os.makedirs(root, exist_ok=True)
    work = tempfile.mkdtemp(prefix="linky-engine-", dir=root)
    try:
        yt_data = _pypi_json("yt-dlp")
        yt_version = _pick_release(yt_data, channel)
        yt_wheel = _wheel_for(yt_data, yt_version)
        yt_path = os.path.join(work, "yt-dlp.whl")
        _download_verified(yt_wheel, yt_path)

        ejs_data = _pypi_json("yt-dlp-ejs")
        required = _required_ejs_version(yt_path)
        if required and required in (ejs_data.get("releases") or {}):
            ejs_version = required
        else:
            ejs_version = _pick_release(ejs_data, "stable")
        ejs_wheel = _wheel_for(ejs_data, ejs_version)
        ejs_path = os.path.join(work, "yt-dlp-ejs.whl")
        _download_verified(ejs_wheel, ejs_path)

        yt_target = os.path.join(root, "yt-dlp", yt_version)
        ejs_target = os.path.join(root, "yt-dlp-ejs", ejs_version)
        shutil.rmtree(yt_target, ignore_errors=True)
        shutil.rmtree(ejs_target, ignore_errors=True)
        _safe_extract(yt_path, yt_target)
        _safe_extract(ejs_path, ejs_target)

        previous = _read_engine_pointer(root)
        pointer = {
            "version": 1,
            "channel": channel,
            "yt_dlp": yt_target,
            "yt_dlp_ejs": ejs_target,
            "yt_dlp_version": yt_version,
            "yt_dlp_ejs_version": ejs_version,
            "updated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        }
        if previous:
            pointer["previous"] = previous
        _write_engine_pointer(pointer, root)
        _reset_engine_failures()
        return json.dumps(
            {
                "updated": True,
                "yt_dlp": yt_version,
                "yt_dlp_ejs": ejs_version,
                "channel": channel,
                "needs_restart": True,
            }
        )
    finally:
        shutil.rmtree(work, ignore_errors=True)


def rollback_engine():
    root = _engine_root()
    _reset_engine_failures()
    pointer = _read_engine_pointer(root)
    if not pointer:
        return json.dumps({"rolled_back": False, "reason": "No downloaded engine."})
    previous = pointer.get("previous")
    if isinstance(previous, dict) and previous.get("yt_dlp"):
        _write_engine_pointer(previous, root)
        return json.dumps(
            {
                "rolled_back": True,
                "yt_dlp": previous.get("yt_dlp_version"),
                "yt_dlp_ejs": previous.get("yt_dlp_ejs_version"),
                "needs_restart": True,
            }
        )
    path = os.path.join(root, _ENGINE_POINTER)
    if os.path.isfile(path):
        os.remove(path)
    return json.dumps(
        {"rolled_back": True, "yt_dlp": "bundled", "needs_restart": True}
    )


def _headers_for(fmt, info):
    raw_headers = fmt.get("http_headers") or info.get("http_headers") or {}
    return {
        str(key): str(value)
        for key, value in raw_headers.items()
        if str(key).lower()
        in {"user-agent", "referer", "origin", "accept", "accept-language"}
    }


def _audio_headers(info):
    return _headers_for(info, info)


def _height_for(fmt):
    height = fmt.get("height")
    if isinstance(height, (int, float)) and height > 0:
        return int(height)
    note = str(fmt.get("format_note") or "")
    match = re.search(r"(\d{3,4})p", note)
    if match:
        return int(match.group(1))
    return None


def _codec_name(fmt, field):
    value = str(fmt.get(field) or "none").lower()
    if value == "none":
        return ""
    return value.split(".")[0]


def _is_combined(fmt):
    return _codec_name(fmt, "vcodec") and _codec_name(fmt, "acodec")


def _has_av_stream(info):
    if _codec_name(info, "vcodec") or _codec_name(info, "acodec"):
        return True
    for fmt in info.get("formats") or []:
        if _codec_name(fmt, "vcodec") or _codec_name(fmt, "acodec"):
            return True
    return False


def _mux_container(video_codec, audio_codec):
    if video_codec in _MP4_VIDEO_CODECS and audio_codec in _MP4_AUDIO_CODECS:
        return "mp4"
    if video_codec in _WEBM_VIDEO_CODECS and audio_codec in _WEBM_AUDIO_CODECS:
        return "webm"
    return None


def _video_rank(fmt):
    codec = _codec_name(fmt, "vcodec")
    if codec in _MP4_VIDEO_CODECS:
        codec_rank = 3
    elif codec in _WEBM_VIDEO_CODECS:
        codec_rank = 2
    else:
        codec_rank = 1
    return (
        codec_rank,
        1 if _is_combined(fmt) else 0,
        float(fmt.get("tbr") or fmt.get("vbr") or 0),
    )


def _audio_rank(fmt, preferred_ext):
    extension = str(fmt.get("ext") or "").lower()
    codec = _codec_name(fmt, "acodec")
    preferred = 1 if extension == preferred_ext else 0
    if preferred_ext == "m4a":
        compatible = 1 if codec in _MP4_AUDIO_CODECS else 0
    else:
        compatible = 1 if codec in _WEBM_AUDIO_CODECS else 0
    return (
        preferred,
        compatible,
        float(fmt.get("abr") or fmt.get("tbr") or 0),
    )


def _best_audio(audio_formats, preferred_ext):
    if not audio_formats:
        return None
    return max(audio_formats, key=lambda fmt: _audio_rank(fmt, preferred_ext))


def _size_of(fmt):
    size = fmt.get("filesize") or fmt.get("filesize_approx")
    if isinstance(size, (int, float)) and size > 0:
        return int(size)
    return None


def _chapters_for(info):
    chapters = []
    for entry in info.get("chapters") or []:
        if not isinstance(entry, dict):
            continue
        start = entry.get("start_time")
        end = entry.get("end_time")
        if not isinstance(start, (int, float)) or start < 0:
            continue
        chapter = {
            "title": str(entry.get("title") or "Chapter")[:200],
            "start": int(start),
        }
        if isinstance(end, (int, float)) and end > start:
            chapter["end"] = int(end)
        chapters.append(chapter)
    return chapters[:200]


def _probe_size_url(url, headers):
    if not isinstance(url, str) or urlparse(url).scheme not in ("http", "https"):
        return None
    request = urllib.request.Request(url, method="HEAD", headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            length = response.headers.get("Content-Length")
            if length and length.isdigit() and int(length) > 0:
                return int(length)
    except Exception:
        pass
    return None


def _probe_size(fmt, info):
    return _probe_size_url(fmt.get("url"), _headers_for(fmt, info))


def _dimensions_from_url(url):
    if not isinstance(url, str):
        return None, None
    match = re.search(r"/(\d{2,5})x(\d{2,5})/", url)
    if match:
        return int(match.group(1)), int(match.group(2))
    return None, None


def _encoded_height(url):
    if not isinstance(url, str):
        return None
    token = parse_qs(urlparse(url).query).get("efg", [None])[0]
    if not token:
        return None
    try:
        padded = token + "=" * (-len(token) % 4)
        payload = json.loads(base64.urlsafe_b64decode(padded))
        tag = str(payload.get("vencode_tag") or "")
    except Exception:
        return None
    match = re.search(r"C3\.(\d{3,4})", tag)
    return int(match.group(1)) if match else None


_X_HOSTS = ("x.com", "twitter.com", "mobile.twitter.com", "mobile.x.com")
_INSTAGRAM_HOSTS = ("instagram.com", "www.instagram.com")
_GALLERY_HOSTS = (
    "instagram.com",
    "pinterest.",
    "tumblr.com",
    "pixiv.net",
    "flickr.com",
    "deviantart.com",
    "artstation.com",
    "imgur.com",
    "threads.net",
    "bsky.app",
)

_last_extract_error = ""

_IMAGE_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
        "(KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36"
    ),
    "Accept": (
        "text/html,application/xhtml+xml,application/xml;q=0.9,"
        "image/avif,image/webp,*/*;q=0.8"
    ),
    "Accept-Language": "en-US,en;q=0.9",
}


_FACEBOOK_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
        "(KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36"
    ),
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "en-US,en;q=0.9",
    "Referer": "https://www.facebook.com/",
}

_FACEBOOK_CRAWLER_HEADERS = {
    "User-Agent": "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)",
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "en-US,en;q=0.9",
}

_REDDIT_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 "
        "(KHTML, like Gecko) Chrome/149.0.0.0 Mobile Safari/537.36"
    ),
    "Accept": "*/*",
}

_REDDIT_POST_HOSTS = (
    "reddit.com",
    "www.reddit.com",
    "old.reddit.com",
    "m.reddit.com",
    "np.reddit.com",
)


def _reddit_video_id(raw_url):
    parsed = urlparse(raw_url)
    if (parsed.hostname or "").lower() != "v.redd.it":
        return None
    part = parsed.path.strip("/").split("/")[0]
    return part if re.fullmatch(r"[A-Za-z0-9]+", part) else None


def _fetch_bytes(url, headers, timeout=20):
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read()


def _fetch_with_final_url(url, headers, timeout=20):
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read(), response.geturl()


def _reddit_dash_items(raw_url):
    video_id = _reddit_video_id(raw_url)
    if not video_id:
        return []
    mpd_url = f"https://v.redd.it/{video_id}/DASHPlaylist.mpd"
    try:
        root = ET.fromstring(_fetch_bytes(mpd_url, _REDDIT_HEADERS))
    except Exception:
        return []

    videos = {}
    audios = []
    for adaptation in root.iter():
        if not adaptation.tag.endswith("AdaptationSet"):
            continue
        content_type = (adaptation.get("contentType") or "").lower()
        mime_type = (adaptation.get("mimeType") or "").lower()
        is_video = content_type == "video" or mime_type.startswith("video/")
        is_audio = content_type == "audio" or mime_type.startswith("audio/")
        for representation in adaptation:
            if not representation.tag.endswith("Representation"):
                continue
            base = next(
                (child for child in representation if child.tag.endswith("BaseURL")),
                None,
            )
            if base is None or not base.text:
                continue
            url = urljoin(mpd_url, base.text.strip())
            bandwidth = int(representation.get("bandwidth") or 0)
            if is_audio:
                audios.append((bandwidth, url))
            elif is_video:
                width = int(representation.get("width") or 0)
                height = int(representation.get("height") or 0)
                current = videos.get(height)
                if current is None or bandwidth > current[0]:
                    videos[height] = (bandwidth, url, width, height)

    if not videos:
        return []

    audio_url = None
    audio_size = None
    if audios:
        audios.sort(reverse=True)
        audio_url = audios[0][1]
        audio_size = _probe_size_url(audio_url, _REDDIT_HEADERS)

    title = f"Reddit video {video_id}"
    items = []
    for height in sorted(videos, reverse=True):
        _, video_url, width, height = videos[height]
        video_size = _probe_size_url(video_url, _REDDIT_HEADERS)
        size = (
            video_size + audio_size
            if video_size is not None and audio_size is not None
            else video_size
        )
        label = f"{height}p" if height else "Original"
        item = {
            "url": video_url,
            "type": "video",
            "title": f"{title} · {label}"[:300],
            "group_title": title,
            "quality_label": label,
            "mime_type": "video/mp4",
            "thumbnail": None,
            "source_page": raw_url,
            "size": size,
            "width": width or None,
            "height": height or None,
            "duration": None,
            "uploader": None,
            "format_id": f"direct-{height or 'original'}",
            "found_in": "Reddit DASH",
            "request_headers": dict(_REDDIT_HEADERS),
            "requires_extractor": True,
            "is_downloadable": True,
        }
        if audio_url:
            item["audio_format_id"] = "direct-audio"
            item["audio_url"] = audio_url
            item["audio_mime_type"] = "audio/mp4"
        items.append(item)
    return items


def _reddit_json_url(raw_url):
    parsed = urlparse(raw_url)
    path = parsed.path.rstrip("/")
    if path.startswith("/gallery/"):
        gallery_id = path.split("/")[-1]
        return f"https://www.reddit.com/comments/{gallery_id}.json?raw_json=1"
    if path.endswith(".json"):
        path = path[:-5]
    url = f"https://www.reddit.com{path}.json?raw_json=1"
    if parsed.query:
        url += f"&{parsed.query}"
    return url


def _cookie_header_for(cookie_text, host):
    if not cookie_text:
        return None
    pairs = []
    for line in cookie_text.splitlines():
        if not line:
            continue
        if line.startswith("#HttpOnly_"):
            line = line[len("#HttpOnly_") :]
        elif line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 7:
            continue
        domain = parts[0].lstrip(".").lower()
        if not (host == domain or host.endswith("." + domain)):
            continue
        pairs.append(f"{parts[5]}={parts[6]}")
    return "; ".join(pairs) if pairs else None


def _reddit_post_id(raw_url):
    match = re.search(
        r"/(?:comments|gallery)/([A-Za-z0-9]+)",
        urlparse(raw_url).path,
    )
    return match.group(1) if match else None


def _reddit_resolve_post(post):
    if not isinstance(post, dict):
        return None
    crossposts = post.get("crosspost_parent_list") or []
    if crossposts and not post.get("is_gallery"):
        parent = crossposts[0]
        if isinstance(parent, dict):
            return parent
    return post


def _reddit_resolve_url(raw_url):
    if _reddit_post_id(raw_url):
        return raw_url
    separator = "&" if "?" in raw_url else "?"
    candidates = [
        raw_url,
        f"{raw_url}{separator}json=1",
        f"{raw_url}{separator}raw_json=1",
    ]
    for candidate in candidates:
        for method in ("HEAD", "GET"):
            try:
                request = urllib.request.Request(
                    candidate, headers=_REDDIT_HEADERS, method=method
                )
                with urllib.request.urlopen(request, timeout=15) as response:
                    final_url = response.geturl()
                    if _reddit_post_id(final_url):
                        return final_url
            except Exception as error:
                final_url = ""
                geturl = getattr(error, "geturl", None)
                if callable(geturl):
                    try:
                        final_url = geturl() or ""
                    except Exception:
                        final_url = ""
                if _reddit_post_id(final_url):
                    return final_url
                response_headers = getattr(error, "headers", None)
                location = (
                    response_headers.get("Location")
                    if response_headers is not None
                    else None
                )
                if location:
                    location_url = urljoin(candidate, location)
                    if _reddit_post_id(location_url):
                        return location_url
    return None


def _reddit_post_data(raw_url, cookie_text="", forced_post_id=""):
    headers = dict(_REDDIT_HEADERS)
    headers["Accept"] = "application/json"
    cookie = _cookie_header_for(cookie_text, "reddit.com")
    if cookie:
        headers["Cookie"] = cookie
    post_id = forced_post_id or _reddit_post_id(raw_url)
    resolved_url = raw_url
    if not post_id:
        resolved = _reddit_resolve_url(raw_url)
        if resolved:
            resolved_url = resolved
            post_id = _reddit_post_id(resolved)

    if post_id:
        try:
            raw = _fetch_bytes(_reddit_json_url(resolved_url), headers)
            data = json.loads(raw.decode("utf-8", "ignore"))
            if isinstance(data, list):
                data = data[0] if data else {}
            if isinstance(data, dict):
                children = (data.get("data") or {}).get("children") or []
                if children and isinstance(children[0], dict):
                    post = _reddit_resolve_post(children[0].get("data"))
                    if post:
                        return post
        except Exception:
            pass

    if not post_id:
        return None
    try:
        archive_url = (
            "https://arctic-shift.photon-reddit.com/api/posts/ids"
            f"?ids={post_id}"
        )
        archive_headers = {
            "User-Agent": _REDDIT_HEADERS["User-Agent"],
            "Accept": "application/json",
        }
        raw = _fetch_bytes(archive_url, archive_headers)
        data = json.loads(raw.decode("utf-8", "ignore"))
        posts = data.get("data") if isinstance(data, dict) else data
        if isinstance(posts, list) and posts:
            return _reddit_resolve_post(posts[0])
    except Exception:
        pass
    return None


def _reddit_direct_url(url):
    parsed = urlparse(url)
    host = (parsed.hostname or "").lower()
    if host in ("preview.redd.it", "external-preview.redd.it"):
        name = parsed.path.strip("/").split("/")[-1]
        if name:
            return f"https://i.redd.it/{name}"
    return url


def _reddit_media_item(
    source_page,
    url,
    kind,
    title,
    label,
    index,
    uploader,
    media_id,
    width=None,
    height=None,
):
    if not isinstance(url, str) or not url.startswith(("http://", "https://")):
        return None
    headers = dict(_REDDIT_HEADERS)
    headers["Referer"] = "https://www.reddit.com/"
    is_video = kind == "video"
    return {
        "url": url,
        "type": kind,
        "title": f"{title} · {label}"[:300],
        "group_title": title,
        "quality_label": "Video" if is_video else "Image",
        "mime_type": "video/mp4" if is_video else _image_mime(url),
        "thumbnail": None,
        "source_page": source_page,
        "size": None,
        "width": width,
        "height": height,
        "duration": None,
        "uploader": uploader,
        "format_id": f"reddit-{media_id or index}",
        "found_in": "Reddit gallery",
        "request_headers": headers,
        "requires_extractor": False,
        "is_downloadable": True,
    }


def _reddit_json_items(raw_url, cookie_text="", forced_post_id=""):
    try:
        post = _reddit_post_data(raw_url, cookie_text, forced_post_id)
    except Exception:
        return []
    if not post:
        return []
    title = re.sub(r"\s+", " ", str(post.get("title") or "")).strip()[:160]
    if not title:
        title = "Reddit post"
    uploader = post.get("author")
    permalink = post.get("permalink")
    source_page = (
        f"https://www.reddit.com{permalink}"
        if isinstance(permalink, str) and permalink.startswith("/")
        else raw_url
    )
    gallery_data = post.get("gallery_data")
    gallery = (
        gallery_data.get("items") or []
        if isinstance(gallery_data, dict)
        else []
    )
    metadata = post.get("media_metadata")
    if not isinstance(metadata, dict):
        metadata = {}
    items = []
    index = 0
    for entry in gallery:
        if not isinstance(entry, dict):
            continue
        media_id = str(entry.get("media_id") or "")
        meta = metadata.get(media_id)
        if not isinstance(meta, dict):
            continue
        if str(meta.get("status") or "valid") != "valid":
            continue
        sizes = meta.get("s")
        if not isinstance(sizes, dict):
            sizes = {}
        caption = re.sub(
            r"\s+", " ", str(entry.get("caption") or "")
        ).strip()[:80]
        label = caption or f"Item {index + 1}"
        width = sizes.get("x")
        height = sizes.get("y")
        mp4_url = sizes.get("mp4")
        gif_url = sizes.get("gif")
        image_url = sizes.get("u")
        media_kind = str(meta.get("e") or "")
        media_mime = str(meta.get("m") or "")
        animated = media_kind == "AnimatedImage" or media_mime == "image/gif"
        chosen_url = None
        chosen_kind = "image"
        if animated:
            if isinstance(gif_url, str) and gif_url:
                chosen_url = _reddit_direct_url(unescape(gif_url))
            elif isinstance(mp4_url, str) and mp4_url:
                candidate = unescape(mp4_url)
                if "preview.redd.it" not in candidate:
                    chosen_url = candidate
                    chosen_kind = "video"
        elif (
            isinstance(mp4_url, str)
            and mp4_url
            and (
                media_kind == "RedditVideo"
                or media_mime.startswith("video/")
                or "v.redd.it" in mp4_url
            )
        ):
            chosen_url = unescape(mp4_url)
            chosen_kind = "video"
        elif isinstance(image_url, str) and image_url:
            chosen_url = _reddit_direct_url(unescape(image_url))
        elif isinstance(gif_url, str) and gif_url:
            chosen_url = _reddit_direct_url(unescape(gif_url))
        elif (
            isinstance(mp4_url, str)
            and mp4_url
            and "preview.redd.it" not in mp4_url
        ):
            chosen_url = unescape(mp4_url)
            chosen_kind = "video"
        if chosen_url:
            index += 1
            item = _reddit_media_item(
                source_page,
                chosen_url,
                chosen_kind,
                title,
                label,
                index,
                uploader,
                media_id,
                width,
                height,
            )
            if item:
                items.append(item)
    if items:
        return items

    destination = post.get("url_overridden_by_dest") or post.get("url")
    hint = str(post.get("post_hint") or "")
    if isinstance(destination, str) and destination:
        path = urlparse(destination).path.lower()
        if hint == "image" or re.search(
            r"\.(jpe?g|png|gif|webp|avif)$", path
        ):
            item = _reddit_media_item(
                source_page,
                destination,
                "image",
                title,
                "Image",
                1,
                uploader,
                post.get("id"),
            )
            if item:
                items.append(item)

    if not items:
        secure_media = post.get("secure_media")
        media = post.get("media")
        reddit_video = None
        if isinstance(secure_media, dict):
            reddit_video = secure_media.get("reddit_video")
        if not isinstance(reddit_video, dict) and isinstance(media, dict):
            reddit_video = media.get("reddit_video")
        if isinstance(reddit_video, dict):
            fallback = reddit_video.get("fallback_url")
            hls = reddit_video.get("hls_url")
            if isinstance(fallback, str) and fallback:
                dash_items = _reddit_dash_items(fallback)
                if dash_items:
                    items.extend(dash_items)
            if not items and isinstance(hls, str) and hls:
                item = _reddit_media_item(
                    source_page,
                    hls,
                    "video",
                    title,
                    "Video",
                    1,
                    uploader,
                    post.get("id"),
                    reddit_video.get("width"),
                    reddit_video.get("height"),
                )
                if item:
                    item["mime_type"] = "application/vnd.apple.mpegurl"
                    items.append(item)
    return items


def _extract_items(info, raw_url):
    title = str(info.get("title") or "Video")[:280]
    thumbnail = info.get("thumbnail")
    source_page = str(info.get("webpage_url") or raw_url)
    duration = info.get("duration")
    uploader = info.get("uploader") or info.get("channel")
    chapters = _chapters_for(info)
    video_formats = []
    audio_formats = []

    for fmt in info.get("formats") or []:
        if fmt.get("has_drm"):
            continue
        media_url = fmt.get("url") or fmt.get("manifest_url")
        if not isinstance(media_url, str):
            continue
        if urlparse(media_url).scheme not in ("http", "https"):
            continue
        if not _is_direct_format(fmt) and not _is_manifest_format(fmt):
            continue
        if _codec_name(fmt, "vcodec"):
            video_formats.append(fmt)
        elif _codec_name(fmt, "acodec"):
            audio_formats.append(fmt)

    results = []
    best_by_height = {}
    for fmt in video_formats:
        height = _quality_height(fmt)
        current = best_by_height.get(height)
        if current is None or _video_rank(fmt) > _video_rank(current):
            best_by_height[height] = fmt

    ordered_heights = sorted(
        best_by_height,
        key=lambda height: (height is not None, height or 0),
        reverse=True,
    )
    for height in ordered_heights:
        fmt = best_by_height[height]
        manifest = _is_manifest_format(fmt)
        combined = _is_combined(fmt)
        extension = str(fmt.get("ext") or "mp4").lower()
        media_url = fmt.get("url")
        if manifest:
            kind = "video"
            audio = None
            size = None
            mime_type = _manifest_mime(fmt)
            requires_extractor = False
            media_url = _manifest_url(fmt, "video")
            found_in = (
                "yt-dlp HLS"
                if mime_type.startswith("application/vnd.apple")
                else "yt-dlp DASH"
            )
        elif combined:
            kind = "video"
            audio = None
            size = _size_of(fmt)
            mime_type = fmt.get("mime_type") or _mime_for(kind, extension)
            requires_extractor = False
            found_in = "yt-dlp on device"
        else:
            video_codec = _codec_name(fmt, "vcodec")
            preferred_audio = (
                "webm" if video_codec in _WEBM_VIDEO_CODECS else "m4a"
            )
            direct_audio = [
                entry for entry in audio_formats if _is_direct_format(entry)
            ]
            audio = _best_audio(direct_audio, preferred_audio)
            if audio is None:
                continue
            output_extension = _mux_container(
                video_codec, _codec_name(audio, "acodec")
            )
            if output_extension is None:
                continue
            mime_type = _mime_for("video", output_extension)
            video_size = _size_of(fmt)
            audio_size = _size_of(audio)
            size = (
                video_size + audio_size
                if video_size is not None and audio_size is not None
                else None
            )
            requires_extractor = True
            found_in = "yt-dlp on device"

        label = (
            f"{height}p"
            if height
            else str(fmt.get("format_note") or "Original").strip() or "Original"
        )
        item = {
            "url": media_url,
            "type": "video",
            "title": f"{title} · {label}"[:300],
            "group_title": title,
            "quality_label": label,
            "mime_type": mime_type,
            "thumbnail": thumbnail,
            "source_page": source_page,
            "size": size,
            "width": fmt.get("width"),
            "height": height,
            "duration": duration,
            "uploader": uploader,
            "format_id": fmt.get("format_id"),
            "found_in": found_in,
            "chapters": chapters,
            "request_headers": _headers_for(fmt, info),
            "requires_extractor": requires_extractor,
            "is_downloadable": True,
        }
        if audio is not None:
            item["audio_format_id"] = audio.get("format_id")
            item["audio_url"] = audio.get("url")
            item["audio_mime_type"] = audio.get("mime_type") or _mime_for(
                "audio", audio.get("ext")
            )
        results.append(item)

    if not any(item.get("type") == "video" for item in results):
        progressive = [
            fmt
            for fmt in info.get("formats") or []
            if str(fmt.get("ext") or "").lower() in ("mp4", "mov", "m4v")
            and _is_direct_format(fmt)
            and not _codec_name(fmt, "vcodec")
            and not _codec_name(fmt, "acodec")
            and isinstance(fmt.get("url"), str)
        ]
        best_progressive = {}
        for fmt in progressive:
            width, height = _dimensions_from_url(fmt.get("url"))
            width = fmt.get("width") or width
            height = (
                fmt.get("height")
                or height
                or _height_for(fmt)
                or _encoded_height(fmt.get("url"))
            )
            key = (width, height)
            current = best_progressive.get(key)
            if current is None or float(fmt.get("tbr") or 0) > float(
                current.get("tbr") or 0
            ):
                best_progressive[key] = fmt
        for width, height in sorted(
            best_progressive, key=lambda key: (key[1] or 0, key[0] or 0), reverse=True
        ):
            fmt = best_progressive[(width, height)]
            label = f"{height}p" if height else "Original"
            results.append(
                {
                    "url": fmt.get("url"),
                    "type": "video",
                    "title": f"{title} · {label}"[:300],
                    "group_title": title,
                    "quality_label": label,
                    "mime_type": fmt.get("mime_type")
                    or _mime_for("video", fmt.get("ext")),
                    "thumbnail": thumbnail,
                    "source_page": source_page,
                    "size": _probe_size(fmt, info) or _size_of(fmt),
                    "width": width,
                    "height": height,
                    "duration": duration,
                    "uploader": uploader,
                    "format_id": fmt.get("format_id"),
                    "found_in": "yt-dlp on device",
                    "chapters": chapters,
                    "request_headers": _headers_for(fmt, info),
                    "requires_extractor": False,
                    "is_downloadable": True,
                }
            )

    audio_options = []
    audio_candidates = list(audio_formats)
    direct_audio_formats = [
        entry for entry in audio_formats if _is_direct_format(entry)
    ]
    for preferred_ext in ("m4a", "webm"):
        audio = _best_audio(direct_audio_formats, preferred_ext)
        if audio is None:
            continue
        extension = str(audio.get("ext") or preferred_ext).lower()
        if any(entry["format_id"] == audio.get("format_id") for entry in audio_options):
            continue
        label = f"Audio ({extension.upper()})"
        audio_options.append(
            {
                "url": audio.get("url"),
                "type": "audio",
                "title": f"{title} · {label}"[:300],
                "group_title": title,
                "quality_label": label,
                "mime_type": audio.get("mime_type") or _mime_for("audio", extension),
                "thumbnail": thumbnail,
                "source_page": source_page,
                "size": _size_of(audio),
                "width": None,
                "height": None,
                "duration": duration,
                "uploader": uploader,
                "format_id": audio.get("format_id"),
                "found_in": "yt-dlp on device",
                "request_headers": _audio_headers(info),
                "requires_extractor": False,
                "is_downloadable": True,
            }
        )
    seen_audio_languages = set()
    for audio in direct_audio_formats:
        language = str(audio.get("language") or "").strip()
        if not language or language in seen_audio_languages:
            continue
        if len(seen_audio_languages) >= 4:
            break
        if any(
            entry["format_id"] == audio.get("format_id")
            for entry in audio_options
        ):
            seen_audio_languages.add(language)
            continue
        seen_audio_languages.add(language)
        extension = str(audio.get("ext") or "m4a").lower()
        label = f"Audio ({language}, {extension.upper()})"
        audio_options.append(
            {
                "url": audio.get("url"),
                "type": "audio",
                "title": f"{title} · {label}"[:300],
                "group_title": title,
                "quality_label": label,
                "mime_type": audio.get("mime_type")
                or _mime_for("audio", extension),
                "thumbnail": thumbnail,
                "source_page": source_page,
                "size": _size_of(audio),
                "width": None,
                "height": None,
                "duration": duration,
                "uploader": uploader,
                "format_id": audio.get("format_id"),
                "found_in": "yt-dlp audio track",
                "request_headers": _audio_headers(info),
                "requires_extractor": False,
                "is_downloadable": True,
            }
        )
    for audio in audio_candidates:
        if not _is_manifest_format(audio):
            continue
        manifest_url = _manifest_url(audio, "audio")
        if not isinstance(manifest_url, str) or not manifest_url:
            continue
        if any(entry["url"] == manifest_url for entry in audio_options):
            continue
        mime_type = _manifest_mime(audio)
        label = "Audio (HLS)" if mime_type.startswith("application/vnd.apple") else "Audio (DASH)"
        audio_options.append(
            {
                "url": manifest_url,
                "type": "audio",
                "title": f"{title} · {label}"[:300],
                "group_title": title,
                "quality_label": label,
                "mime_type": mime_type,
                "thumbnail": thumbnail,
                "source_page": source_page,
                "size": None,
                "width": None,
                "height": None,
                "duration": duration,
                "uploader": uploader,
                "format_id": audio.get("format_id"),
                "found_in": "yt-dlp manifest",
                "request_headers": _audio_headers(info),
                "requires_extractor": False,
                "is_downloadable": True,
            }
        )
    results.extend(audio_options)

    seen_subtitles = set()
    subtitle_count = 0
    for language, tracks in (info.get("subtitles") or {}).items():
        if not isinstance(tracks, list):
            continue
        for track in tracks:
            if subtitle_count >= 20:
                break
            if not isinstance(track, dict):
                continue
            subtitle_url = track.get("url")
            if not isinstance(subtitle_url, str):
                continue
            if urlparse(subtitle_url).scheme not in ("http", "https"):
                continue
            if subtitle_url in seen_subtitles:
                continue
            seen_subtitles.add(subtitle_url)
            extension = str(track.get("ext") or "vtt").lower()
            subtitle_count += 1
            results.append(
                {
                    "url": subtitle_url,
                    "type": "subtitle",
                    "title": f"{title} · {language}"[:300],
                    "group_title": title,
                    "quality_label": str(language),
                    "mime_type": {
                        "srt": "application/x-subrip",
                        "ttml": "application/ttml+xml",
                        "ass": "text/x-ass",
                        "ssa": "text/x-ssa",
                    }.get(extension, "text/vtt"),
                    "thumbnail": None,
                    "source_page": source_page,
                    "size": _size_of(track),
                    "width": None,
                    "height": None,
                    "duration": duration,
                    "uploader": uploader,
                    "format_id": track.get("name") or f"subtitle-{language}",
                    "found_in": "yt-dlp subtitles",
                    "request_headers": _headers_for(track, info),
                    "requires_extractor": False,
                    "is_downloadable": True,
                }
            )

    auto_count = 0
    for language, tracks in (info.get("automatic_captions") or {}).items():
        if not isinstance(tracks, list):
            continue
        for track in tracks:
            if auto_count >= 10:
                break
            if not isinstance(track, dict):
                continue
            subtitle_url = track.get("url")
            if not isinstance(subtitle_url, str):
                continue
            if urlparse(subtitle_url).scheme not in ("http", "https"):
                continue
            if subtitle_url in seen_subtitles:
                continue
            seen_subtitles.add(subtitle_url)
            extension = str(track.get("ext") or "vtt").lower()
            label = str(track.get("name") or language)
            if "auto" not in label.lower():
                label = f"{language} (auto)"
            auto_count += 1
            results.append(
                {
                    "url": subtitle_url,
                    "type": "subtitle",
                    "title": f"{title} · {label}"[:300],
                    "group_title": title,
                    "quality_label": label,
                    "mime_type": {
                        "srt": "application/x-subrip",
                        "ttml": "application/ttml+xml",
                        "ass": "text/x-ass",
                        "ssa": "text/x-ssa",
                    }.get(extension, "text/vtt"),
                    "thumbnail": None,
                    "source_page": source_page,
                    "size": _size_of(track),
                    "width": None,
                    "height": None,
                    "duration": duration,
                    "uploader": uploader,
                    "format_id": (
                        track.get("name") or f"auto-subtitle-{language}"
                    ),
                    "found_in": "yt-dlp automatic captions",
                    "request_headers": _headers_for(track, info),
                    "requires_extractor": False,
                    "is_downloadable": True,
                }
            )

    if not results and not _has_av_stream(info):
        page_host = (urlparse(source_page).hostname or "").lower()
        raw_host = (urlparse(raw_url).hostname or "").lower()
        if page_host in _INSTAGRAM_HOSTS or raw_host in _INSTAGRAM_HOSTS:
            image_url = None
            thumbnails = info.get("thumbnails") or []
            if thumbnails:
                image_url = thumbnails[-1].get("url")
            if not image_url:
                candidate = info.get("url")
                extension = str(info.get("ext") or "").lower()
                mime_type = str(info.get("mime_type") or "").lower()
                if isinstance(candidate, str) and (
                    extension in _IMAGE_EXTENSIONS
                    or mime_type.startswith("image/")
                ):
                    image_url = candidate
            item = _thumbnail_image_item(
                source_page, image_url, title, 1, uploader
            )
            if item:
                results.append(item)

    if not results and isinstance(info.get("url"), str):
        media_url = str(info["url"])
        vcodec = _codec_name(info, "vcodec")
        acodec = _codec_name(info, "acodec")
        kind = "video" if vcodec and acodec else "audio" if acodec else None
        if kind and urlparse(media_url).scheme in ("http", "https"):
            extension = str(info.get("ext") or ("mp4" if kind == "video" else "m4a"))
            label = "Original"
            results.append(
                {
                    "url": media_url,
                    "type": kind,
                    "title": f"{title} · {label}"[:300],
                    "group_title": title,
                    "quality_label": label,
                    "mime_type": info.get("mime_type") or _mime_for(kind, extension),
                    "thumbnail": thumbnail,
                    "source_page": source_page,
                    "size": _probe_size(info, info) or _size_of(info),
                    "width": info.get("width"),
                    "height": info.get("height"),
                    "duration": duration,
                    "uploader": uploader,
                    "format_id": info.get("format_id"),
                    "found_in": "yt-dlp on device",
                    "request_headers": _headers_for(info, info),
                    "requires_extractor": not _is_direct_format(info),
                    "is_downloadable": True,
                }
            )
    return results


def _image_mime(url):
    path = urlparse(url).path.lower()
    if path.endswith(".png"):
        return "image/png"
    if path.endswith(".webp"):
        return "image/webp"
    if path.endswith(".gif"):
        return "image/gif"
    if path.endswith(".avif"):
        return "image/avif"
    return "image/jpeg"


def _image_item(raw_url, url, title, index, width=None, height=None):
    if not isinstance(url, str) or not url.startswith(("http://", "https://")):
        return None
    return {
        "url": url,
        "type": "image",
        "title": title[:300],
        "quality_label": "Image",
        "mime_type": _image_mime(url),
        "thumbnail": None,
        "source_page": raw_url,
        "size": _probe_size_url(url, _IMAGE_HEADERS),
        "width": width,
        "height": height,
        "duration": None,
        "uploader": None,
        "format_id": f"image-{index}",
        "found_in": "post images",
        "request_headers": dict(_IMAGE_HEADERS),
        "requires_extractor": False,
        "is_downloadable": True,
    }


def _thumbnail_image_item(raw_url, url, title, index, uploader=None):
    if not isinstance(url, str) or not url.startswith(("http://", "https://")):
        return None
    return {
        "url": url,
        "type": "image",
        "title": title[:300],
        "quality_label": "Image",
        "mime_type": _image_mime(url),
        "thumbnail": None,
        "source_page": raw_url,
        "size": None,
        "width": None,
        "height": None,
        "duration": None,
        "uploader": uploader,
        "format_id": f"image-{index}",
        "found_in": "post images",
        "request_headers": dict(_IMAGE_HEADERS),
        "requires_extractor": False,
        "is_downloadable": True,
    }


def _x_image_items(raw_url):
    match = re.search(r"/status/(\d+)", raw_url)
    if not match:
        return []
    api_url = (
        "https://cdn.syndication.twimg.com/tweet-result"
        f"?id={match.group(1)}&lang=en&token=x"
    )
    try:
        data = json.loads(_fetch_bytes(api_url, _IMAGE_HEADERS))
    except Exception:
        return []
    if data.get("__typename") == "TweetTombstone":
        return []
    text = re.sub(r"https?://t\.co/\S+", "", str(data.get("text") or ""))
    text = re.sub(r"\s+", " ", text).strip()[:120] or "X post"
    items = []
    for index, media in enumerate(data.get("mediaDetails") or [], start=1):
        if media.get("type") != "photo":
            continue
        media_url = media.get("media_url_https")
        if not media_url:
            continue
        separator = "&" if "?" in media_url else "?"
        original = f"{media_url}{separator}name=orig"
        size = media.get("original_info") or {}
        item = _image_item(
            raw_url,
            original,
            f"{text} · Photo {index}",
            index,
            size.get("width"),
            size.get("height"),
        )
        if item:
            items.append(item)
    return items


def _probe_final_image(url):
    request = urllib.request.Request(
        url, headers={**_IMAGE_HEADERS, "Range": "bytes=0-0"}
    )
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            final_url = response.geturl()
            content_type = (response.headers.get("Content-Type") or "").lower()
            if not content_type.startswith("image/"):
                return None
            length = response.headers.get("Content-Length")
            content_range = response.headers.get("Content-Range") or ""
            total = content_range.rsplit("/", 1)[-1] if "/" in content_range else ""
            size = int(total) if total.isdigit() else (
                int(length) if length and length.isdigit() else None
            )
            response.read(1)
            return final_url, size
    except Exception:
        return None


def _instagram_image_items(raw_url):
    api_url = (
        "https://www.instagram.com/api/v1/oembed/?url="
        + quote(raw_url, safe="")
    )
    try:
        data = json.loads(_fetch_bytes(api_url, _IMAGE_HEADERS))
    except Exception:
        return []
    title = re.sub(r"\s+", " ", str(data.get("title") or "")).strip()
    if not title:
        title = str(data.get("author_name") or "Instagram post")
    thumbnail = data.get("thumbnail_url")
    width = data.get("thumbnail_width")
    height = data.get("thumbnail_height")

    match = re.search(r"/(?:p|reel|tv)/([A-Za-z0-9_-]+)", raw_url)
    if match:
        probed = _probe_final_image(
            f"https://www.instagram.com/p/{match.group(1)}/media/?size=l"
        )
        if probed:
            thumbnail, size = probed
            if width and height:
                original_width = max(width, 1)
                height = max(1, round(height * 1080 / original_width))
                width = 1080
            item = _image_item(
                raw_url,
                thumbnail,
                f"{title[:120]} · Image",
                1,
                width,
                height,
            )
            if item:
                item["size"] = item["size"] or size
                return [item]

    if not thumbnail:
        return []
    item = _image_item(
        raw_url,
        thumbnail,
        f"{title[:120]} · Image",
        1,
        width,
        height,
    )
    return [item] if item else []


def _generic_image_items(raw_url):
    try:
        page = _fetch_bytes(raw_url, _IMAGE_HEADERS).decode("utf-8", "ignore")
    except Exception:
        return []
    page = unescape(page).replace("\\/", "/")
    urls = []
    for tag in re.findall(r"<meta\b[^>]*>", page, re.I):
        if not re.search(
            r'(?:property|name)=["\'](?:og:image(?::url)?|twitter:image(?::src)?)["\']',
            tag,
            re.I,
        ):
            continue
        content = re.search(r'content=["\']([^"\']+)', tag, re.I)
        if content:
            urls.append(content.group(1))
    if not urls:
        if "facebook.com" in (urlparse(raw_url).hostname or "").lower():
            return []
        urls.extend(
            re.findall(
                r'https?://[^\s"\'<>\\]+?\.(?:jpe?g|png|webp|avif|gif)'
                r'(?:\?[^\s"\'<>\\]*)?',
                page,
                re.I,
            )
        )
    title_match = re.search(
        r'<meta[^>]+property=["\']og:title["\'][^>]+content=["\']([^"\']+)',
        page,
        re.I,
    ) or re.search(r"<title[^>]*>(.*?)</title>", page, re.I | re.S)
    title = re.sub(r"\s+", " ", unescape(title_match.group(1))).strip() if title_match else ""
    title = title[:120] or "Image"

    skipped = (
        "logo",
        "icon",
        "avatar",
        "profile_pic",
        "profilepic",
        "sprite",
        "emoji",
        "favicon",
        "placeholder",
        "pixel",
        "1x1",
    )
    seen = set()
    results = []
    for url in urls:
        url = unescape(url).strip()
        if not url.startswith(("http://", "https://")):
            continue
        lowered = url.lower()
        if any(hint in lowered for hint in skipped):
            continue
        if (
            "static.cdninstagram.com" in lowered
            or "static.xx.fbcdn.net" in lowered
            or "/rsrc.php/" in lowered
            or "abs.twimg.com" in lowered
        ):
            continue
        if url in seen:
            continue
        seen.add(url)
        item = _image_item(raw_url, url, f"{title} · Image {len(results) + 1}", len(results) + 1)
        if item:
            results.append(item)
        if len(results) >= 20:
            break
    return results


def _is_facebook_host(host):
    return (
        host == "facebook.com"
        or host.endswith(".facebook.com")
        or host == "fb.watch"
    )


def _is_facebook_video_url(raw_url):
    if not raw_url:
        return False
    return bool(
        re.search(
            r"/videos?/|/reels?/|/watch(?:[/?]|$)|[?&]v=\d+|"
            r"/share/(?:v|r|reel)/|/video\.php|/stor(?:y|ies)\.php|"
            r"/permalink\.php|fb\.watch",
            raw_url,
            re.I,
        )
    )


def _facebook_title(raw_url):
    parts = [part for part in urlparse(raw_url).path.split("/") if part]
    if len(parts) >= 2 and parts[-1].isdigit():
        slug = parts[-2]
    elif parts:
        slug = parts[-1]
    else:
        slug = ""
    title = re.sub(r"[-_]+", " ", slug).strip().title()
    return (title or "Facebook video")[:160]


def _facebook_headers(base, cookie_text=""):
    headers = dict(base)
    cookie = _cookie_header_for(cookie_text, "facebook.com")
    if cookie:
        headers["Cookie"] = cookie
    return headers


def _facebook_final_url(raw_url, cookie_text=""):
    headers = _facebook_headers(_FACEBOOK_CRAWLER_HEADERS, cookie_text)
    try:
        _, final_url = _fetch_with_final_url(raw_url, headers)
        return final_url or raw_url
    except Exception:
        return raw_url


_FACEBOOK_VIDEO_KEYS = (
    (
        "HD",
        (
            "hd_src",
            "playable_url_quality_hd",
            "browser_native_hd_url",
            "playable_url_hd",
        ),
    ),
    (
        "SD",
        (
            "sd_src",
            "playable_url",
            "browser_native_sd_url",
            "playable_url_sd",
        ),
    ),
)


def _decode_facebook_url(value):
    text = str(value or "")
    for _ in range(2):
        text = text.replace("\\/", "/")
        text = (
            text.replace("\\u0025", "%")
            .replace("\\u0026", "&")
            .replace("\\u003D", "=")
            .replace("\\u003d", "=")
        )
        text = unescape(text).replace("\\/", "/")
    return text.strip()


def _facebook_video_sources(page):
    sources = []
    seen = set()
    for label, keys in _FACEBOOK_VIDEO_KEYS:
        for key in keys:
            for match in re.finditer(rf'"{key}":"(https?:[^"]+)"', page):
                media_url = _decode_facebook_url(match.group(1))
                if not media_url.startswith(("http://", "https://")):
                    continue
                if media_url in seen:
                    continue
                seen.add(media_url)
                sources.append((label, key, media_url))
    return sources


def _facebook_video_items(raw_url, cookie_text=""):
    resolved = _facebook_final_url(raw_url, cookie_text)
    if not (
        _is_facebook_video_url(raw_url) or _is_facebook_video_url(resolved)
    ):
        return []
    embed_target = resolved or raw_url
    embed_url = (
        "https://www.facebook.com/plugins/video.php?href="
        + quote(embed_target, safe="")
        + "&show_text=false&width=720"
    )
    try:
        page = _fetch_bytes(
            embed_url, _facebook_headers(_FACEBOOK_HEADERS, cookie_text)
        ).decode("utf-8", "ignore")
    except Exception:
        page = ""
    page = unescape(page).replace("\\/", "/")
    title = _facebook_title(embed_target)
    thumbnail = None
    for pattern in (
        r'"(?:thumbnail_url|preview_image)":"(https://scontent[^"]+)"',
        r'"preferred_thumbnail":\{"image":\{"uri":"(https:[^"]+)"',
        r'<meta[^>]+property=["\']og:image["\'][^>]+content=["\']([^"\']+)',
    ):
        thumb_match = re.search(pattern, page)
        if thumb_match:
            thumbnail = _decode_facebook_url(thumb_match.group(1))
            break
    headers = _facebook_headers(_IMAGE_HEADERS, cookie_text)
    headers["Referer"] = "https://www.facebook.com/"
    results = []
    seen = set()
    for label, key, media_url in _facebook_video_sources(page):
        if media_url in seen:
            continue
        seen.add(media_url)
        results.append(
            {
                "url": media_url,
                "type": "video",
                "title": f"{title} · {label}"[:300],
                "group_title": title,
                "quality_label": label,
                "mime_type": "video/mp4",
                "thumbnail": thumbnail,
                "source_page": embed_target,
                "size": None,
                "width": None,
                "height": None,
                "duration": None,
                "uploader": None,
                "format_id": f"facebook-{label.lower()}-{len(results) + 1}",
                "found_in": "facebook embed",
                "request_headers": headers,
                "requires_extractor": False,
                "is_downloadable": True,
            }
        )
    return results


def _json_object_at(text, start):
    depth = 0
    in_string = False
    escaped = False
    for index in range(start, len(text)):
        character = text[index]
        if in_string:
            if escaped:
                escaped = False
            elif character == "\\":
                escaped = True
            elif character == '"':
                in_string = False
        else:
            if character == '"':
                in_string = True
            elif character == "{":
                depth += 1
            elif character == "}":
                depth -= 1
                if depth == 0:
                    return text[start : index + 1]
    return None


_FACEBOOK_PHOTO_KEYS = ("viewer_image", "photo_image", "image")


def _collect_attachment_photos(value, add):
    if isinstance(value, list):
        for entry in value:
            _collect_attachment_photos(entry, add)
        return
    if not isinstance(value, dict):
        return
    is_photo = (
        str(value.get("__isMedia") or "") == "Photo"
        or str(value.get("__typename") or "") == "Photo"
    )
    if is_photo:
        media_id = value.get("id") or ""
        for key in _FACEBOOK_PHOTO_KEYS:
            image = value.get(key)
            if not isinstance(image, dict):
                continue
            uri = image.get("uri")
            if isinstance(uri, str) and uri:
                add(uri, media_id)
                break
    for child in value.values():
        if isinstance(child, (dict, list)):
            _collect_attachment_photos(child, add)


def _facebook_album_photos(token, cookie_text=""):
    if not token:
        return []
    url = "https://www.facebook.com/media/set/?set=" + quote(token, safe="")
    try:
        page = _fetch_bytes(
            url,
            _facebook_headers(_FACEBOOK_CRAWLER_HEADERS, cookie_text),
        ).decode("utf-8", "ignore")
    except Exception:
        return []
    page = unescape(page).replace("\\/", "/")
    photos = []
    seen = set()
    for match in re.finditer(r'"__isMedia":"Photo","image":\{', page):
        window = page[match.end() : match.end() + 1200]
        uri_match = re.search(r'"uri":"(https://[^"]+)"', window)
        if not uri_match:
            continue
        image_url = uri_match.group(1)
        media_id_match = re.search(r'"id":"(\d+)"', window)
        media_id = media_id_match.group(1) if media_id_match else ""
        key = media_id or image_url
        if key in seen:
            continue
        seen.add(key)
        photos.append((media_id, image_url))
    return photos


def _facebook_primary_image(page):
    for tag in re.findall(r"<meta\b[^>]*>", page, re.I):
        if not re.search(
            r'(?:property|name)=["\']og:image(?::url)?["\']', tag, re.I
        ):
            continue
        content = re.search(r'content=["\']([^"\']+)', tag, re.I)
        if not content:
            continue
        url = _decode_facebook_url(content.group(1))
        if not url.startswith(("http://", "https://")):
            continue
        lowered = url.lower()
        if "static.xx.fbcdn.net" in lowered or "rsrc.php" in lowered:
            continue
        return url
    return None


def _facebook_crawler_image_items(raw_url, cookie_text=""):
    final_url = _facebook_final_url(raw_url, cookie_text)
    page = None
    for target in (final_url, raw_url):
        try:
            page = _fetch_bytes(
                target,
                _facebook_headers(_FACEBOOK_CRAWLER_HEADERS, cookie_text),
            ).decode("utf-8", "ignore")
        except Exception:
            page = None
        if page:
            break
    if not page:
        return []
    page = unescape(page).replace("\\/", "/")

    media = []
    seen_urls = set()
    declared = 0

    def add_photo(image_url, media_id=""):
        if not isinstance(image_url, str) or not image_url.startswith(
            ("http://", "https://")
        ):
            return
        if image_url in seen_urls:
            return
        seen_urls.add(image_url)
        media.append((str(media_id or ""), image_url))

    # Only the shared post's own attachment block is authoritative. Pages
    # (especially logged-in groups) also embed attachments for comments and
    # related posts, which must not leak into the results.
    blocks = 0
    for key in ('"all_subattachments":', '"subattachments":'):
        for marker in re.finditer(re.escape(key), page):
            if blocks >= 40:
                break
            brace = page.find("{", marker.end())
            if brace == -1:
                continue
            raw_object = _json_object_at(page, brace)
            if not raw_object:
                continue
            blocks += 1
            try:
                attachment = json.loads(raw_object)
            except Exception:
                continue
            block_photos = []

            def add_block(image_url, media_id="", _photos=block_photos):
                if not isinstance(image_url, str) or not image_url.startswith(
                    ("http://", "https://")
                ):
                    return
                _photos.append((str(media_id or ""), image_url))

            _collect_attachment_photos(attachment, add_block)
            if not block_photos:
                continue
            count = attachment.get("count") if isinstance(attachment, dict) else None
            if not media:
                declared = (
                    count
                    if isinstance(count, int) and count > 0
                    else len(block_photos)
                )
                for media_id, image_url in block_photos:
                    add_photo(image_url, media_id)
            else:
                for media_id, image_url in block_photos:
                    if declared and len(media) >= declared:
                        break
                    add_photo(image_url, media_id)
            if declared and len(media) >= declared:
                break
        if declared and len(media) >= declared:
            break

    # Facebook truncates the attachment nodes to the first five photos but
    # keeps the album token; the media-set page lists the whole album.
    token_match = re.search(r'"mediaset_token":"([^"]+)"', page)
    if token_match and (declared == 0 or len(media) < declared):
        for media_id, image_url in _facebook_album_photos(
            token_match.group(1), cookie_text
        ):
            if declared and len(media) >= declared:
                break
            add_photo(image_url, media_id)
    if declared > 0 and len(media) > declared:
        media = media[:declared]

    if not media:
        for match in re.finditer(
            r'"photo_image":\{"uri":"(https://lookaside\.fbsbx\.com/[^"]+)"',
            page,
        ):
            image_url = match.group(1)
            media_id_match = re.search(r"media_id=(\d+)", image_url)
            media_id = media_id_match.group(1) if media_id_match else ""
            add_photo(image_url, media_id)
    if not media:
        # Single-photo posts expose the post image only through og:image.
        primary = _facebook_primary_image(page)
        if primary:
            add_photo(primary)
    if not media:
        return []
    title_match = re.search(
        r'<meta[^>]+property=["\']og:title["\'][^>]+content=["\']([^"\']+)',
        page,
        re.I,
    )
    title = (
        re.sub(r"\s+", " ", unescape(title_match.group(1))).strip()
        if title_match
        else "Facebook photo"
    )
    title = (title or "Facebook photo")[:160]
    headers = _facebook_headers(_FACEBOOK_HEADERS, cookie_text)
    headers["Referer"] = "https://www.facebook.com/"
    results = []
    for index, (media_id, image_url) in enumerate(media[:50], start=1):
        item = _thumbnail_image_item(
            raw_url,
            image_url,
            f"{title} · Photo {index}",
            index,
        )
        if item:
            item["title"] = f"{title} · Photo {index}"[:300]
            item["format_id"] = f"facebook-photo-{media_id or index}"
            item["request_headers"] = headers
            results.append(item)
    return results


def _facebook_image_items(raw_url, cookie_text=""):
    crawler_items = _facebook_crawler_image_items(raw_url, cookie_text)
    if crawler_items:
        return crawler_items
    final_url = _facebook_final_url(raw_url, cookie_text)
    is_group = "/groups/" in urlparse(final_url).path
    if is_group and not cookie_text:
        # Group posts are not exposed to logged-out crawlers; never fall back
        # to the group cover/profile image.
        return []
    urls_to_try = [
        final_url,
        raw_url,
        "https://www.facebook.com/plugins/post.php?href="
        + quote(raw_url, safe="")
        + "&width=500&show_text=true",
    ]
    page = None
    for url in urls_to_try:
        try:
            page = _fetch_bytes(
                url, _facebook_headers(_FACEBOOK_HEADERS, cookie_text)
            ).decode("utf-8", "ignore")
            if page:
                break
        except Exception:
            continue
    if not page:
        return []
    page = unescape(page).replace("\\/", "/")

    candidates = []
    meta_images = []
    for tag in re.findall(r"<meta\b[^>]*>", page, re.I):
        if not re.search(
            r'(?:property|name)=["\'](?:og:image(?::url)?|twitter:image(?::src)?)["\']',
            tag,
            re.I,
        ):
            continue
        content = re.search(r'content=["\']([^"\']+)', tag, re.I)
        if content:
            meta_images.append(content.group(1))
            candidates.append(content.group(1))
    candidates.extend(
        re.findall(
            r'"image(?:_url)?":\{"uri":"(https://scontent[^"]+)"',
            page,
            re.I,
        )
    )
    candidates.extend(
        re.findall(r'"image_url":"(https://scontent[^"]+)"', page, re.I)
    )
    candidates.extend(
        re.findall(
            r'https://scontent[^"\'\\\s<>]+?\.(?:jpe?g|webp)'
            r'(?:\?[^"\'\\\s<>]*)?',
            page,
            re.I,
        )
    )

    title_match = re.search(
        r'<meta[^>]+property=["\']og:title["\'][^>]+content=["\']([^"\']+)',
        page,
        re.I,
    )
    title = re.sub(
        r"\s+", " ", unescape(title_match.group(1))
    ).strip() if title_match else "Facebook photo"
    title = (title or "Facebook photo")[:160]

    item_headers = _facebook_headers(_FACEBOOK_HEADERS, cookie_text)
    item_headers["Referer"] = "https://www.facebook.com/"
    cover_url = meta_images[0] if meta_images else None
    seen = set()
    results = []
    for url in candidates:
        url = unescape(url).strip()
        if not url.startswith(("http://", "https://")):
            continue
        if is_group and cover_url and url == cover_url:
            continue
        if url in seen:
            continue
        seen.add(url)
        lowered = url.lower()
        if "static.xx.fbcdn.net" in lowered or "rsrc.php" in lowered:
            continue
        if lowered.split("?")[0].endswith(".png"):
            continue
        if "t39.30808-1" in lowered or "t15.5256-10" in lowered:
            continue
        item = _image_item(
            raw_url,
            url,
            f"{title} · Photo {len(results) + 1}",
            len(results) + 1,
        )
        if item:
            item["request_headers"] = item_headers
            results.append(item)
        if len(results) >= 50:
            break
    return results


def _facebook_page_video_items(raw_url, cookie_text=""):
    headers = _facebook_headers(_FACEBOOK_CRAWLER_HEADERS, cookie_text)
    try:
        raw, final_url = _fetch_with_final_url(raw_url, headers)
        page = unescape(raw.decode("utf-8", "ignore")).replace("\\/", "/")
    except Exception:
        return []
    sources = []
    for tag in re.findall(r"<meta\b[^>]*>", page, re.I):
        if not re.search(
            r'(?:property|name)=["\'](?:og:video(?::url|:secure_url)?|'
            r'twitter:player:stream)["\']',
            tag,
            re.I,
        ):
            continue
        content = re.search(r'content=["\']([^"\']+)', tag, re.I)
        if not content:
            continue
        candidate = _decode_facebook_url(content.group(1))
        if candidate.startswith(("http://", "https://")):
            if all(candidate != url for _, url in sources):
                label = "HD" if not sources else f"Quality {len(sources) + 1}"
                sources.append((label, candidate))
    for label, _key, media_url in _facebook_video_sources(page):
        if all(media_url != url for _, url in sources):
            sources.append((label, media_url))
    if not sources:
        return []
    title_match = re.search(
        r'<meta[^>]+property=["\']og:title["\'][^>]+content=["\']([^"\']+)',
        page,
        re.I,
    )
    title = (
        re.sub(r"\s+", " ", unescape(title_match.group(1))).strip()
        if title_match
        else "Facebook video"
    )
    title = (title or "Facebook video")[:160]
    item_headers = _facebook_headers(_FACEBOOK_HEADERS, cookie_text)
    item_headers["Referer"] = "https://www.facebook.com/"
    results = []
    for index, (label, url) in enumerate(sources[:6], start=1):
        if not url.startswith(("http://", "https://")):
            continue
        results.append(
            {
                "url": url,
                "type": "video",
                "title": f"{title} · {label}"[:300],
                "group_title": title,
                "quality_label": label,
                "mime_type": "video/mp4",
                "thumbnail": None,
                "source_page": final_url or raw_url,
                "size": None,
                "width": None,
                "height": None,
                "duration": None,
                "uploader": None,
                "format_id": f"facebook-page-video-{index}",
                "found_in": "facebook embed",
                "request_headers": item_headers,
                "requires_extractor": False,
                "is_downloadable": True,
            }
        )
    return results


def _facebook_items(raw_url, cookie_text=""):
    items = _facebook_video_items(raw_url, cookie_text)
    if not items:
        items = _facebook_page_video_items(raw_url, cookie_text)
    if not items:
        items = _facebook_image_items(raw_url, cookie_text)
    return items


def _image_items(raw_url):
    host = (urlparse(raw_url).hostname or "").lower()
    if _is_facebook_host(host):
        return _facebook_image_items(raw_url)
    if host in _X_HOSTS:
        return _x_image_items(raw_url)
    if host in ("instagram.com", "www.instagram.com"):
        return _instagram_image_items(raw_url)
    return _generic_image_items(raw_url)


def _write_cookie_file(cookie_text):
    if not cookie_text:
        return None
    if len(cookie_text) > 512 * 1024 or not cookie_text.startswith("# Netscape HTTP Cookie File"):
        raise ValueError("The browser cookie data is invalid.")
    handle, path = tempfile.mkstemp(prefix="linky-cookies-", suffix=".txt")
    with os.fdopen(handle, "w", encoding="utf-8", newline="\n") as cookie_file:
        cookie_file.write(cookie_text)
    return path


_YOUTUBE_AUTH = {"po_token": "", "visitor_data": ""}


def set_youtube_auth(po_token="", visitor_data=""):
    _YOUTUBE_AUTH["po_token"] = str(po_token or "").strip()
    _YOUTUBE_AUTH["visitor_data"] = str(visitor_data or "").strip()
    return "ok"


def _apply_youtube_auth(options):
    po_token = _YOUTUBE_AUTH.get("po_token") or ""
    visitor_data = _YOUTUBE_AUTH.get("visitor_data") or ""
    if not po_token and not visitor_data:
        return options
    extractor_args = dict(options.get("extractor_args") or {})
    youtube = dict(extractor_args.get("youtube") or {})
    if po_token:
        youtube["po_token"] = [po_token]
    if visitor_data:
        youtube["visitor_data"] = [visitor_data]
    extractor_args["youtube"] = youtube
    options["extractor_args"] = extractor_args
    return options


def _extract_info(raw_url, cookie_path):
    global _last_extract_error
    _last_extract_error = ""
    options = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": False,
        "playlistend": 20,
        "ignoreerrors": True,
        "ignore_no_formats_error": True,
        "skip_download": True,
        "socket_timeout": 20,
        "extractor_retries": 2,
        "retries": 2,
        "cachedir": _cache_dir() or False,
    }
    options = _apply_youtube_auth(options)
    js_runtimes = _js_runtime_options()
    if js_runtimes:
        options["js_runtimes"] = js_runtimes
    if cookie_path:
        options["cookiefile"] = cookie_path
    with YoutubeDL(options) as ydl:
        info = ydl.extract_info(raw_url, download=False)
    if info is not None:
        return info
    retry_options = dict(options)
    retry_options["ignoreerrors"] = False
    try:
        with YoutubeDL(retry_options) as ydl:
            return ydl.extract_info(raw_url, download=False)
    except Exception as error:
        message = str(error)
        _last_extract_error = message
        if (
            "There is no video" not in message
            and "No video could be found" not in message
        ):
            print(f"linky-ytdlp: extraction failed: {message}", flush=True)
        return None


def _items_from_info(info, raw_url):
    if not isinstance(info, dict):
        return []
    entries = info.get("entries")
    if entries is None:
        return _extract_items(info, raw_url)
    items = []
    for entry in entries:
        if isinstance(entry, dict):
            items.extend(_extract_items(entry, raw_url))
            if len(items) >= 300:
                break
    unique = {}
    for item in items:
        key = (
            item.get("source_page"),
            item.get("type"),
            item.get("quality_label"),
            item.get("url") or item.get("title"),
        )
        unique.setdefault(key, item)
    result = list(unique.values())[:300]
    photo_index = 0
    for item in result:
        if item.get("type") != "image":
            continue
        photo_index += 1
        base = re.sub(r"^Video by ", "Photo by ", str(item.get("title") or "Photo"))
        item["title"] = f"{base} · Photo {photo_index}"[:300]
    return result


def extract_playlist(raw_url, cookie_text=""):
    parsed = urlparse(raw_url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        raise ValueError("Enter a valid public playlist or channel URL.")
    host = (parsed.hostname or "").lower()
    is_youtube = host.endswith("youtube.com") or host == "youtu.be"
    cookie_path = None if is_youtube else _write_cookie_file(cookie_text)
    options = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": False,
        "extract_flat": "in_playlist",
        "playlistend": 300,
        "ignoreerrors": True,
        "skip_download": True,
        "socket_timeout": 20,
        "extractor_retries": 2,
        "retries": 2,
        "cachedir": _cache_dir() or False,
    }
    options = _apply_youtube_auth(options)
    js_runtimes = _js_runtime_options()
    if js_runtimes:
        options["js_runtimes"] = js_runtimes
    if cookie_path:
        options["cookiefile"] = cookie_path
    try:
        with YoutubeDL(options) as ydl:
            info = ydl.extract_info(raw_url, download=False)
        entries = (info or {}).get("entries") or []
        items = []
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            page_url = entry.get("webpage_url") or entry.get("url")
            if not isinstance(page_url, str) or not page_url:
                continue
            if not page_url.startswith(("http://", "https://")):
                video_id = entry.get("id")
                if video_id and host.endswith("youtube.com"):
                    page_url = f"https://www.youtube.com/watch?v={video_id}"
                else:
                    continue
            items.append(
                {
                    "url": page_url,
                    "title": str(entry.get("title") or "Untitled")[:300],
                    "id": entry.get("id"),
                    "thumbnail": entry.get("thumbnail"),
                    "duration": entry.get("duration"),
                    "uploader": entry.get("uploader") or entry.get("channel"),
                }
            )
            if len(items) >= 300:
                break
        return json.dumps(
            {
                "title": str((info or {}).get("title") or "Playlist"),
                "count": len(items),
                "entries": items,
            }
        )
    finally:
        if cookie_path and os.path.exists(cookie_path):
            os.remove(cookie_path)


def extract(raw_url, cookie_text=""):
    parsed = urlparse(raw_url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        raise ValueError("Enter a valid public http or https media page.")

    host = (parsed.hostname or "").lower()
    is_youtube = host.endswith("youtube.com") or host == "youtu.be"
    is_reddit = host in _REDDIT_POST_HOSTS and (
        "/comments/" in parsed.path
        or parsed.path.startswith("/gallery/")
        or re.search(r"/s/[A-Za-z0-9]+", parsed.path) is not None
    )

    if host == "i.redd.it" and re.search(
        r"\.(jpe?g|png|gif|webp|avif)$", parsed.path, re.I
    ):
        item = _image_item(raw_url, raw_url, "Reddit image", 1)
        if item:
            item["request_headers"] = {
                **_REDDIT_HEADERS,
                "Referer": "https://www.reddit.com/",
            }
            print(
                f"linky-ytdlp: {parsed.hostname} -> 1 playable format(s)",
                flush=True,
            )
            return json.dumps({"media": [item], "source": "reddit-image"})

    reddit_items = _reddit_dash_items(raw_url)
    if reddit_items:
        print(
            f"linky-ytdlp: {parsed.hostname} -> {len(reddit_items)} playable format(s)",
            flush=True,
        )
        return json.dumps({"media": reddit_items, "source": "reddit-dash"})

    # Facebook photo posts never expose a video, so resolve them here and skip
    # the (slow, always-failing) yt-dlp pass entirely.
    facebook_resolved = None
    facebook_is_video = False
    facebook_extras = None
    if _is_facebook_host(host):
        facebook_resolved = _facebook_final_url(raw_url, cookie_text)
        facebook_is_video = _is_facebook_video_url(
            raw_url
        ) or _is_facebook_video_url(facebook_resolved)
        if not facebook_is_video:
            facebook_extras = _facebook_items(raw_url, cookie_text)
            if facebook_extras and all(
                item.get("type") == "image" for item in facebook_extras
            ):
                print(
                    f"linky-ytdlp: {parsed.hostname} -> "
                    f"{len(facebook_extras)} playable format(s)",
                    flush=True,
                )
                return json.dumps(
                    {"media": facebook_extras[:300], "source": "facebook"}
                )

    cookie_path = None if is_youtube else _write_cookie_file(cookie_text)
    try:
        info = _extract_info(raw_url, cookie_path)
        items = _items_from_info(info, raw_url)
        if is_reddit:
            existing_urls = {str(item.get("url")) for item in items}
            try:
                reddit_extra = _reddit_json_items(raw_url, cookie_text)
            except Exception:
                reddit_extra = []
            if not reddit_extra:
                match = re.search(
                    r"\[Reddit\]\s+([A-Za-z0-9]+):", _last_extract_error
                )
                if match:
                    try:
                        reddit_extra = _reddit_json_items(
                            raw_url, cookie_text, match.group(1)
                        )
                    except Exception:
                        reddit_extra = []
            for item in reddit_extra:
                if item.get("url") not in existing_urls:
                    items.append(item)
                    existing_urls.add(str(item.get("url")))
            items = items[:300]
        elif _is_facebook_host(host):
            resolved_facebook = facebook_resolved or _facebook_final_url(
                raw_url, cookie_text
            )
            is_facebook_video = facebook_is_video
            if facebook_extras is not None:
                extras = facebook_extras
            elif items and not is_facebook_video:
                extras = _facebook_image_items(raw_url, cookie_text)
            else:
                extras = _facebook_items(raw_url, cookie_text)
            if any(entry.get("type") == "image" for entry in extras):
                # A post's own photos are authoritative. Drop any unrelated
                # images yt-dlp may have harvested from the surrounding page.
                items = [item for item in items if item.get("type") != "image"]
            if (
                "/groups/" in urlparse(resolved_facebook).path
                and any(entry.get("type") == "image" for entry in extras)
            ):
                # yt-dlp can pick an unrelated video from a group page; trust
                # the post-specific attachments instead.
                items = []
            existing_urls = {str(item.get("url")) for item in items}
            for item in extras:
                if item.get("url") not in existing_urls:
                    items.append(item)
                    existing_urls.add(str(item.get("url")))
            items = items[:300]
        elif not is_youtube:
            if not items:
                items = _image_items(raw_url)
            elif host in _X_HOSTS:
                # yt-dlp returns only the video tracks for mixed X posts, so
                # add the photos from the same post alongside them.
                existing_urls = {str(item.get("url")) for item in items}
                for image in _x_image_items(raw_url):
                    if image.get("url") not in existing_urls:
                        items.append(image)
                        existing_urls.add(str(image.get("url")))
                items = items[:300]
        host = (parsed.hostname or "").lower()
        gallery_host = host.startswith("pinterest.") or any(
            host == entry or host.endswith("." + entry)
            for entry in _GALLERY_HOSTS
            if not entry.endswith(".")
        )
        if not is_youtube and (gallery_host or not items):
            try:
                from linky_gallery import list_media

                existing = {str(item.get("url")) for item in items}
                for extra in list_media(raw_url, cookie_text):
                    url = str(extra.get("url") or "")
                    if not url or url in existing:
                        continue
                    existing.add(url)
                    items.append(extra)
                items = items[:600]
            except Exception:
                pass
        print(
            f"linky-ytdlp: {parsed.hostname} -> {len(items)} playable format(s)",
            flush=True,
        )
        response = {"media": items, "source": "yt-dlp"}
        if items:
            _reset_engine_failures()
        elif _last_extract_error and _record_engine_failure():
            response["engine_rolled_back"] = True
        return json.dumps(response)
    finally:
        if cookie_path and os.path.exists(cookie_path):
            os.remove(cookie_path)


def _safe_name(text, fallback="media"):
    name = re.sub(r'[\\/:*?"<>|\r\n\t]+', " ", str(text or "")).strip()
    name = re.sub(r"\s{2,}", " ", name).strip(" .")
    return (name or fallback)[:150]


def _destination_path(output_directory, output_name, extension):
    stem = os.path.splitext(os.path.basename(output_name or ""))[0]
    stem = _safe_name(stem)
    name = f"{stem}.{extension}"
    destination = os.path.join(output_directory, name)
    duplicate = 1
    while os.path.exists(destination):
        destination = os.path.join(output_directory, f"{stem} ({duplicate}).{extension}")
        duplicate += 1
    return destination


class _ProgressReporter:
    """Relays download progress to the Flutter UI through a Kotlin bridge."""

    def __init__(self, task_id):
        self.task_id = str(task_id or "")
        self._bridge = None
        self._last = -1
        if not self.task_id:
            return
        try:
            from java import jclass

            self._bridge = jclass("com.example.linky.ExtractorProgress")
        except Exception:
            self._bridge = None

    def report(self, fraction):
        if self._bridge is None:
            return
        try:
            fraction = max(0.0, min(1.0, float(fraction)))
        except (TypeError, ValueError):
            return
        step = int(fraction * 100)
        if step == self._last:
            return
        self._last = step
        try:
            self._bridge.report(self.task_id, step / 100.0)
        except Exception:
            pass

    def hook(self, start, end):
        def on_progress(status):
            state = status.get("status")
            if state == "finished":
                self.report(end)
                return
            if state != "downloading":
                return
            downloaded = status.get("downloaded_bytes") or 0
            total = (
                status.get("total_bytes")
                or status.get("total_bytes_estimate")
                or 0
            )
            if not total:
                return
            self.report(start + (end - start) * (downloaded / total))

        return on_progress


def _ytdlp_options(cookie_path):
    options = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "skip_download": False,
        "socket_timeout": 60,
        "retries": 2,
        "cachedir": _cache_dir() or False,
        "noprogress": True,
    }
    options = _apply_youtube_auth(options)
    js_runtimes = _js_runtime_options()
    if js_runtimes:
        options["js_runtimes"] = js_runtimes
    if cookie_path:
        options["cookiefile"] = cookie_path
    return options


def _download_format(
    raw_url,
    format_id,
    temporary_directory,
    label,
    cookie_path,
    reporter=None,
    start=0.0,
    end=1.0,
):
    options = _ytdlp_options(cookie_path)
    options["format"] = format_id
    options["outtmpl"] = os.path.join(
        temporary_directory, f"{label}-%(format_id)s.%(ext)s"
    )
    if reporter is not None:
        options["progress_hooks"] = [reporter.hook(start, end)]
    with YoutubeDL(options) as ydl:
        info = ydl.extract_info(raw_url, download=True)
        filename = ydl.prepare_filename(info)
    if not os.path.isfile(filename):
        raise RuntimeError("yt-dlp finished without producing a media stream.")
    return filename


def _download_direct(url, destination, headers, reporter=None, start=0.0, end=1.0):
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=60) as response:
        length = response.headers.get("Content-Length")
        total = int(length) if length and length.isdigit() else 0
        downloaded = 0
        with open(destination, "wb") as handle:
            while True:
                chunk = response.read(1024 * 512)
                if not chunk:
                    break
                handle.write(chunk)
                downloaded += len(chunk)
                if reporter is not None and total > 0:
                    reporter.report(
                        start + (end - start) * (downloaded / total)
                    )
    if not os.path.isfile(destination) or os.path.getsize(destination) <= 0:
        raise RuntimeError("The media stream could not be downloaded.")
    return destination


def _mux_tracks(video_path, audio_path, output_path):
    try:
        from com.example.linky import MediaMuxerHelper

        MediaMuxerHelper.mux(video_path, audio_path, output_path)
    except Exception as error:
        raise RuntimeError(
            f"This device could not merge the video and audio tracks: {error}"
        ) from error
    if not os.path.isfile(output_path) or os.path.getsize(output_path) <= 0:
        raise RuntimeError("The merged media file could not be written.")


def download(
    raw_url,
    format_id,
    output_directory,
    cookie_text="",
    audio_format_id="",
    video_url="",
    audio_url="",
    headers_json="",
    output_name="",
    video_mime_type="",
    audio_mime_type="",
    task_id="",
):
    parsed = urlparse(raw_url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        raise ValueError("The source page URL is invalid.")
    host = (parsed.hostname or "").lower()
    is_youtube = host.endswith("youtube.com") or host == "youtu.be"
    if not format_id or len(format_id) > 80:
        raise ValueError("The selected media format is invalid.")
    if audio_format_id and len(audio_format_id) > 80:
        raise ValueError("The selected audio format is invalid.")
    if not os.path.isdir(output_directory):
        os.makedirs(output_directory, exist_ok=True)

    request_headers = dict(_REDDIT_HEADERS)
    if headers_json:
        try:
            extra_headers = json.loads(headers_json)
            if isinstance(extra_headers, dict):
                request_headers = {
                    str(key): str(value) for key, value in extra_headers.items()
                }
        except (TypeError, ValueError):
            pass

    cookie_path = None if is_youtube else _write_cookie_file(cookie_text)
    temporary_directory = tempfile.mkdtemp(prefix="linky-download-", dir=output_directory)
    reporter = _ProgressReporter(task_id)
    video_end = 0.9

    try:
        if format_id.startswith("direct-") and video_url:
            video_path = _download_direct(
                video_url,
                os.path.join(temporary_directory, "video.mp4"),
                request_headers,
                reporter,
                0.0,
                video_end if audio_url else 0.98,
            )
            audio_path = (
                _download_direct(
                    audio_url,
                    os.path.join(temporary_directory, "audio.m4a"),
                    request_headers,
                    reporter,
                    video_end,
                    0.98,
                )
                if audio_url
                else None
            )
        else:
            video_path = _download_format(
                raw_url,
                format_id,
                temporary_directory,
                "video",
                cookie_path,
                reporter,
                0.0,
                video_end if audio_format_id else 0.98,
            )
            audio_path = (
                _download_format(
                    raw_url,
                    audio_format_id,
                    temporary_directory,
                    "audio",
                    cookie_path,
                    reporter,
                    video_end,
                    0.98,
                )
                if audio_format_id
                else None
            )

        reporter.report(0.98)
        if audio_path:
            video_mime = (video_mime_type or "").lower()
            if "webm" in video_mime:
                output_extension = "webm"
            elif "mp4" in video_mime:
                output_extension = "mp4"
            else:
                output_extension = (
                    "webm"
                    if os.path.splitext(video_path)[1].lower() == ".webm"
                    else "mp4"
                )
            destination = _destination_path(
                output_directory, output_name, output_extension
            )
            merged = os.path.join(temporary_directory, f"merged.{output_extension}")
            _mux_tracks(video_path, audio_path, merged)
            os.replace(merged, destination)
        else:
            extension = os.path.splitext(video_path)[1].lstrip(".") or "mp4"
            destination = _destination_path(output_directory, output_name, extension)
            os.replace(video_path, destination)
        reporter.report(1.0)
        print(f"linky-ytdlp: downloaded {os.path.basename(destination)}", flush=True)
        return destination
    finally:
        if cookie_path and os.path.exists(cookie_path):
            os.remove(cookie_path)
        try:
            shutil.rmtree(temporary_directory, ignore_errors=True)
        except OSError:
            pass
