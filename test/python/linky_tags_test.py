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

    def test_embeds_mp4_chapters(self):
        with tempfile.TemporaryDirectory() as directory:
            path = os.path.join(directory, "clip.mp4")
            ftyp = linky_tags._box(b"ftyp", b"isom")
            moov = linky_tags._box(
                b"moov",
                linky_tags._box(b"mvhd", b"\x00" * 20)
                + linky_tags._box(
                    b"udta",
                    linky_tags._box(b"meta", b"abc"),
                ),
            )
            mdat = linky_tags._box(b"mdat", b"data")
            with open(path, "wb") as handle:
                handle.write(ftyp + moov + mdat)

            linky_tags.tag_chapters(
                path,
                json.dumps(
                    [
                        {"title": "Intro", "start": 0},
                        {"title": "Part 2", "start": 65},
                    ]
                ),
            )

            with open(path, "rb") as handle:
                data = handle.read()
            moov_box = next(
                box for box in linky_tags._iter_boxes(data)
                if box[2] == b"moov"
            )
            moov_bytes = data[
                moov_box[0] : moov_box[0] + moov_box[1]
            ][moov_box[3] :]
            udta_box = next(
                box for box in linky_tags._iter_boxes(moov_bytes)
                if box[2] == b"udta"
            )
            udta_bytes = moov_bytes[
                udta_box[0] : udta_box[0] + udta_box[1]
            ][udta_box[3] :]
            chpl = next(
                box for box in linky_tags._iter_boxes(udta_bytes)
                if box[2] == b"chpl"
            )
            payload = udta_bytes[
                chpl[0] + chpl[3] : chpl[0] + chpl[1]
            ]
            self.assertEqual(payload[8], 2)
            self.assertIn(b"Intro", payload)

    def test_rejects_missing_file(self):
        with self.assertRaises(ValueError):
            linky_tags.tag_audio("missing.mp3", "{}")


if __name__ == "__main__":
    unittest.main()
