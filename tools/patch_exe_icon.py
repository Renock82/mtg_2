# Puts mtg_2's icon (icon.png) into an exported Windows .exe without rcedit, and renames the
# "Godot Engine" file description / product name to "mtg_2" (what Task Manager shows).
# The new images are written over the template's own at exactly the same byte sizes, so nothing
# else in the file moves: 32-bit bitmaps for 16–128 px, and a PNG for 256 px padded with a
# private ancillary chunk. Usage: python3 tools/patch_exe_icon.py icon.png build/mtg_2.exe
import io
import struct
import sys
import zlib

import pefile
from PIL import Image


def dib(img: Image.Image, size: int) -> bytes:
    im = img.resize((size, size), Image.LANCZOS).convert("RGBA")
    px = im.tobytes("raw", "BGRA")
    rows = [px[y * size * 4:(y + 1) * size * 4] for y in range(size)]
    xor = b"".join(reversed(rows))                      # bottom-up
    mask_row = ((size + 31) // 32) * 4
    and_mask = bytes(mask_row * size)                    # alpha channel does the work
    header = struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0, len(xor) + len(and_mask), 0, 0, 0, 0)
    return header + xor + and_mask


def chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def png_exact(img: Image.Image, size: int, want: int) -> bytes:
    buf = io.BytesIO()
    img.resize((size, size), Image.LANCZOS).save(buf, "PNG", optimize=True)
    data = buf.getvalue()
    if len(data) + 12 > want:
        raise SystemExit("256 px icon is too big for the slot (%d > %d)" % (len(data), want))
    iend = data.rfind(b"IEND") - 4
    pad = want - len(data) - 12
    return data[:iend] + chunk(b"mtGp", bytes(pad)) + data[iend:]


def main(icon_path: str, exe_path: str) -> None:
    src = Image.open(icon_path).convert("RGBA")
    pe = pefile.PE(exe_path)
    raw = bytearray(open(exe_path, "rb").read())
    done = 0
    for e in pe.DIRECTORY_ENTRY_RESOURCE.entries:
        if e.struct.Id == pefile.RESOURCE_TYPE["RT_ICON"]:
            for n in e.directory.entries:
                for leaf in n.directory.entries:
                    d = leaf.data.struct
                    off = pe.get_offset_from_rva(d.OffsetToData)
                    old = bytes(raw[off:off + d.Size])
                    if old[:4] == b"\x89PNG":
                        w = struct.unpack(">I", old[16:20])[0]
                        new = png_exact(src, w, d.Size)
                    else:
                        w = struct.unpack("<i", old[4:8])[0]
                        new = dib(src, w)
                    if len(new) != d.Size:
                        raise SystemExit("size mismatch for %d px: %d vs %d" % (w, len(new), d.Size))
                    raw[off:off + d.Size] = new
                    done += 1
    # version strings: same length in UTF-16, padded with spaces
    for old_s, new_s in [("Godot Engine", "Spellbench")]:
        o = old_s.encode("utf-16-le")
        for field in ["FileDescription", "ProductName"]:
            key = field.encode("utf-16-le")
            i = raw.find(key)
            if i < 0:
                continue
            j = raw.find(o, i)
            if 0 <= j - i < 80:
                raw[j:j + len(o)] = new_s.ljust(len(old_s)).encode("utf-16-le")
    open(exe_path, "wb").write(raw)
    print("replaced %d icon images" % done)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
