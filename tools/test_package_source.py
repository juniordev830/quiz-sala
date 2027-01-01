"""Offline regressions for source packaging; all fixtures are synthetic."""
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile
import package_source as pack


class PackagingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "source"
        self.source.mkdir()
        self.a = self.source / "a.txt"
        self.b = self.source / "b.txt"
        self.a.write_bytes(b"a")
        self.b.write_bytes(b"b")
        self.out = self.root / "release.zip"
        for attr, value in (("ROOT", self.source), ("FILES", ("a.txt", "b.txt"))):
            task = patch.object(pack, attr, value)
            task.start()
            self.addCleanup(task.stop)

    def test_limit(self):
        self.a.write_bytes(b"x" * 2_000_001)
        with self.assertRaises(ValueError):
            pack.build(self.out)
        self.assertFalse(self.out.exists())
        self.a.write_bytes(b"x" * 2_000_000)
        pack.build(self.out)
        with ZipFile(self.out) as archive:
            self.assertEqual(archive.getinfo("a.txt").file_size, 2_000_000)

    def test_failure_preserves_destination(self):
        original = ZipFile.writestr
        def fail(archive, name, data, *args, **kwargs):
            original(archive, name, data, *args, **kwargs)
            raise OSError("synthetic interruption")
        with patch.object(ZipFile, "writestr", fail):
            with self.assertRaises(OSError):
                pack.build(self.out)
        self.assertFalse(self.out.exists())
        self.assertEqual(list(self.root.glob("*.zip")), [])
        self.out.write_bytes(b"previous")
        with self.assertRaises(FileExistsError):
            pack.build(self.out)
        self.assertEqual(self.out.read_bytes(), b"previous")

    def test_source_mutation_during_zip(self):
        original = ZipFile.writestr
        def mutate(archive, name, data, *args, **kwargs):
            result = original(archive, name, data, *args, **kwargs)
            self.a.write_bytes(b"changed")
            return result
        with patch.object(ZipFile, "writestr", mutate):
            with self.assertRaises(ValueError):
                pack.build(self.out)
        self.assertFalse(self.out.exists())
        self.assertEqual(list(self.root.glob("*.zip")), [])

    def test_determinism_and_symlink(self):
        pack.build(self.out)
        second = self.root / "second.zip"
        pack.build(second)
        self.assertEqual(self.out.read_bytes(), second.read_bytes())
        self.a.unlink()
        self.a.symlink_to(self.b)
        with self.assertRaises(ValueError):
            pack.build(self.root / "bad.zip")
        self.assertFalse((self.root / "bad.zip").exists())


if __name__ == "__main__":
    unittest.main()
