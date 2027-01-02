"""Check layout rejection, sparse copies and short reads without a device."""
import hashlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from backup import MIB, OFFSET, SIZE, backup, copy_and_hash, validate_layout


class PortableBackup(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_destination_and_readback(self):
        image = self.root / 'source.img'
        image.write_bytes(b'original')
        folder = self.root / 'backup'
        with patch('backup.SIZE', 8), patch('backup.inspect'):
            with patch('backup.copy_and_hash', side_effect=['a', 'b']):
                with self.assertRaises(ValueError):
                    backup('X91L', image, folder)
            self.assertFalse((folder / 'SHA256SUMS').exists())
            self.assertFalse((folder / 'X91L-backup.img').exists())
            with self.assertRaises(FileExistsError):
                backup('X91L', image, folder)
            self.assertEqual(image.read_bytes(), b'original')

    def test_backup(self):
        table = dict(label='gpt', unit='sectors', sectorsize=512, partitions=[
            dict(name='Yoga Book EFI', start=2048, size=262144),
            dict(name='X91L Android', start=OFFSET // 512, size=(SIZE-OFFSET-MIB) // 512)])
        validate_layout(table, 'X91L')
        with self.assertRaises(ValueError):
            validate_layout(table, 'X91F')
        table['partitions'][1]['size'] += 1
        with self.assertRaises(ValueError):
            validate_layout(table, 'X91L')
        source = self.root / 'short.img'
        content = b'fixture' + bytes(4*MIB)
        source.write_bytes(content)
        with self.assertRaises(ValueError):
            backup('X91L', source, self.root / 'backup')
        self.assertFalse((self.root / 'backup').exists())
        with (self.root / 'saved').open('xb') as dest:
            self.assertEqual(copy_and_hash(io.BytesIO(content), len(content), dest),
                             hashlib.sha256(content).hexdigest())
        self.assertEqual((self.root / 'saved').read_bytes(), content)
        with self.assertRaises(ValueError):
            copy_and_hash(io.BytesIO(content), len(content) + 1)


if __name__ == '__main__':
    unittest.main()
