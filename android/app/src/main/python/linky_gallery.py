"""List image/video URLs from gallery-dl supported sites without downloading."""

import os
import tempfile
from urllib.parse import urlparse

import gallery_dl.config as gdl_config
from gallery_dl import extractor
from gallery_dl.job import DataJob

_IMAGE_EXTENSIONS = {
    "jpg",
    "jpeg",
    "jpe",
    "png",
    "gif",
    "webp",
    "avif",
    "heic",
    "heif",
    "bmp",
    "tiff",
    "jxl",
}
_VIDEO_EXTENSIONS = {
    "mp4",
    "m4v",
    "webm",
    "mov",
    "mkv",
    "avi",
    "flv",
    "3gp",
    "m3u8",
    "mpd",
}


def _cookie_header(cookie_text, host):
    if not cookie_text:
        return None
    pairs = []
    for line in cookie_text.splitlines():
        if not line or line.startswith("#"):
            if line.startswith("#HttpOnly_"):
                line = line[len("#HttpOnly_") :]
            else:
                continue
        parts = line.split("\t")
        if len(parts) < 7:
            continue
        domain = parts[0].lstrip(".").lower()
        if not (host == domain or host.endswith("." + domain)):
            continue
        pairs.append(f"{parts[5]}={parts[6]}")
    return "; ".join(pairs) if pairs else None


def _write_cookie_file(cookie_text):
    if not cookie_text:
        return None
    handle, path = tempfile.mkstemp(prefix="linky-gallery-", suffix=".txt")
    with os.fdopen(handle, "w", encoding="utf-8", newline="\n") as output:
        output.write(cookie_text)
    return path


def list_media(raw_url, cookie_text=""):
    if not raw_url.startswith(("http://", "https://")):
        return []
    try:
        instance = extractor.find(raw_url)
    except Exception:
        return []
    if instance is None:
        return []

    cookie_path = _write_cookie_file(cookie_text)
    previous_cookie = gdl_config.get(("extractor",), "cookies", None)
    try:
        if cookie_path:
            gdl_config.set(("extractor",), "cookies", cookie_path)
        gdl_config.set(("extractor",), "timeout", 20.0)
        job = DataJob(instance, file=None)
        job.run()
        host = (urlparse(raw_url).hostname or "").lower()
        cookie_header = _cookie_header(cookie_text, host)
        headers = {"Referer": raw_url}
        if cookie_header:
            headers["Cookie"] = cookie_header
        items = []
        seen = set()
        for url, meta in zip(job.data_urls, job.data_meta):
            if not isinstance(url, str) or not url.startswith(("http://", "https://")):
                continue
            if url in seen:
                continue
            seen.add(url)
            extension = str(meta.get("extension") or "").lower()
            if not extension:
                extension = (urlparse(url).path.rsplit(".", 1)[-1] or "").lower()
            if extension in _VIDEO_EXTENSIONS:
                kind = "video"
            elif extension in _IMAGE_EXTENSIONS:
                kind = "image"
            else:
                kind = "image"
            title = str(
                meta.get("title")
                or meta.get("filename")
                or f"Gallery item {len(items) + 1}"
            )[:300]
            item = {
                "url": url,
                "type": kind,
                "title": title,
                "group_title": str(meta.get("title") or "")[:300] or None,
                "mime_type": (
                    f"{'video' if kind == 'video' else 'image'}/{extension}"
                ),
                "thumbnail": meta.get("thumbnail"),
                "source_page": raw_url,
                "size": meta.get("filesize") or meta.get("size"),
                "width": meta.get("width"),
                "height": meta.get("height"),
                "duration": meta.get("duration"),
                "uploader": meta.get("username") or meta.get("author"),
                "format_id": str(meta.get("filename") or url)[:120],
                "found_in": "gallery-dl",
                "request_headers": headers,
                "requires_extractor": False,
                "is_downloadable": True,
            }
            items.append(item)
            if len(items) >= 500:
                break
        return items
    except Exception:
        return []
    finally:
        try:
            gdl_config.set(("extractor",), "cookies", previous_cookie)
        except Exception:
            pass
        if cookie_path and os.path.exists(cookie_path):
            os.remove(cookie_path)
