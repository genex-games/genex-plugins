"""Writes THIRD-PARTY-NOTICES.txt for one engine: the licence of every library compiled into it.

    python3 engines/notices.py <sd|trellis> <engine source folder> <output file>

Each library's licence comes from its own file, or from the comment in its source that carries it
(header-only libraries ship no separate file). A missing file or comment stops the build, so a
release never goes out without a notice it owes.
"""

import re
import sys
from pathlib import Path

# The standard MIT terms, for a library whose source states only "SPDX-License-Identifier: MIT".
MIT_TERMS = """Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE."""

STB = r"This software is available under 2 licenses"

# (library, path in the engine's source, where its licence is): "file" is the whole file,
# "comment:<pattern>" the /* */ comment holding the pattern, "spdx" the leading // comment plus
# the MIT terms. Only what the program links: the engines' servers, CUDA kernels and the WebP/WebM
# writers (built off) are left out.
LIBRARIES = {
    "sd": [
        ("ggml", "ggml/LICENSE", "file"),
        ("darts-clone", "thirdparty/LICENSE.darts_clone.txt", "file"),
        ("utf8proc", "thirdparty/utf8proc/LICENSE.md", "file"),
        ("Oniguruma", "thirdparty/oniguruma/COPYING", "file"),
        ("nlohmann/json", "thirdparty/json.hpp", "spdx"),
        ("miniz", "thirdparty/miniz.h", r"comment:Copyright 2013-2014 RAD Game Tools"),
        ("zip", "thirdparty/zip.c", r"comment:THE SOFTWARE IS PROVIDED"),
        ("stb", "thirdparty/stb_image.h", f"comment:{STB}"),
    ],
    "trellis": [
        ("ggml", "thirdparty/ggml/LICENSE", "file"),
        ("cgltf", "thirdparty/cgltf/LICENSE", "file"),
        ("Fast Quadric Mesh Simplification", "thirdparty/fqms/LICENSE.md", "file"),
        ("meshoptimizer", "thirdparty/meshoptimizer/LICENSE.md", "file"),
        ("xatlas", "thirdparty/xatlas/xatlas.cpp", r"comment:MIT License"),
        ("thekla_atlas and Fast-BVH, in xatlas", "thirdparty/xatlas/xatlas.cpp", r"comment:thekla_atlas"),
        ("stb", "thirdparty/stb/stb_image.h", f"comment:{STB}"),
    ],
}


def comment_holding(text: str, pattern: str) -> str:
    """The first /* ... */ comment in the text that contains the pattern."""
    for match in re.finditer(r"/\*.*?\*/", text, re.S):
        if re.search(pattern, match.group(0)):
            return match.group(0)
    raise ValueError(f"no comment holds {pattern!r}")


def spdx_notice(text: str) -> str:
    """The leading // comment (copyright and SPDX lines) with the MIT terms it names."""
    lines = []
    for line in text.splitlines():
        if not line.startswith("//"):
            break
        lines.append(line)
    header = "\n".join(lines)
    if "SPDX-License-Identifier: MIT" not in header:
        raise ValueError("no SPDX MIT line in the leading comment")
    return f"{header}\n\n{MIT_TERMS}"


def notice(source: Path, path: str, where: str) -> str:
    text = (source / path).read_text(encoding="utf-8", errors="replace")
    if where == "file":
        return text.strip()
    if where == "spdx":
        return spdx_notice(text)
    return comment_holding(text, where.removeprefix("comment:")).strip()


def main() -> None:
    engine, source, output = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
    sections = []
    for library, path, where in LIBRARIES[engine]:
        try:
            body = notice(source, path, where)
        except (OSError, ValueError) as error:
            sys.exit(f"{library}: no licence at {path} ({error})")
        sections.append(f"{'=' * 78}\n{library} ({path})\n{'=' * 78}\n\n{body}\n")
    intro = (
        "This program includes the following libraries, compiled in. Their licences follow.\n"
        "The program's own licence is in LICENSE beside this file.\n\n"
    )
    output.write_text(intro + "\n".join(sections), encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
