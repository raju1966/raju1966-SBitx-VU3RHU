#!/bin/bash
# =====================================================================
#  Builds and installs libcodec2 on the radio.
#
#  NOTHING IS DOWNLOADED. The codec2 source ships beside this script as
#  codec2-main.zip, and the build needs nothing but gcc, make and unzip,
#  all of which an sBitx already has.
#
#  codec2's own build uses cmake. A stock sBitx has no cmake, and getting
#  one means apt -- which on Raspbian Buster means first repairing
#  sources.list for the archive's move to legacy.raspbian.org in Nov 2025,
#  and then needing a working internet connection. That was the one step
#  in this package that could leave somebody stranded.
#
#  So the default build does not use cmake at all. See codec2-nocmake/.
#  cmake is only tried if that fails, and only as a fallback.
#
#  Run once:   bash build_codec2.sh
# =====================================================================
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"

for t in gcc make unzip; do
  command -v $t >/dev/null || { echo "MISSING: $t  (install it with: sudo apt-get install $t)"; exit 1; }
done

# ---- the codec2 source ---------------------------------------------------
ZIP=""
for z in "$HERE/codec2-main.zip" "$HERE/../freedv/codec2-main.zip" \
         "$HERE/../codec2-main.zip" "$HOME/sbitx/freedv/codec2-main.zip"; do
  [ -f "$z" ] && { ZIP="$z"; break; }
done
W="$HOME/codec2_src"
rm -rf "$W"; mkdir -p "$W"
if [ -n "$ZIP" ]; then
  echo "Using the codec2 source that came with this package."
  unzip -q "$ZIP" -d "$W"
  SRC="$W/codec2-main"
else
  echo "No bundled codec2 source found - falling back to a download."
  command -v git >/dev/null || { echo "!!! git is not installed and the bundled source is missing."; exit 1; }
  git clone --depth 1 -b 1.2.0 https://github.com/drowe67/codec2.git "$W/codec2-main" \
    || git clone --depth 1 https://github.com/drowe67/codec2.git "$W/codec2-main"
  SRC="$W/codec2-main"
fi
[ -f "$SRC/CMakeLists.txt" ] || { echo "!!! codec2 source is not where it should be ($SRC)"; exit 1; }

verify () {
  [ -f /usr/local/include/codec2/freedv_api.h ] || [ -f /usr/include/codec2/freedv_api.h ]
}

# ---- 1. the plain make build, which needs no cmake -----------------------
NOCMAKE="$HERE/codec2-nocmake"
if [ -f "$NOCMAKE/Makefile" ]; then
  echo
  echo "Building libcodec2 with make (no cmake needed). A few minutes."
  echo
  if ( cd "$NOCMAKE" && make clean >/dev/null 2>&1; \
       cd "$NOCMAKE" && make CODEC2_SRC="$SRC" -j2 && sudo make CODEC2_SRC="$SRC" install ); then
    sudo ldconfig || true
    if verify; then echo; echo "codec2 installed OK (plain make, no cmake)"; exit 0; fi
    echo "!!! make build finished but the headers are not installed - trying cmake instead."
  else
    echo "!!! the plain make build failed - trying cmake instead."
  fi
fi

# ---- 2. fallback: the project's own cmake build --------------------------
echo
echo "Falling back to codec2's cmake build."
CMAKE=""
cmake_ok () { [ -x "$1" ] && "$1" --version >/dev/null 2>&1; }
for c in /usr/bin/cmake /usr/local/bin/cmake "$HOME/.local/bin/cmake"; do
  if cmake_ok "$c"; then CMAKE="$c"; break; fi
done

if [ -z "$CMAKE" ]; then
  echo "No working cmake found - trying to install one. This needs the internet."
  # Buster's Raspbian archive moved to legacy.raspbian.org in Nov 2025.
  # Repair the mirror first, otherwise apt 404s.
  sudo sed -i.sbitx-bak \
    -e 's|mirror[^ ]*archive\.raspbian\.org/archive/raspbian|legacy.raspbian.org/raspbian|' \
    -e 's|raspbian\.raspberrypi\.org/raspbian|legacy.raspbian.org/raspbian|' \
    -e 's|archive\.raspbian\.org/raspbian|legacy.raspbian.org/raspbian|' \
    /etc/apt/sources.list 2>/dev/null || true
  sudo apt-get update  || true
  sudo apt-get install -y cmake || true
  cmake_ok /usr/bin/cmake && CMAKE=/usr/bin/cmake
fi

if [ -z "$CMAKE" ]; then
  # Recent pip cmake builds link libssl.so.3; Buster has libssl1.1, so they
  # install and then die on startup. Pinned below 4 for that reason.
  echo "apt cmake unavailable - trying pip."
  pip3 install --user "cmake<4" || true
  cmake_ok "$HOME/.local/bin/cmake" && CMAKE="$HOME/.local/bin/cmake"
fi

[ -z "$CMAKE" ] && { echo "!!! No working cmake, and the plain make build did not succeed either."; exit 1; }

echo "Using cmake: $CMAKE"
"$CMAKE" --version | head -1
mkdir -p "$SRC/build_linux" && cd "$SRC/build_linux"
"$CMAKE" .. -DCMAKE_BUILD_TYPE=Release
make -j2
sudo make install
sudo ldconfig

if verify; then
  echo "codec2 installed OK (cmake)"
else
  echo "!!! codec2 built but freedv_api.h is not where it should be."
  echo "    Looked in /usr/local/include/codec2 and /usr/include/codec2."
  exit 1
fi
