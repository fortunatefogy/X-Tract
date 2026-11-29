import importlib.util
import pathlib
import unittest
from unittest import mock


def _load_module():
    path = (
        pathlib.Path(__file__).resolve().parents[2]
        / "android"
        / "app"
        / "src"
        / "main"
        / "python"
        / "linky_gallery.py"
    )
    spec = importlib.util.spec_from_file_location("linky_gallery", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


linky_gallery = _load_module()


class _FakeJob:
    data_urls = [
        "https://cdn.example.com/one.jpg",
        "https://cdn.example.com/clip.mp4",
        "https://cdn.example.com/one.jpg",
    ]
    data_meta = [
        {"title": "One", "extension": "jpg", "username": "artist"},
        {"title": "Clip", "extension": "mp4", "duration": 12},
        {"title": "Duplicate", "extension": "jpg"},
    ]

    def __init__(self, instance, file=None):
        self.instance = instance

    def run(self):
        return None


class GalleryFixtureTests(unittest.TestCase):
    def test_lists_and_deduplicates_gallery_items(self):
        with (
            mock.patch.object(
                linky_gallery.extractor,
                "find",
                return_value=object(),
            ),
            mock.patch.object(linky_gallery, "DataJob", _FakeJob),
        ):
            items = linky_gallery.list_media(
                "https://example.com/gallery/1"
            )
        self.assertEqual(len(items), 2)
        self.assertEqual(items[0]["type"], "image")
        self.assertEqual(items[0]["uploader"], "artist")
        self.assertEqual(items[1]["type"], "video")
        self.assertTrue(items[0]["is_downloadable"])

    def test_rejects_non_http_urls(self):
        self.assertEqual(linky_gallery.list_media("file:///tmp/a.jpg"), [])


if __name__ == "__main__":
    unittest.main()
