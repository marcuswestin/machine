from pathlib import Path
import struct, zlib, sys


def chunk(kind, data):
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data))
    )


def create(hx, path, strip_height, bottom, w, h):
    strip_height = min(strip_height, h)
    c = bytes.fromhex(hx)
    b = bytes.fromhex(bottom)
    prefix = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"sRGB", b"\0")
    )
    z = zlib.compressobj(4)
    if c == b or strip_height <= 1:
        top = z.compress((b"\0" + c * w) * strip_height)
    else:
        row_count = strip_height - 1
        top = z.compress(
            b"".join(
                b"\0"
                + bytes(
                    (a * (row_count - i) + end * i + row_count // 2) // row_count
                    for a, end in zip(c, b)
                )
                * w
                for i in range(strip_height)
            )
        )
    black_rows = bytes(64 * (3 * w + 1))
    blocks, remainder = divmod(h - strip_height, 64)
    zdata = top + b"".join(z.compress(black_rows) for _ in range(blocks))
    zdata += z.compress(black_rows[: remainder * (3 * w + 1)]) + z.flush()
    path.write_bytes(prefix + chunk(b"IDAT", zdata) + chunk(b"IEND", b""))


if __name__ == "__main__":
    top, bottom, height, output, width, canvas_height = sys.argv[1:]
    create(top, Path(output), int(height), bottom, int(width), int(canvas_height))
