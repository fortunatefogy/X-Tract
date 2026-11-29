"""Write title/artist/comment tags and cover art into downloaded audio files."""

import json
import os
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
