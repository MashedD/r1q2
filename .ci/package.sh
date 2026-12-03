#!/usr/bin/env bash
# Build r1q2 and pack it for release.
#
# Usage: .ci/package.sh lin64|win32|win64 OUTPUT-DIR
#
# VER names the package; it defaults to the short commit hash.
set -Eeuo pipefail

target=${1:?target} out=${2:?output directory}
mkdir -p "$out"
out=$(realpath -- "$out")
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
name=r1q2-${VER:-$(git rev-parse --short HEAD)}-$target

case $target in
lin64) files=(client/r1q2 r1q2ded/r1q2ded ref_gl/ref_gl.so) game=gamex86_64.so ;;
win32) files=(client/r1q232.exe r1q2ded/r1q2ded32.exe ref_gl/ref_gl.dll) game=gamex86.dll ;;
win64) files=(client/r1q2.exe r1q2ded/r1q2ded.exe ref_gl/ref_gl.dll) game=gamex86_64.dll ;;
*) echo "unknown target: $target" >&2; exit 2 ;;
esac

# Objects of different targets share the same directories.
./clean.sh
"./build-$target.sh"

stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
mkdir -p "$stage/$name/baseq2"
cp "${files[@]/#/binaries/}" README.md readme.txt "$stage/$name/"
cp "binaries/game/$game" "$stage/$name/baseq2/"

if [[ $target == lin64 ]]; then
    strip "$stage/$name"/{r1q2,r1q2ded,ref_gl.so} "$stage/$name/baseq2/$game"
    # The Makefile silently drops PulseAudio when libpulse is missing.
    readelf -d "$stage/$name/r1q2" | grep -q 'libpulse\.so' || { echo "r1q2 was built without PulseAudio" >&2; exit 1; }
    tar -C "$stage" --owner=0 --group=0 -czf "$out/$name.tar.gz" "$name"
else
    # libpng and libjpeg-turbo are linked in statically and need their licenses shipped;
    # zlib is too, but its license does not require that for binaries.
    mkdir "$stage/$name/licenses"
    for lib in libpng libjpeg-turbo; do
        cp -rL "/usr/share/licenses/mingw${target#win}-$lib" "$stage/$name/licenses/$lib"
    done
    host=i686-w64-mingw32
    [[ $target == win32 ]] || host=x86_64-w64-mingw32
    # Only DLLs that come with Windows may be needed.
    imports=$(find "$stage/$name" \( -name '*.exe' -o -name '*.dll' \) -exec "$host-objdump" -p {} + | sed -n 's/.*DLL Name: //p' | sort -fu)
    if grep -iE '^(lib|zlib)' <<<"$imports"; then
        echo "the DLLs above are not part of Windows" >&2
        exit 1
    fi
    (cd "$stage" && zip -qr "$out/$name.zip" "$name")
fi
