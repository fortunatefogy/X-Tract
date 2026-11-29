import importlib.util
import json
import os
import pathlib
import tempfile
import unittest

from mutagen.id3 import ID3


def _load_module():
    path = (
        pathlib.Path(__file__).resolve().parents[2]
        / "android"
        / "app"
        / "src"
        / "main"
        / "python"
        / "linky_tags.py"
    )
    spec = importlib.util.spec_from_file_location("linky_tags", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


linky_tags = _load_module()


class TagWriterTests(unittest.TestCase):
    def test_writes_mp3_title_artist_and_comment(self):
        with tempfile.TemporaryDirectory() as directory:
            path = os.path.join(directory, "track.mp3")
            with open(path, "wb") as handle:
                handle.write(b"")
            linky_tags.tag_audio(
                path,
                json.dumps(
                    {
                        "title": "Song",
                        "uploader": "Artist",
                        "sourcePage": "https://example.com/watch",
                    }
                ),
            )
            tags = ID3(path)
            self.assertEqual(str(tags["TIT2"]), "Song")
            self.assertEqual(str(tags["TPE1"]), "Artist")
            self.assertIn("example.com", str(tags.getall("COMM")[0]))

    def test_rejects_missing_file(self):
        with self.assertRaises(ValueError):
            linky_tags.tag_audio("missing.mp3", "{}")


if __name__ == "__main__":
    unittest.main()
