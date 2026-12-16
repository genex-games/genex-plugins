# Local engines

Genex's bundled "Local AI game dev tools" plugin makes pictures and 3D models on a person's own
computer with two open-source engines. Neither publishes builds that fit it: stable-diffusion.cpp's
Mac build runs on the CPU only, and its Linux build needs Ubuntu 24.04 or newer; trellis.cpp has no
Mac build, saves WebP textures by default and has no `--version`. So this repository builds both.

| Engine | Source | Licence | Graphics |
| --- | --- | --- | --- |
| `sd-cli` (pictures) | [leejet/stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) at `786ac39b` (master-1239) | MIT | Metal on Mac, Vulkan on Windows and Linux |
| `trellis-cli` (3D) | [pwilkin/trellis.cpp](https://github.com/pwilkin/trellis.cpp) at `7c600c64`, plus [a `--version` flag](trellis-cli-version.patch) | MIT | the same |

`build.sh` builds one engine for one computer (`darwin-arm64`, `win32-x64`, `linux-x64`), statically,
so the program runs from its own folder inside Genex's job sandbox, and checks its version and
libraries. Each archive holds `bin/` with the program, its licence (`LICENSE`) and
`THIRD-PARTY-NOTICES.txt`, the licences of every library compiled into it, which
[`notices.py`](notices.py) collects from the source and which the build refuses to ship without.

The model weights are not built here: the plugin downloads them from Hugging Face at pinned commits,
with their SHA-256, beside the engine.

## Releasing

1. Change the commits in `build.sh` in a pull request (for trellis.cpp also `TRELLIS_VERSION`, the
   release its `--version` prints), and the libraries in `notices.py` if the engine links new ones.
   The "Local engines" workflow builds all six.
2. After it merges, run the workflow on `main` with **publish** (a run on any other branch never
   releases). It creates the release `engines-<run number>` with the six archives and `pins.json`,
   as a draft until every file is uploaded.
3. In genex-desktop, copy each archive's facts from `pins.json` into
   `src/plugins/local-gen/plugin.json` (the runtime's `installs`), with the release asset's URL, and
   test a download on each system before merging.

A release is never replaced: a new build is a new release and new pins, so Genex keeps checking
every download against the digest it was reviewed with.
