#!/usr/bin/env python3
"""Test tileset_chunks() in cmake/tileset_chunks.cmake: which files it writes, and shared palettes.

Needs CMake, Python 3 with Pillow and the SDK: ZVB_SDK_PATH.
"""
from pathlib import Path
import os
import subprocess
import tempfile

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
COLORS = [c for i in range(16) for c in (i * 16, 255 - i * 16, (i * 37) & 255)]


def gif(path, first, colors=COLORS, tiles=4):
    """tiles 16x16 tiles, the last one a repeat of the first; tile n uses colors first + n and first + n + 1."""
    img = Image.new('P', (16 * tiles, 16))
    img.putpalette(colors)
    for t in range(tiles):
        n = first + t % (tiles - 1)
        for i in range(256):
            img.putpixel((t * 16 + i % 16, i // 16), n + (i // 16 + i) % 2)
    img.save(path, optimize=False)


def project(top, calls, build=True):
    """Configure and build a project with these calls: (ok, output, {file: bytes} in build/assets)."""
    (top / 'CMakeLists.txt').write_text(
        'cmake_minimum_required(VERSION 3.16)\nproject(t NONE)\ninclude("%s")\nadd_custom_target(game ALL)\n%s\n'
        % ((ROOT / 'cmake' / 'tileset_chunks.cmake').as_posix(), calls))
    out = ''
    for cmd in (['cmake', '-S', top, '-B', top / 'build'], ['cmake', '--build', top / 'build', '-j', '4'])[:2 if build else 1]:
        p = subprocess.run(list(map(str, cmd)), capture_output=True, text=True)
        out += p.stdout + p.stderr
        if p.returncode:
            return False, ' '.join(out.split()), {}
    d = top / 'build' / 'assets'
    return True, out, {f.name: f.read_bytes() for f in d.iterdir()} if d.exists() else {}


def main():
    assert os.environ.get('ZVB_SDK_PATH'), 'set ZVB_SDK_PATH'
    other = list(COLORS)
    other[5 * 3] ^= 0x80      # color 5 differs
    def fresh():
        top = Path(tempfile.mkdtemp(dir=tmp))
        gif(top / 'a.gif', 1)
        gif(top / 'b.gif', 8)
        gif(top / 'uses5.gif', 4, other)
        gif(top / 'skips5.gif', 8, other)
        return top

    with tempfile.TemporaryDirectory() as tmp:
        ok, out, alone = project(fresh(), 'tileset_chunks(game GIF a.gif)\ntileset_chunks(game GIF b.gif)')
        assert ok, out
        assert sorted(alone) == ['a.tch', 'a.ztp', 'b.tch', 'b.ztp'], sorted(alone)

        ok, out, files = project(fresh(), 'tileset_chunks(game FILES a.gif b.gif)')
        assert ok and files == alone, out

        want = {'a.tch': alone['a.tch'], 'b.tch': alone['b.tch'], 'game.ztp': alone['a.ztp']}
        for calls in ('tileset_chunks(game PALETTE assets/game.ztp FILES a.gif b.gif)',
                      'tileset_chunks(game GIF a.gif PALETTE assets/game.ztp)\n'
                      'tileset_chunks(game GIF b.gif PALETTE assets/game.ztp)'):
            top = fresh()
            ok, out, files = project(top, calls)
            assert ok and files == want, (sorted(files), out)
            # a new color in the GIF that writes the palette is checked against the others again
            gif(top / 'a.gif', 1, [c ^ 0x80 for c in COLORS])
            ok, out, _ = project(top, calls)
            assert not ok and 'b.gif cannot share game.ztp' in out, out

        share = 'tileset_chunks(game PALETTE assets/game.ztp FILES a.gif %s)'
        ok, out, _ = project(fresh(), share % 'skips5.gif')
        assert ok, out
        ok, out, _ = project(fresh(), share % 'uses5.gif')
        assert not ok and 'uses5.gif cannot share game.ztp' in out and 'Color 5' in out, out

        ok, out, files = project(fresh(), 'tileset_chunks(game GIF a.gif UNIQUE TILEMAP)')
        assert ok and sorted(files) == ['a.tch', 'a.ztm', 'a.ztp'], (sorted(files), out)
        assert files['a.ztm'] == bytes([0, 1, 2, 0]) and files['a.tch'][0] == 3, 'tilemap does not match the tiles'

        ok, out, _ = project(fresh(), 'tileset_chunks(game FILES a.gif b.gif TILESET assets/x.tch)', build=False)
        assert not ok and 'TILESET can only be used with one GIF' in out, out
        ok, out, _ = project(fresh(), 'tileset_chunks(game)', build=False)
        assert not ok and 'GIF is required' in out, out
    print('tileset_chunks() CMake tests passed')


if __name__ == '__main__':
    main()
