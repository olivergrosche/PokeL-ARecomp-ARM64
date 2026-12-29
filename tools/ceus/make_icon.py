"""Export the Ceus desktop icons from the supplied square PNG (requires Pillow)."""
from pathlib import Path
from shutil import copyfile

from PIL import Image


def main():
    docs = Path(__file__).resolve().parents[2] / "docs"
    source = docs / "assets" / "icon.png"
    output = docs / "icon"
    output.mkdir(exist_ok=True)
    with Image.open(source) as icon:
        if icon.size != (1024, 1024):
            raise ValueError("Expected a 1024 x 1024 Ceus icon")
        copyfile(source, output / "icon_1024.png")
        icon.save(output / "icon.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
        icon.save(output / "icon.icns")


if __name__ == "__main__":
    main()
