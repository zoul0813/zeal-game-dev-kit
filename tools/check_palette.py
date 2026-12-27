#!/usr/bin/env python3
"""Check that a GIF can use a palette (.ztp) made from another GIF.

Every color the GIF's tiles use must be the same color, at the same number, in the palette. Colors the
tiles don't use may differ. tileset_chunks() runs this for GIFs that share a PALETTE.

Usage: check_palette.py tiles.gif shared.ztp [--format lz] [--strip N] [--zvb $ZVB_SDK_PATH]
"""
import argparse
import os
import struct
import sys

TILE = 16


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('gif')
    ap.add_argument('palette', help='.ztp from gif2zeal')
    ap.add_argument('--format', default='lz', help='tileset_chunks() FORMAT: 2bit and 1bit tiles use fewer colors')
    ap.add_argument('--strip', type=int, default=0, help='tiles left off the end, as for gif2zeal')
    ap.add_argument('--zvb', default=os.environ.get('ZVB_SDK_PATH', ''), help='Video Board SDK (default $ZVB_SDK_PATH)')
    a = ap.parse_args()

    tools = os.path.join(a.zvb, 'tools', 'zeal2gif')
    if not os.path.isfile(os.path.join(tools, 'gif2zeal.py')):
        sys.exit('check_palette: no tools/zeal2gif/gif2zeal.py under %r (set --zvb or ZVB_SDK_PATH)' % a.zvb)
    sys.path.insert(0, tools)
    sys.dont_write_bytecode = True   # leave no __pycache__ in the SDK
    from PIL import Image
    import gif2zeal

    gif = Image.open(a.gif)
    raw = bytes(gif2zeal.getPalette(argparse.Namespace(colors=None, bpp=8), gif))
    mine = struct.unpack('<%dH' % (len(raw) // 2), raw)
    data = open(a.palette, 'rb').read()
    shared = struct.unpack('<%dH' % (len(data) // 2), data)

    across = gif.width // TILE
    used = set()
    for t in range(across * (gif.height // TILE) - a.strip):
        x, y = t % across * TILE, t // across * TILE
        used.update(gif.crop((x, y, x + TILE, y + TILE)).tobytes())
    mask = {'1bit': 1, '2bit': 3}.get(a.format, 255)
    wrong = [c for c in sorted({c & mask for c in used}) if c < len(mine) and (c >= len(shared) or mine[c] != shared[c])]
    if wrong:
        c = wrong[0]
        there = 'is 0x%04x' % shared[c] if c < len(shared) else 'is missing'
        sys.exit('check_palette: %s cannot share %s: %d of its colors differ. Color %d is 0x%04x in the GIF and %s '
                 'in the palette (RGB565). Use the same colors in both, or give this GIF its own PALETTE.'
                 % (os.path.basename(a.gif), os.path.basename(a.palette), len(wrong), c, mine[c], there))


if __name__ == '__main__':
    main()
