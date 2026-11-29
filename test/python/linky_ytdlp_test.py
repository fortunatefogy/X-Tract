import hashlib
import importlib.util
import json
import os
import pathlib
import shutil
import sys
import tempfile
import types
import unittest
import zipfile


def _load_module():
    fake = types.ModuleType("yt_dlp")
    fake.YoutubeDL = object
    fake.version = types.SimpleNamespace(__version__="test")
    sys.modules.setdefault("yt_dlp", fake)
    path = (
        pathlib.Path(__file__).resolve().parents[2]
        / "android"
        / "app"
        / "src"
        / "main"
        / "python"
        / "linky_ytdlp.py"
    )
    spec = importlib.util.spec_from_file_location("linky_ytdlp", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


linky = _load_module()


def _info(formats):
    return {
        "title": "Test video",
        "webpage_url": "https://example.com/watch",
        "duration": 60,
        "uploader": "Tester",
        "formats": formats,
    }


class ManifestExtractionTests(unittest.TestCase):
    def test_hls_formats_are_surfaced_with_quality(self):
        items = linky._extract_items(
            _info(
                [
                    {
                        "format_id": "hls-1080",
                        "ext": "mp4",
                        "protocol": "m3u8_native",
                        "url": "https://cdn.example.com/1080.m3u8",
                        "manifest_url": "https://cdn.example.com/master.m3u8",
                        "vcodec": "avc1.640028",
                        "acodec": "none",
                        "width": 1920,
                        "height": 1080,
                    }
                ]
            ),
            "https://example.com/watch",
        )
        video = next(item for item in items if item["type"] == "video")
        self.assertEqual(video["url"], "https://cdn.example.com/master.m3u8")
        self.assertEqual(video["mime_type"], "application/vnd.apple.mpegurl")
        self.assertEqual(video["quality_label"], "1080p")
        self.assertEqual(video["height"], 1080)
        self.assertEqual(video["found_in"], "yt-dlp HLS")
        self.assertFalse(video["requires_extractor"])

    def test_dash_formats_use_the_mpd_manifest(self):
        items = linky._extract_items(
            _info(
                [
                    {
                        "format_id": "dash-720",
                        "ext": "mp4",
                        "protocol": "http_dash_segments",
                        "url": "https://cdn.example.com/seg-720",
                        "manifest_url": "https://cdn.example.com/manifest.mpd",
                        "vcodec": "avc1.4d401f",
                        "acodec": "none",
                        "width": 1280,
                        "height": 720,
                    }
                ]
            ),
            "https://example.com/watch",
        )
        video = next(item for item in items if item["type"] == "video")
        self.assertEqual(video["url"], "https://cdn.example.com/manifest.mpd")
        self.assertEqual(video["mime_type"], "application/dash+xml")
        self.assertEqual(video["found_in"], "yt-dlp DASH")

    def test_manifest_audio_is_listed_separately(self):
        items = linky._extract_items(
            _info(
                [
                    {
                        "format_id": "hls-audio",
                        "ext": "m4a",
                        "protocol": "m3u8_native",
                        "url": "https://cdn.example.com/audio.m3u8",
                        "vcodec": "none",
                        "acodec": "mp4a.40.2",
                        "abr": 128,
                    }
                ]
            ),
            "https://example.com/watch",
        )
        audio = next(item for item in items if item["type"] == "audio")
        self.assertEqual(audio["url"], "https://cdn.example.com/audio.m3u8")
        self.assertEqual(audio["mime_type"], "application/vnd.apple.mpegurl")

    def test_heightless_manifest_is_labelled_original(self):
        items = linky._extract_items(
            _info(
                [
                    {
                        "format_id": "hls-live",
                        "ext": "m3u8",
                        "protocol": "m3u8_native",
                        "url": "https://cdn.example.com/live.m3u8",
                        "vcodec": "avc1",
                        "acodec": "none",
                        "format_note": "live",
                    }
                ]
            ),
            "https://example.com/watch",
        )
        video = next(item for item in items if item["type"] == "video")
        self.assertEqual(video["quality_label"], "live")
        self.assertIsNone(video["height"])

    def test_chapters_are_attached_to_video_items(self):
        info = _info(
            [
                {
                    "format_id": "mp4",
                    "ext": "mp4",
                    "protocol": "https",
                    "url": "https://cdn.example.com/video.mp4",
                    "vcodec": "avc1",
                    "acodec": "mp4a",
                    "height": 720,
                }
            ]
        )
        info["chapters"] = [
            {"title": "Intro", "start_time": 0, "end_time": 10},
            {"title": "Main", "start_time": 10, "end_time": 60},
        ]
        items = linky._extract_items(info, "https://example.com/watch")
        video = next(item for item in items if item["type"] == "video")
        self.assertEqual(
            video["chapters"],
            [
                {"title": "Intro", "start": 0, "end": 10},
                {"title": "Main", "start": 10, "end": 60},
            ],
        )

    def test_subtitles_are_returned(self):
        info = _info(
            [
                {
                    "format_id": "mp4",
                    "ext": "mp4",
                    "protocol": "https",
                    "url": "https://cdn.example.com/video.mp4",
                    "vcodec": "avc1",
                    "acodec": "mp4a",
                    "height": 720,
                }
            ]
        )
        info["subtitles"] = {
            "en": [
                {
                    "url": "https://cdn.example.com/en.vtt",
                    "ext": "vtt",
                    "name": "English",
                }
            ]
        }
        items = linky._extract_items(info, "https://example.com/watch")
        subtitle = next(item for item in items if item["type"] == "subtitle")
        self.assertEqual(subtitle["url"], "https://cdn.example.com/en.vtt")
        self.assertEqual(subtitle["mime_type"], "text/vtt")
        self.assertEqual(subtitle["found_in"], "yt-dlp subtitles")

    def test_drm_formats_are_skipped(self):
        items = linky._extract_items(
            _info(
                [
                    {
                        "format_id": "drm",
                        "ext": "mp4",
                        "protocol": "https",
                        "url": "https://cdn.example.com/drm.mp4",
                        "vcodec": "avc1",
                        "acodec": "mp4a",
                        "height": 1080,
                        "has_drm": True,
                    }
                ]
            ),
            "https://example.com/watch",
        )
        self.assertEqual(items, [])


class EngineTests(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="linky-engine-test-")
        os.environ["LINKY_ENGINE_ROOT"] = self.root

    def tearDown(self):
        os.environ.pop("LINKY_ENGINE_ROOT", None)
        shutil.rmtree(self.root, ignore_errors=True)

    def test_picks_stable_over_nightly(self):
        data = {
            "releases": {
                "2026.11.23": [{"packagetype": "bdist_wheel"}],
                "2026.11.24.180722": [{"packagetype": "bdist_wheel"}],
            }
        }
        self.assertEqual(linky._pick_release(data, "stable"), "2026.11.23")
        self.assertEqual(linky._pick_release(data, "nightly"), "2026.11.24.180722")

    def test_pointer_roundtrip_and_rollback(self):
        previous = {
            "version": 1,
            "yt_dlp": os.path.join(self.root, "old"),
            "yt_dlp_version": "2026.10.26",
            "channel": "stable",
        }
        current = {
            "version": 1,
            "yt_dlp": os.path.join(self.root, "new"),
            "yt_dlp_version": "2026.11.23",
            "channel": "stable",
            "previous": previous,
        }
        linky._write_engine_pointer(current, self.root)
        self.assertEqual(
            linky._read_engine_pointer(self.root)["yt_dlp_version"],
            "2026.11.23",
        )
        result = json.loads(linky.rollback_engine())
        self.assertTrue(result["rolled_back"])
        self.assertEqual(
            linky._read_engine_pointer(self.root)["yt_dlp_version"],
            "2026.10.26",
        )

    def test_rollback_without_previous_removes_pointer(self):
        linky._write_engine_pointer(
            {"version": 1, "yt_dlp": "/tmp/x", "yt_dlp_version": "1"},
            self.root,
        )
        result = json.loads(linky.rollback_engine())
        self.assertTrue(result["rolled_back"])
        self.assertIsNone(linky._read_engine_pointer(self.root))

    def test_auto_rollback_after_three_failures(self):
        previous = {
            "version": 1,
            "yt_dlp": os.path.join(self.root, "old"),
            "yt_dlp_version": "2026.10.26",
            "channel": "stable",
        }
        current = {
            "version": 1,
            "yt_dlp": os.path.join(self.root, "new"),
            "yt_dlp_version": "2026.11.23",
            "channel": "stable",
            "previous": previous,
        }
        linky._write_engine_pointer(current, self.root)
        original = linky._ACTIVE_ENGINE
        linky._ACTIVE_ENGINE = current
        try:
            self.assertFalse(linky._record_engine_failure())
            self.assertFalse(linky._record_engine_failure())
            self.assertTrue(linky._record_engine_failure())
        finally:
            linky._ACTIVE_ENGINE = original
        self.assertEqual(
            linky._read_engine_pointer(self.root)["yt_dlp_version"],
            "2026.10.26",
        )

    def test_download_verifier_accepts_matching_hash(self):
        source = pathlib.Path(self.root) / "source.bin"
        source.write_bytes(b"linky-engine")
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        destination = pathlib.Path(self.root) / "out.bin"
        linky._download_verified(
            {"url": source.as_uri(), "digests": {"sha256": digest}},
            str(destination),
        )
        self.assertEqual(destination.read_bytes(), b"linky-engine")

    def test_download_verifier_rejects_bad_hash(self):
        source = pathlib.Path(self.root) / "source.bin"
        source.write_bytes(b"linky-engine")
        with self.assertRaises(ValueError):
            linky._download_verified(
                {"url": source.as_uri(), "digests": {"sha256": "00"}},
                str(pathlib.Path(self.root) / "out.bin"),
            )

    def test_safe_extract_rejects_path_traversal(self):
        wheel = os.path.join(self.root, "bad.whl")
        with zipfile.ZipFile(wheel, "w") as archive:
            archive.writestr("../evil.txt", "x")
        with self.assertRaises(ValueError):
            linky._safe_extract(wheel, os.path.join(self.root, "target"))


if __name__ == "__main__":
    unittest.main()
