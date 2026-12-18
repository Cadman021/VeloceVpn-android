"""Fetch the Veloce Carbon font families (Outfit, Geist, Geist Mono) as TTF.

Google Fonts serves WOFF2 to browsers; we request the TTF URLs explicitly and
flatten WOFF2 to plain TrueType so Flutter can embed them (`assets/fonts/`).
Requires `pip install fonttools brotli`.

Usage:
    python tool/fetch_fonts.py
"""
import os
import re
import sys
import tempfile
import urllib.request

from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "fonts")

FAMILIES = [
    ("Outfit", "600;700"),
    ("Geist", "400;500;600"),
    ("Geist Mono", "500"),
]

# Registered family names in pubspec.yaml -> file prefix
PREFIX = {"Outfit": "Outfit", "Geist": "Geist", "Geist Mono": "GeistMono"}


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    for family, weights in FAMILIES:
        url = (
            "https://fonts.googleapis.com/css2?family="
            f"{family.replace(' ', '+')}:wght@{weights}&display=swap"
        )
        req = urllib.request.Request(url, headers={"User-Agent": "curl/8.0"})
        css = urllib.request.urlopen(req, timeout=30).read().decode()
        for block in re.findall(r"@font-face \{(.*?)\}", css, re.S):
            weight = re.search(r"font-weight: (\d+)", block).group(1)
            font_url = re.search(r"url\(([^)]+)\)", block).group(1)
            data = urllib.request.urlopen(font_url, timeout=30).read()
            with tempfile.NamedTemporaryFile(suffix=".bin", delete=False) as tmp:
                tmp.write(data)
                tmp_path = tmp.name
            try:
                font = TTFont(tmp_path)
                if font.flavor:
                    font.flavor = None
                    font.save(tmp_path)
                out = os.path.join(OUT_DIR, f"{PREFIX[family]}-{weight}.ttf")
                with open(tmp_path, "rb") as src, open(out, "wb") as dst:
                    dst.write(src.read())
                print("Wrote", out, os.path.getsize(out), "bytes")
            finally:
                os.unlink(tmp_path)


if __name__ == "__main__":
    sys.exit(main())
