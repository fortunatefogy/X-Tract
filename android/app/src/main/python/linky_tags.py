"""Write title/artist/comment tags and cover art into downloaded audio files."""

import json
import os
import shutil
import struct
import urllib.request

from mutagen import File as MutagenFile
from mutagen.flac import Picture
from mutagen.id3 import APIC, COMM, ID3, TALB, TDRC, TIT2, TPE1
from mutagen.mp4 import MP4, MP4Cover

_MAX_IMAGE_BYTES = 5 * 1024 * 1024


def _image_bytes(url):
    if not isinstance(url, str) or not url.startswith(("http://", "https://")):
        return None, None
    request = urllib.request.Request(
        url,
        headers={
            "User-Agent": (
                "Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 "
                "(KHTML, like Gecko) Chrome/149.0.0.0 Mobile Safari/537.36"
            )
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            data = response.read(_MAX_IMAGE_BYTES + 1)
    except Exception:
        return None, None
    if not data or len(data) > _MAX_IMAGE_BYTES:
        return None, None
    if data.startswith(b"\x89PNG"):
        return data, "image/png"
    if data.startswith(b"\xff\xd8\xff"):
        return data, "image/jpeg"
    if data.startswith(b"RIFF") and data[8:12] == b"WEBP":
        return data, "image/webp"
    return None, None


def tag_audio(path, metadata_json=""):
    if not path or not os.path.isfile(path):
        raise ValueError("The audio file does not exist.")
    try:
        metadata = json.loads(metadata_json or "{}")
    except Exception:
        metadata = {}
    if not isinstance(metadata, dict):
        metadata = {}
    title = str(metadata.get("title") or "").strip()
    artist = str(metadata.get("uploader") or metadata.get("artist") or "").strip()
    comment = str(metadata.get("sourcePage") or "").strip()
    image, image_mime = _image_bytes(metadata.get("thumbnail"))

    extension = os.path.splitext(path)[1].lower()
    if extension in (".m4a", ".mp4", ".m4b", ".aac"):
        audio = MP4(path)
        if title:
            audio["\xa9nam"] = [title]
        if artist:
            audio["\xa9ART"] = [artist]
        if comment:
            audio["\xa9cmt"] = [comment]
        if image:
            audio["covr"] = [
                MP4Cover(
                    image,
                    imageformat=(
                        MP4Cover.FORMAT_PNG
                        if image_mime == "image/png"
                        else MP4Cover.FORMAT_JPEG
                    ),
                )
            ]
        audio.save()
        return path

    if extension == ".mp3":
        tags = ID3(path) if os.path.getsize(path) > 0 else ID3()
        if title:
            tags.delall("TIT2")
            tags.add(TIT2(encoding=3, text=title))
        if artist:
            tags.delall("TPE1")
            tags.add(TPE1(encoding=3, text=artist))
        if comment:
            tags.delall("COMM")
            tags.add(COMM(encoding=3, lang="eng", desc="", text=comment))
        if image:
            tags.delall("APIC")
            tags.add(
                APIC(
                    encoding=3,
                    mime=image_mime or "image/jpeg",
                    type=3,
                    desc="Cover",
                    data=image,
                )
            )
        tags.save(path)
        return path

    audio = MutagenFile(path)
    if audio is None:
        raise ValueError("This audio format cannot be tagged.")
    if getattr(audio, "tags", None) is None:
        return path
    if title:
        audio["title"] = [title]
    if artist:
        audio["artist"] = [artist]
    if comment:
        audio["comment"] = [comment]
    if image and extension == ".flac":
        picture = Picture()
        picture.type = 3
        picture.mime = image_mime or "image/jpeg"
        picture.desc = "Cover"
        picture.data = image
        audio.clear_pictures()
        audio.add_picture(picture)
    audio.save()
    return path



def _box(name, payload):
    size = len(payload) + 8
    if size <= 0xFFFFFFFF:
        return struct.pack(">I4s", size, name) + payload
    return struct.pack(">I4sQ", 1, name, size + 8) + payload


def _iter_boxes(data):
    offset = 0
    total = len(data)
    while offset + 8 <= total:
        size, name = struct.unpack(">I4s", data[offset : offset + 8])
        header = 8
        if size == 1:
            if offset + 16 > total:
                return
            size = struct.unpack(">Q", data[offset + 8 : offset + 16])[0]
            header = 16
        elif size == 0:
            size = total - offset
        if size < header or offset + size > total:
            return
        yield offset, size, name, header
        offset += size


def _chpl_payload(chapters):
    payload = bytearray(struct.pack(">II", 0x01000000, 0))
    selected = chapters[:255]
    payload.append(len(selected))
    for chapter in selected:
        title = str(chapter.get("title") or "Chapter").encode("utf-8")[:255]
        start = max(0.0, float(chapter.get("start") or 0))
        payload += struct.pack(">Q", int(start * 10000000))
        payload.append(len(title))
        payload += title
    return bytes(payload)


def _add_chpl_to_udta(udta, chpl):
    payload = bytearray()
    found = False
    for offset, size, name, _header in _iter_boxes(udta):
        if name == b"chpl":
            continue
        payload += udta[offset : offset + size]
        found = True
    if not found and len(udta) > 8:
        payload += udta[8:]
    payload += chpl
    return _box(b"udta", bytes(payload))


def _add_chapters_to_moov(moov, chpl):
    boxes = list(_iter_boxes(moov))
    if not boxes:
        return None
    header = boxes[0][3]
    payload = bytearray()
    replaced = False
    for offset, size, name, box_header in boxes:
        child = moov[offset : offset + size]
        if name == b"udta":
            payload += _add_chpl_to_udta(child, chpl)
            replaced = True
        elif name == b"chpl":
            continue
        else:
            payload += child
    if not replaced:
        payload += _box(b"udta", chpl)
    return _box(b"moov", bytes(payload))


def tag_chapters(path, chapters_json=""):
    """Embed chapter markers into MP4/M4A containers that support chpl."""
    if not path or not os.path.isfile(path):
        raise ValueError("The media file does not exist.")
    extension = os.path.splitext(path)[1].lower()
    if extension not in (".mp4", ".m4a", ".m4b", ".mov"):
        return path
    try:
        chapters = json.loads(chapters_json or "[]")
    except Exception:
        chapters = []
    if not isinstance(chapters, list):
        chapters = []
    chapters = [c for c in chapters if isinstance(c, dict)]
    if not chapters:
        return path
    chpl = _box(b"chpl", _chpl_payload(chapters))
    total = os.path.getsize(path)
    temporary = path + ".chapters.tmp"
    changed = False
    try:
        with open(path, "rb") as source, open(temporary, "wb") as target:
            offset = 0
            while offset + 8 <= total:
                source.seek(offset)
                size, name = struct.unpack(">I4s", source.read(8))
                header = 8
                if size == 1:
                    size = struct.unpack(">Q", source.read(8))[0]
                    header = 16
                elif size == 0:
                    size = total - offset
                if size < header or offset + size > total:
                    return path
                source.seek(offset)
                if name == b"moov":
                    rebuilt = _add_chapters_to_moov(source.read(size), chpl)
                    if rebuilt is not None:
                        target.write(rebuilt)
                        changed = True
                    else:
                        source.seek(offset)
                        target.write(source.read(size))
                else:
                    remaining = size
                    while remaining > 0:
                        chunk = source.read(min(remaining, 1024 * 1024))
                        if not chunk:
                            break
                        target.write(chunk)
                        remaining -= len(chunk)
                offset += size
        if not changed:
            return path
        shutil.move(temporary, path)
        return path
    finally:
        if os.path.exists(temporary):
            try:
                os.remove(temporary)
            except OSError:
                pass
