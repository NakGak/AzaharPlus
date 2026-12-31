# Copyright Citra Emulator Project / Azahar Emulator Project
# Licensed under GPLv2 or any later version
# Refer to the license.txt file included.
"""Collects the licenses of everything that is in the iOS app: usage: make_licenses.py
Run it in the root of the repository, with all submodules, after changing a dependency."""
import re

EXT = "externals/"
SRC = "src/"
APACHE = "src/ios/licenses/Apache-2.0.txt"

# Name, website, license, copyright, file with the license text. The files of code that was copied
# into src/ start with their license.
COMPONENTS = [
    ("Libraries", [
        ("Boost", "https://www.boost.org", "BSL-1.0", "Boost authors", EXT + "boost/LICENSE_1_0.txt"),
        ("cereal (in MoltenVK)", "https://github.com/USCiLab/cereal", "BSD-3-Clause", "2014 Randolph Voorhies, Shane Grant", "src/ios/licenses/cereal.txt"),
        ("cpp-httplib", "https://github.com/yhirose/cpp-httplib", "MIT", "2023 Yuji Hirose", "MIT"),
        ("Crypto++ (cryptopp-modern)", "https://github.com/cryptopp-modern/cryptopp-modern", "BSL-1.0, single files public domain", "1995-2019 Wei Dai", EXT + "cryptopp/LICENSE"),
        ("dds-ktx", "https://github.com/septag/dds-ktx", "BSD-2-Clause", "2018 Sepehr Taghdisian", EXT + "dds-ktx/LICENSE"),
        ("dynarmic", "https://github.com/Daiuno/dynarmic", "0BSD", "2017 merryhime", EXT + "dynarmic/LICENSE.txt"),
        ("ENet", "https://github.com/lsalzman/enet", "MIT", "2002-2024 Lee Salzman", EXT + "enet/LICENSE"),
        ("FAAD2", "https://github.com/knik0/faad2", "GPL-2.0-or-later", "Code from FAAD2 is copyright (c) Nero AG, www.nero.com", EXT + "faad2/faad2/COPYING"),
        ("{fmt}", "https://github.com/fmtlib/fmt", "MIT", "2012-present Victor Zverovich and contributors", EXT + "fmt/LICENSE"),
        ("glslang", "https://github.com/KhronosGroup/glslang", "BSD-3-Clause and others", "Google, 3Dlabs, Khronos, NVIDIA and others", EXT + "glslang/LICENSE.txt"),
        ("JSON for Modern C++", "https://github.com/nlohmann/json", "MIT", "2013-2022 Niels Lohmann", "MIT"),
        ("LibreSSL", "https://www.libressl.org", "ISC, OpenSSL and SSLeay licenses", "OpenBSD, OpenSSL Project, Eric Young", EXT + "libressl/COPYING"),
        ("libzip", "https://libzip.org", "BSD-3-Clause", "1999-2020 Dieter Baron and Thomas Klausner", EXT + "libzip/LICENSE"),
        ("LodePNG", "https://github.com/lvandeve/lodepng", "Zlib", "2005-2018 Lode Vandevenne", EXT + "lodepng/lodepng/LICENSE"),
        ("mcl", "https://github.com/azahar-emu/mcl", "MIT", "2022 merryhime", EXT + "dynarmic/externals/mcl/LICENSE"),
        ("MicroProfile", "https://github.com/jonasmr/microprofile", "Unlicense (public domain)", "Jonas Meyer", EXT + "microprofile/microprofile.h"),
        ("microtar", "https://github.com/azahar-emu/microtar", "MIT", "2017 rxi", EXT + "microtar/LICENSE"),
        ("MoltenVK 1.2.9", "https://github.com/KhronosGroup/MoltenVK", "Apache-2.0", "The Brenwill Workshop Ltd., The Khronos Group", APACHE),
        ("nihstro", "https://github.com/neobrain/nihstro", "BSD-3-Clause", "2014 Tony Wasserka", EXT + "nihstro/license.txt"),
        ("oaknut", "https://github.com/merryhime/oaknut", "MIT", "2022 merryhime", EXT + "oaknut/LICENSE"),
        ("robin-map", "https://github.com/Tessil/robin-map", "MIT", "2017 Thibaut Goetghebuer-Planchon", EXT + "dynarmic/externals/robin-map/LICENSE"),
        ("sirit", "https://github.com/azahar-emu/sirit", "BSD-3-Clause", "2019 sirit", EXT + "sirit/sirit/LICENSE.txt"),
        ("SoundTouch", "https://www.surina.net/soundtouch", "LGPL-2.1", "2001-2024 Olli Parviainen", EXT + "soundtouch/COPYING.TXT"),
        ("SPIRV-Cross (in MoltenVK)", "https://github.com/KhronosGroup/SPIRV-Cross", "Apache-2.0", "Arm Limited, The Khronos Group and others", APACHE),
        ("SPIRV-Headers", "https://github.com/KhronosGroup/SPIRV-Headers", "MIT", "2015-2024 The Khronos Group", EXT + "spirv-headers/LICENSE"),
        ("SPIRV-Tools", "https://github.com/KhronosGroup/SPIRV-Tools", "Apache-2.0", "The Khronos Group, Google and others", APACHE),
        ("Teakra", "https://github.com/wwylele/teakra", "MIT", "2018 Weiyi Wang", EXT + "teakra/LICENSE"),
        ("Vulkan-Headers", "https://github.com/KhronosGroup/Vulkan-Headers", "Apache-2.0 or MIT", "2015-2023 The Khronos Group", APACHE),
        ("Vulkan Memory Allocator", "https://github.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator", "MIT", "2017-2025 Advanced Micro Devices", EXT + "vma/LICENSE.txt"),
        ("xxHash", "https://github.com/Cyan4973/xxHash", "BSD-2-Clause", "2012-2021 Yann Collet", EXT + "xxHash/LICENSE"),
        ("Zstandard", "https://github.com/facebook/zstd", "BSD-3-Clause (or GPL-2.0)", "Meta Platforms", EXT + "zstd/LICENSE"),
    ]),
    ("Code copied from other projects", [
        ("amiitool", "https://github.com/socram8888/amiitool", "MIT", "2017 socram8888", "MIT"),
        ("Anime4K", "https://github.com/bloc97/Anime4K", "MIT", "2019 bloc97", SRC + "video_core/host_shaders/texture_filtering/refine.frag"),
        ("Boost.Compute and Boost.Serialization parts", "https://www.boost.org", "BSL-1.0", "2013 Kyle Lutz; 2002 Robert Ramey; 2005 Matthias Troyer; 2019 Samuel Debionne, ESRF", EXT + "boost/LICENSE_1_0.txt"),
        ("CityHash", "https://github.com/google/cityhash", "MIT", "2011 Google", SRC + "common/cityhash.cpp"),
        ("ScaleForce", "https://github.com/BreadFish64/ScaleFish", "MIT", "2020 BreadFish64", SRC + "video_core/host_shaders/texture_filtering/scale_force.frag"),
        ("3GX plugin loader", "src/core/file_sys/plugin_3gx.cpp", "MIT", "2022 The Pixellizer Group", SRC + "core/file_sys/plugin_3gx.cpp"),
    ]),
    ("Fonts", [
        ("Noto Sans KR (glyphs of the Korean system font)", "https://fonts.google.com/noto/specimen/Noto+Sans+KR", "OFL-1.1", "see the text", EXT + "open_source_archives/NotoSansKR-OFL.txt"),
    ]),
]

EMULATORS = """| Project | License | Copyright |
|---|---|---|
| [AzaharPlus](https://github.com/AzaharPlus/AzaharPlus) | GPL-3.0-or-later | AzaharPlus contributors |
| [Azahar](https://github.com/azahar-emu/azahar) | GPL-3.0-or-later, many files GPL-2.0-or-later | Azahar Emulator Project |
| Citra | GPL-2.0-or-later | Citra Emulator Project |
| yuzu, [Dolphin](https://dolphin-emu.org), [PPSSPP](https://www.ppsspp.org), Gekko (single files) | GPL-2.0-or-later | their contributors |
| SkyEye and ARMulator (single files) | GPL-2.0-or-later | 2003 Skyeye Develop Group; 2012 Michael Kang; 1994 Advanced RISC Machines Ltd. |
"""

MIT = """Copyright (c) {}

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
associated documentation files (the "Software"), to deal in the Software without restriction,
including without limitation the rights to use, copy, modify, merge, publish, distribute,
sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial
portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT
LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."""


def read(path):
    with open(path, encoding="utf-8", errors="replace") as file:
        text = file.read()
    if path.startswith(SRC) and not path.endswith(".txt") or path.endswith(".h"):
        # Only the comment that ends the license.
        lines = []
        for line in text.splitlines():
            if line.strip() == "#pragma once" and not lines:
                continue
            if line.strip() and not line.startswith("//"):
                break
            lines.append(re.sub(r"^// ?", "", line))
        text = "\n".join(lines)
        start = max(text.find("MIT License"), 0) or max(text.find("Copyright 2022 The"), 0)
        end = re.search(r"DEALINGS IN\s+THE\s+SOFTWARE\.|unlicense\.org/>", text)
        assert end, path
        text = text[start:end.end()]
    return text.strip("\n").rstrip()


out = ["# Licenses", "",
       "Everything that is in NakGak EMU for iPhone and iPad. The app as a whole is distributed under the",
       "GNU General Public License, version 3 or any later version ([LICENSE.txt](LICENSE.txt)). Its source",
       "code is at <https://github.com/NakGak/AzaharPlus>.", "",
       "This file is made by `tools/make_licenses.py`.", "",
       "This product includes software developed by the OpenSSL Project for use in the OpenSSL Toolkit",
       "(<http://www.openssl.org/>), and cryptographic software written by Eric Young (eay@cryptsoft.com).", "",
       "## Emulator", "", EMULATORS]
texts = {}
for title, components in COMPONENTS:
    out += ["## " + title, "", "| Name | License | Copyright |", "|---|---|---|"]
    for name, url, license_name, holder, path in components:
        out.append(f"| [{name}]({url}) | {license_name} | {holder} |")
        text = MIT.format(holder) if path == "MIT" else read(path)
        texts.setdefault(text, []).append(name)
    out.append("")
out += ["## Other data", "",
        "The replacements for the system font of the other regions and for the list of bad words come from",
        "[citra_system_archives](https://github.com/B3n30/citra_system_archives), as included in Azahar.", "",
        "## License texts", "",
        "The text of the GNU General Public License, version 3, is in [LICENSE.txt](LICENSE.txt).", ""]
for text, names in texts.items():
    out += ["### " + ", ".join(names), "", "```text", text.replace("\t", "    "), "```", ""]
with open("THIRD-PARTY-LICENSES.md", "w", encoding="utf-8", newline="\n") as file:
    file.write("\n".join(line.rstrip() for line in "\n".join(out).splitlines()) + "\n")
