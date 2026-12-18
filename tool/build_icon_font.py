"""Regenerate the bundled Material Symbols subset used by lib/widgets/ms_icon.dart.

Usage:
    pip install fonttools
    python tool/build_icon_font.py [path/to/MaterialSymbolsOutlined[FILL,GRAD,opsz,wght].ttf]

The source variable font is the official Google Material Symbols file:
https://github.com/google/material-design-icons/raw/master/variablefont/MaterialSymbolsOutlined%5BFILL%2CGRAD%2Copsz%2Cwght%5D.ttf

Glyphs are addressed through the Private Use Area starting at U+E000, in the
same order as `Ms.names` in lib/widgets/ms_icon.dart. Keep both lists in sync.
"""
import os
import re
import sys
import urllib.request

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._c_m_a_p import CmapSubtable
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "fonts")
SRC_URL = (
    "https://github.com/google/material-design-icons/raw/master/variablefont/"
    "MaterialSymbolsOutlined%5BFILL%2CGRAD%2Copsz%2Cwght%5D.ttf"
)
WEIGHTS = (400,)


def read_names():
    path = os.path.join(ROOT, "lib", "widgets", "ms_icon.dart")
    src = open(path, encoding="utf-8").read()
    block = re.search(r"names = \[(.*?)\];", src, re.S).group(1)
    return re.findall(r"'([a-z0-9_]+)'", block)


def main():
    names = read_names()
    src_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        ROOT, ".tmp", "fonts", "MaterialSymbolsOutlined.ttf"
    )
    if not os.path.exists(src_path):
        print("Downloading", SRC_URL)
        req = urllib.request.Request(SRC_URL, headers={"User-Agent": "curl/8.0"})
        os.makedirs(os.path.dirname(src_path), exist_ok=True)
        open(src_path, "wb").write(urllib.request.urlopen(req, timeout=120).read())
    os.makedirs(OUT_DIR, exist_ok=True)
    for w in WEIGHTS:
        f = TTFont(src_path)
        f = instantiateVariableFont(
            f, {"FILL": 0, "wght": w, "opsz": 24, "GRAD": 0}, updateFontNames=False
        )
        available = set(f.getGlyphOrder())
        missing = [n for n in names if n not in available]
        if missing:
            raise SystemExit(f"Missing glyphs: {missing}")
        keep = [".notdef", "CR", "space"] + names
        opts = subset.Options()
        opts.layout_features = []
        opts.name_IDs = [1, 2, 4, 6]
        opts.notdef_outline = True
        opts.glyph_names = True
        opts.drop_tables += ["DSIG"]
        s = subset.Subsetter(opts)
        s.populate(glyphs=keep)
        s.subset(f)
        gid = {g: i for i, g in enumerate(f.getGlyphOrder())}
        tables = []
        for platformID, platEncID, fmt in ((0, 3, 4), (3, 1, 4)):
            sub = CmapSubtable.newSubtable(fmt)
            sub.platformID = platformID
            sub.platEncID = platEncID
            sub.language = 0
            sub.cmap = {0x20: "space", 0x0D: "CR"}
            for i, g in enumerate(names):
                sub.cmap[0xE000 + i] = g
            tables.append(sub)
        f["cmap"].tables = tables
        out = os.path.join(OUT_DIR, f"MaterialSymbolsOutlined-{w}.ttf")
        f.save(out)
        print("Wrote", out, os.path.getsize(out), "bytes")


if __name__ == "__main__":
    main()
