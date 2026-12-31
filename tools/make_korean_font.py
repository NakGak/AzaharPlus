#!/usr/bin/env python3
# Copyright Citra Emulator Project / Azahar Emulator Project
# Licensed under GPLv2 or any later version
# Refer to the license.txt file included.
"""Generates the replacement for the Korean system font.

It consists of the open source replacement of the standard font without its Chinese characters, and
of the 2350 Hangul syllables of KS X 1001 rendered from Noto Sans KR (SIL Open Font License).

usage: make_korean_font.py NotoSansKR[wght].ttf [preview.png]
"""
import os
import re
import struct
import sys

from PIL import Image, ImageDraw, ImageFont

ARCHIVES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "externals",
                        "open_source_archives", "include")
FILE_NAME = "cbf_ko-Hang-KR.bcfnt.lz"
FONT_SIZE = 24
FONT_WEIGHT = 500


def decompress(data):
    size = struct.unpack_from("<I", data)[0] >> 8
    out, i = bytearray(), 4
    while len(out) < size:
        flags, i = data[i], i + 1
        for bit in range(7, -1, -1):
            if len(out) >= size:
                break
            if not flags >> bit & 1:
                out.append(data[i])
                i += 1
                continue
            kind = data[i] >> 4
            if kind == 0:
                length = ((data[i] & 15) << 4 | data[i + 1] >> 4) + 0x11
                i += 1
            elif kind == 1:
                length = ((data[i] & 15) << 12 | data[i + 1] << 4 | data[i + 2] >> 4) + 0x111
                i += 2
            else:
                length = kind + 1
            distance = ((data[i] & 15) << 8 | data[i + 1]) + 1
            i += 2
            for _ in range(length):
                out.append(out[-distance])
    return bytes(out)


def compress(data):
    out = bytearray(struct.pack("<I", len(data) << 8 | 0x11))
    positions, i, size = {}, 0, len(data)

    def remember(at):
        positions.setdefault(data[at:at + 3], []).append(at)

    while i < size:
        flag_at, flags = len(out), 0
        out.append(0)
        for bit in range(7, -1, -1):
            if i >= size:
                break
            best, distance = 0, 0
            for at in reversed(positions.get(data[i:i + 3], [])[-48:]):
                if i - at > 0x1000:
                    break
                limit = min(size - i, 0x1000)
                if best and (best >= limit or data[at + best] != data[i + best]):
                    continue
                length = 3
                while length < limit and data[at + length] == data[i + length]:
                    length += 1
                if length > best:
                    best, distance = length, i - at - 1
            if best < 3:
                out.append(data[i])
                remember(i)
                i += 1
                continue
            flags |= 1 << bit
            if best <= 0x10:
                out += struct.pack(">H", (best - 1) << 12 | distance)
            elif best <= 0x110:
                out += struct.pack(">I", (best - 0x11) << 12 | distance)[1:]
            else:
                out += struct.pack(">I", 1 << 28 | (best - 0x111) << 12 | distance)
            for at in range(i, i + best):
                remember(at)
            i += best
        out[flag_at] = flags
    return bytes(out)


def read_archive(path):
    """Returns the only file of a RomFS."""
    with open(path, encoding="ascii") as file:
        data = bytes(int(x, 16) for x in re.findall(r"0x([0-9a-f]{2})\b", file.read()))
    header = struct.unpack_from("<10I", data)
    offset, size = struct.unpack_from("<QQ", data, header[7] + 8)
    return data[header[9] + offset:header[9] + offset + size]


def make_archive(name, content):
    name = name.encode("utf-16le")
    value = 123456789  # The hash of the parent directory's offset, 0, and the name
    for char in struct.unpack(f"<{len(name) // 2}H", name):
        value = (value >> 5 | value << 27) & 0xFFFFFFFF ^ char
    none = 0xFFFFFFFF
    dir_hashes = [none] * 3
    dir_hashes[123456789 % 3] = 0
    file_hashes = [none] * 3
    file_hashes[value % 3] = 0
    tables = [
        struct.pack("<3I", *dir_hashes),
        struct.pack("<6I", 0, none, none, 0, none, 0),
        struct.pack("<3I", *file_hashes),
        struct.pack("<IIQQII", 0, none, 0, len(content), none, len(name)) + name
        + b"\0" * (-len(name) % 4),
    ]
    header, offset = [0x28], 0x28
    for table in tables:
        header += [offset, len(table)]
        offset += len(table)
    start = (offset + 15) & ~15
    data = struct.pack("<10I", *header, start) + b"".join(tables)
    return data.ljust(start, b"\0") + content


class Font:
    """A BCFNT with one glyph row per sheet, 4 bits per pixel, and a list of characters."""

    def __init__(self, data):
        self.data = data
        self.info = 0x14
        self.sheets = self.info + struct.unpack_from("<I", data, self.info + 4)[0]
        (self.cell_width, self.cell_height, self.baseline, _, self.sheet_size, self.sheet_count,
         image_format, self.columns, self.rows, self.width, self.height,
         self.sheet_offset) = struct.unpack_from("<4BI6HI", data, self.sheets + 8)
        assert image_format == 11 and self.rows == 1
        _, widths, chars = struct.unpack_from("<3I", data, self.info + 0x10)
        self.glyph_widths = widths + 8
        method, _, _, count = struct.unpack_from("<HHIH", data, chars + 4)
        assert method == 2
        self.chars = dict(struct.unpack_from("<HH", data, chars + 14 + 4 * i)
                          for i in range(count))

    def pixel(self, column, x, y):
        """Returns the byte in a sheet and the shift of a pixel of a glyph."""
        x += column * (self.cell_width + 1) + 1
        y += 1
        order = sum((x >> i & 1) << 2 * i | (y >> i & 1) << 2 * i + 1 for i in range(3))
        index = (y // 8 * (self.width // 8) + x // 8) * 64 + order
        return index // 2, index % 2 * 4

    def glyph(self, index):
        sheet = self.sheet_offset + index // self.columns * self.sheet_size
        image = Image.new("L", (self.cell_width, self.cell_height))
        for y in range(self.cell_height):
            for x in range(self.cell_width):
                offset, shift = self.pixel(index % self.columns, x, y)
                image.putpixel((x, y), (self.data[sheet + offset] >> shift & 15) * 17)
        return image, self.data[self.glyph_widths + 3 * index:self.glyph_widths + 3 * index + 3]

    def build(self, glyphs, alternative):
        """glyphs is a list of (code or None, image, widths)."""
        count = -(-len(glyphs) // self.columns)
        sheets = bytearray(count * self.sheet_size)
        for index, (_, image, _) in enumerate(glyphs):
            sheet = index // self.columns * self.sheet_size
            for y in range(self.cell_height):
                for x in range(self.cell_width):
                    if value := (image.getpixel((x, y)) + 8) // 17:
                        offset, shift = self.pixel(index % self.columns, x, y)
                        sheets[sheet + offset] |= value << shift
        head = bytearray(self.data[:self.sheet_offset])

        widths = b"".join(bytes(width) for _, _, width in glyphs)
        widths += b"\0" * (-len(widths) % 4)
        widths_at = len(head) + len(sheets)
        width_block = struct.pack("<4sIHHI", b"CWDH", 16 + len(widths), 0, len(glyphs) - 1,
                                  0) + widths
        entries = sorted((code, i) for i, (code, _, _) in enumerate(glyphs) if code is not None)
        chars = struct.pack("<H", len(entries)) + b"".join(struct.pack("<HH", *e) for e in entries)
        chars += b"\0" * (-len(chars) % 4)
        chars_at = widths_at + len(width_block)
        char_block = struct.pack("<4sIHHHHI", b"CMAP", 20 + len(chars), 0, 0xFFFF, 2, 0,
                                 0) + chars

        struct.pack_into("<I", head, 0x0C, chars_at + len(char_block))
        struct.pack_into("<H", head, self.info + 10, alternative)
        struct.pack_into("<II", head, self.info + 0x14, widths_at + 8, chars_at + 8)
        struct.pack_into("<I", head, self.sheets + 4, widths_at - self.sheets)
        struct.pack_into("<H", head, self.sheets + 16, count)
        return bytes(head + sheets) + width_block + char_block


def render(font, base, char):
    image = Image.new("L", (base.cell_width + 8, base.cell_height))
    ImageDraw.Draw(image).text((4, base.baseline), char, fill=255, font=font, anchor="ls")
    left, _, right, _ = image.getbbox()
    assert right - left <= base.cell_width, char
    advance = round(font.getlength(char))
    return (image.crop((left, 0, left + base.cell_width, base.cell_height)),
            ((left - 4) & 0xFF, right - left, advance))


def main():
    base = Font(decompress(read_archive(os.path.join(ARCHIVES, "shared_font.app.romfs.h"))))
    font = ImageFont.truetype(sys.argv[1], FONT_SIZE, layout_engine=ImageFont.Layout.BASIC)
    font.set_variation_by_axes([FONT_WEIGHT])

    is_chinese = lambda code: 0x3400 <= code <= 0x9FFF or 0xF900 <= code <= 0xFAFF
    glyphs = [(code, *base.glyph(index)) for code, index in sorted(base.chars.items())
              if not is_chinese(code)]
    known = {code for code, _, _ in glyphs}
    syllables = [bytes((row, cell)).decode("euc-kr")
                 for row in range(0xB0, 0xC9) for cell in range(0xA1, 0xFF)]
    letters = [chr(code) for code in range(0x3131, 0x318F) if code != 0x3164]
    glyphs += [(ord(char), *render(font, base, char)) for char in syllables + letters
               if ord(char) not in known]
    glyphs.sort(key=lambda glyph: glyph[0])
    alternative = next(i for i, glyph in enumerate(glyphs) if glyph[0] == ord("?"))

    result = base.build(glyphs, alternative)
    assert len(result) + 0x80 <= 0x332000, "It doesn't fit into the memory of the system font"
    compressed = compress(result)
    assert decompress(compressed) == result
    archive = make_archive(FILE_NAME, compressed)
    print(f"{len(glyphs)} glyphs, {len(result)} bytes, {len(archive)} bytes compressed")

    with open(os.path.join(ARCHIVES, "shared_font_kor.app.romfs.h"), "w", encoding="ascii",
              newline="\n") as file:
        file.write("// Generated by tools/make_korean_font.py. Contains glyphs of Noto Sans KR, see\n"
                   "// externals/open_source_archives/NotoSansKR-OFL.txt\n\n"
                   "const unsigned char SHARED_FONT_KOR_DATA[] = {\n")
        for i in range(0, len(archive), 24):
            file.write(",".join(map(str, archive[i:i + 24])) + ",\n")
        file.write("};\n")

    if len(sys.argv) > 2:
        made = Font(result)
        preview = Image.new("L", (720, 160))
        for row, text in enumerate(("포켓몬스터 오메가루비를", "한국어로 플레이한다 ABC abc 123 ?!",
                                    "십자 버튼으로 언어를 선택하고 뷁", "뚫꿰쐈닭흙읽ㅋㅋㅎㅎ ァあ。「」")):
            x = 4
            for char in text:
                image, (left, _, advance) = made.glyph(made.chars.get(ord(char), alternative))
                preview.paste(image, (x + (left ^ 0x80) - 0x80, 4 + row * 38))
                x += advance
        preview.resize((1440, 320)).save(sys.argv[2])


if __name__ == "__main__":
    main()
