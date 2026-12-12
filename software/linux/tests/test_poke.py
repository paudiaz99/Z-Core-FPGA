"""Patcher regression on the pinned, pristine upstream files."""
import hashlib
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
ARCHIVES = [ROOT / 'sources/games/pokeemerald.tar.gz',
            ROOT / 'build/dl/zcore-poke/zcore-poke-58b0783eb7b5335dc20e4d3b47226819da5cc32a.tar.gz']

class PokePrepare(unittest.TestCase):
    def test_pristine_patch_is_idempotent(self):
        archive = next((p for p in ARCHIVES if p.exists()), None)
        if archive is None:
            self.skipTest('pinned upstream archive is not cached')
        wanted = {'Makefile', 'src/platform/sdl2.c', 'src/intro.c',
                  'data/specials.inc', 'sound/direct_sound_data.inc', 'sound/song_table.inc',
                  'src/platform/gba_fast_draw.c', 'src/platform/gba_easy_draw.c'}
        with tempfile.TemporaryDirectory() as temp:
            source = Path(temp)
            with tarfile.open(archive) as tar:
                for member in tar.getmembers():
                    relative = Path(*Path(member.name).parts[1:])
                    if str(relative) in wanted:
                        target = source / relative
                        target.parent.mkdir(parents=True, exist_ok=True)
                        target.write_bytes(tar.extractfile(member).read())
            command = ['python3', str(ROOT / 'scripts/prepare-poke.py'), str(source)]
            subprocess.run(command, check=True, capture_output=True)
            first = {p.relative_to(source): hashlib.sha256(p.read_bytes()).digest()
                     for p in source.rglob('*') if p.is_file()}
            subprocess.run(command, check=True, capture_output=True)
            second = {p.relative_to(source): hashlib.sha256(p.read_bytes()).digest()
                      for p in source.rglob('*') if p.is_file()}
            self.assertEqual(first, second)
            self.assertIn('TILE_RENDERER := RENDERER_FAST_DRAW', (source / 'Makefile').read_text())
