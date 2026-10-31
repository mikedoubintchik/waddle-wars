import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('restore_archive', Path(__file__).with_name('restore_visual_archive.py'))
archive = importlib.util.module_from_spec(spec)
spec.loader.exec_module(archive)


class RestoreTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary.name)
        self.objects = self.root / 'objects'
        self.objects.mkdir()
        self.manifest = self.root / 'manifest.json'
        self.output = self.root / 'restored'

    def tearDown(self):
        self.temporary.cleanup()

    def entry(self, name='gallery/original.png', content=b'unchanged image bytes'):
        digest = hashlib.sha256(content).hexdigest()
        (self.objects / digest).write_bytes(content)
        return {'logical_path': name, 'sha256': digest, 'bytes': len(content)}

    def write(self, files, **extra):
        self.manifest.write_text(json.dumps({'schema': 1, 'files': files, **extra}))

    def restore(self):
        return archive.restore(self.manifest, self.objects, self.output)

    def test_aliases_restore_original_bytes_and_preserve_objects(self):
        first = self.entry()
        self.write([first, dict(first, logical_path='penguin/reference.png')])
        self.output.mkdir()
        result = self.restore()
        self.assertEqual(result['logical_files'], 2)
        self.assertEqual(result['unique_objects'], 1)
        for path in ['gallery/original.png', 'penguin/reference.png']:
            self.assertEqual((self.output / path).read_bytes(), (self.objects / first['sha256']).read_bytes())
        self.assertEqual(list(self.root.glob('.visual-archive-restore-*')), [])

    def test_missing_object_fails_before_output_is_created(self):
        existing, missing = self.entry(), self.entry('other.jpg', b'missing')
        (self.objects / missing['sha256']).unlink()
        self.write([existing, missing])
        with self.assertRaisesRegex(ValueError, 'Missing original object'):
            self.restore()
        self.assertFalse(self.output.exists())

    def test_hash_and_size_mismatch_fail_without_partial_output(self):
        for replacement, error in [(b'other image material', 'byte size'), (b'CHANGED image bytes!!', 'SHA-256')]:
            with self.subTest(error=error):
                item = self.entry(content=b'original image bytes!')
                # The second corruption deliberately retains the byte count.
                if error == 'SHA-256':
                    replacement = b'X' * item['bytes']
                self.write([item])
                (self.objects / item['sha256']).write_bytes(replacement)
                with self.assertRaisesRegex(ValueError, error):
                    self.restore()
                self.assertFalse(self.output.exists())

    def test_unsafe_paths_are_rejected(self):
        for name in ['../outside', '/absolute', 'safe/../outside', './file', 'a//file', 'a/', 'a\\file', 'C:/file', 'a\x00b']:
            with self.subTest(name=name):
                self.write([self.entry(name)])
                with self.assertRaisesRegex(ValueError, 'Unsafe logical path'):
                    self.restore()
                self.assertFalse(self.output.exists())

    def test_duplicate_and_portable_alias_paths_are_rejected(self):
        for names in [('same', 'same'), ('Image.png', 'image.png'), ('caf\u00e9.png', 'cafe\u0301.png')]:
            with self.subTest(names=names):
                self.write([self.entry(names[0]), self.entry(names[1])])
                with self.assertRaisesRegex(ValueError, 'Duplicate logical path'):
                    self.restore()

    def test_file_directory_collision_rejected(self):
        self.write([self.entry('gallery'), self.entry('gallery/image.png')])
        with self.assertRaisesRegex(ValueError, 'File/directory path collision'):
            self.restore()

    def test_output_symlink_and_existing_files_remain_untouched(self):
        self.write([self.entry()])
        external = self.root / 'outside'
        external.mkdir()
        self.output.symlink_to(external, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'Output must not be a symlink'):
            self.restore()
        self.assertEqual(list(external.iterdir()), [])
        self.output.unlink()
        self.output.mkdir()
        existing = self.output / 'keep.txt'
        existing.write_text('keep')
        with self.assertRaisesRegex(ValueError, 'empty directory'):
            self.restore()
        self.assertEqual(existing.read_text(), 'keep')

    def test_object_symlink_rejected_even_when_target_hash_matches(self):
        item = self.entry()
        path = self.objects / item['sha256']
        outside = self.root / 'original.png'
        path.rename(outside)
        path.symlink_to(outside)
        self.write([item])
        with self.assertRaisesRegex(ValueError, 'regular file, not a symlink'):
            self.restore()
        self.assertFalse(self.output.exists())

    def test_malformed_metadata_rejected(self):
        for patch in [{'bytes': True}, {'bytes': -1}, {'sha256': '../escape'}, {'sha256': 'a' * 63}]:
            with self.subTest(patch=patch):
                self.write([{**self.entry(), **patch}])
                with self.assertRaises(ValueError):
                    self.restore()
        self.write([self.entry()], schema=2)
        with self.assertRaisesRegex(ValueError, 'schema'):
            self.restore()

    def test_object_change_during_copy_never_publishes_partial_restore(self):
        item = self.entry()
        self.write([item])
        original_copy = archive.shutil.copyfile

        def corrupt_then_copy(source, target):
            source.write_bytes(b'X' * item['bytes'])
            return original_copy(source, target)

        with patch.object(archive.shutil, 'copyfile', side_effect=corrupt_then_copy):
            with self.assertRaisesRegex(ValueError, 'changed while copying'):
                self.restore()
        self.assertFalse(self.output.exists())
        self.assertEqual(list(self.root.glob('.visual-archive-restore-*')), [])


if __name__ == '__main__':
    unittest.main()
