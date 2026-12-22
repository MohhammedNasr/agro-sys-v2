"""Render the test PDFs at 300 dpi and read each slot using ZXing."""
import io
import subprocess
from pathlib import Path

import zxingcpp
from PIL import Image

ROOT = Path(__file__).resolve().parents[1] / ".local"


def page(name, index):
    data = subprocess.check_output([
        "pdftoppm", "-r", "300", "-f", str(index), "-l", str(index),
        "-singlefile", "-gray", str(ROOT / f"v2-{name}.pdf"),
    ])
    return Image.open(io.BytesIO(data))


def read(image):
    return [
        result.text for result in zxingcpp.read_barcodes(
            image, formats=zxingcpp.BarcodeFormat.Code128
        )
    ]


def main():
    assert read(page("serial", 1)) == ["SN-2PQ7KA8X5R"]
    for i in range(17):
        sheet = page("sheet", i + 1)
        dx, dy = sheet.width / 210, sheet.height / 297
        for slot in range(24):
            row, column = divmod(slot, 3)
            x, y = 9 + 64 * column, 12 + 34 * row
            box = tuple(round(v) for v in (
                x * dx, y * dy, (x + 64) * dx, (y + 34) * dy,
            ))
            expected = ["0012345678905"] if 24 * i + slot < 400 else []
            assert read(sheet.crop(box)) == expected, (i + 1, slot + 1)
    print("Decoded all 400 identical labels, verified 8 empty slots and one asset serial.")


if __name__ == "__main__":
    main()
