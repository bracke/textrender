#!/usr/bin/env python3
"""Write fixtures/fonts/ImagelibCollection.otc, an OpenType collection of
three of the test fonts beside it, in this order:

  face 0  ImagelibCFF2Test.otf  (CFF2)
  face 1  ImagelibSeacTest.otf  (CFF, seac accents)
  face 2  ImagelibCIDTest.otf   (CFF, CID-keyed)

Each face keeps its own copy of its tables; nothing is shared. Needs only the
standard library:

    python3 make_collection.py
"""
import os
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = os.path.join(HERE, "fixtures", "fonts")
FACES = ["ImagelibCFF2Test.otf", "ImagelibSeacTest.otf", "ImagelibCIDTest.otf"]


def pad(data):
    return data + b"\0" * (-len(data) % 4)


def main():
    fonts = [open(os.path.join(FONTS, name), "rb").read() for name in FACES]
    header_size = 12 + 4 * len(fonts)
    # Each face's offset table and directory first, then every table.
    directories = []
    for font in fonts:
        count = struct.unpack(">H", font[4:6])[0]
        directories.append((font, count))
    offset = header_size + sum(12 + 16 * count for _, count in directories)
    face_offsets = []
    heads = b""
    body = b""
    at = header_size
    for font, count in directories:
        face_offsets.append(at)
        head = font[:12]
        for i in range(count):
            tag, checksum, table_offset, length = struct.unpack(">4sIII", font[12 + 16 * i:28 + 16 * i])
            head += struct.pack(">4sIII", tag, checksum, offset + len(body), length)
            body += pad(font[table_offset:table_offset + length])
        heads += head
        at += len(head)
    out = struct.pack(">4sII", b"ttcf", 0x00010000, len(fonts))
    out += b"".join(struct.pack(">I", o) for o in face_offsets)
    out += heads + body
    with open(os.path.join(FONTS, "ImagelibCollection.otc"), "wb") as f:
        f.write(out)


if __name__ == "__main__":
    main()
