#!/bin/sh
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
deps="$repo_root/.deps"
install="$deps/install"
mkdir -p "$deps" "$install/include" "$install/lib"

sha256_file() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | cut -d ' ' -f 1
    elif command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | cut -d ' ' -f 1
    else
        python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
    fi
}

fetch_source() {
    name=$1
    url=$2
    expected=$3
    archive="$deps/$name.tar.gz"
    source="$deps/$name"
    if [ ! -f "$archive" ]; then
        curl --fail --location --retry 3 --silent --show-error "$url" -o "$archive.tmp"
        mv "$archive.tmp" "$archive"
    fi
    actual=$(sha256_file "$archive")
    if [ "$actual" != "$expected" ]; then
        echo "Checksum mismatch for $name: $actual" >&2
        exit 1
    fi
    if [ ! -d "$source" ]; then
        mkdir "$source"
        tar -xzf "$archive" -C "$source" --strip-components=1
    fi
}

fetch_source quickjs \
    https://github.com/quickjs-ng/quickjs/archive/refs/tags/v0.13.0.tar.gz \
    13ed1d22cd4b2b693a94a234e752d1ea6a0064434a740031ff90439679257c6c
fetch_source libuv \
    https://dist.libuv.org/dist/v1.51.0/libuv-v1.51.0.tar.gz \
    5f0557b90b1106de71951a3c3931de5e0430d78da1d9a10287ebc7a3f78ef8eb

if ! grep -q 'JS_SetJobContextHooks' "$deps/quickjs/quickjs.h"; then
    patch -d "$deps/quickjs" -p1 < "$repo_root/patches/quickjs-job-context.patch"
    rm -f "$install/lib/libquickjs.a"
fi

if [ ! -f "$install/lib/libquickjs.a" ]; then
    mkdir -p "$deps/quickjs-objects"
    for source in quickjs libregexp libunicode dtoa; do
        cc -O2 -std=gnu11 -fwrapv -D_GNU_SOURCE '-DCONFIG_VERSION="0.13.0"' \
            -I "$deps/quickjs" -c "$deps/quickjs/$source.c" \
            -o "$deps/quickjs-objects/$source.o"
    done
    ar rcs "$install/lib/libquickjs.a" "$deps/quickjs-objects"/*.o
    cp "$deps/quickjs/quickjs.h" "$install/include/quickjs.h"
    cp "$deps/quickjs/quickjs-libc.h" "$install/include/quickjs-libc.h"
fi

if [ ! -f "$install/lib/libuv.a" ]; then
    case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*)
            # Build libuv with the MinGW compiler that Cyna links with. An
            # MSVC-built archive records `/DEFAULTLIB:OLDNAMES`, and lld-link
            # fails on it because GNU linkers have no OLDNAMES import library.
            mingw_bin=
            for candidate in /c/msys64/mingw64/bin /mingw64/bin /mingw32/bin; do
                if [ -x "$candidate/cc" ] && [ -x "$candidate/ar" ]; then
                    mingw_bin=$candidate
                    break
                fi
            done
            [ -n "$mingw_bin" ] || {
                echo "MinGW cc and ar are required to build libuv on Windows" >&2
                exit 1
            }
            mingw_cc=$mingw_bin/cc
            mingw_ar=$mingw_bin/ar
            uv_objects="$deps/libuv-objects"
            rm -rf "$uv_objects"
            mkdir -p "$uv_objects"
            for source in "$deps"/libuv/src/*.c "$deps"/libuv/src/win/*.c; do
                "$mingw_cc" -O2 -c "$source" \
                    -I "$deps/libuv/include" -I "$deps/libuv/src" \
                    -DWIN32_LEAN_AND_MEAN -D_WIN32_WINNT=0x0A00 \
                    -D_CRT_DECLARE_NONSTDC_NAMES=0 \
                    -o "$uv_objects/$(basename "$source" .c).o"
            done
            "$mingw_ar" rcs "$install/lib/libuv.a" "$uv_objects"/*.o
            rm -rf "$uv_objects"
            rm -f "$install/lib/libuv.lib" "$install/lib/uv.lib"
            mkdir -p "$install/include/uv"
            cp "$deps"/libuv/include/uv/*.h "$install/include/uv/"
            cp "$deps"/libuv/include/uv.h "$install/include/uv.h"
            ;;
        *)
            cmake -S "$deps/libuv" -B "$deps/libuv-build" \
                -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$install" \
                -DLIBUV_BUILD_SHARED=OFF -DLIBUV_BUILD_TESTS=OFF -DLIBUV_BUILD_BENCH=OFF
            cmake --build "$deps/libuv-build" --parallel --config Release
            cmake --install "$deps/libuv-build" --config Release
            ;;
    esac
    if [ -f "$install/lib/libuv.lib" ] && [ ! -f "$install/lib/uv.lib" ]; then
        cp "$install/lib/libuv.lib" "$install/lib/uv.lib"
    fi
fi

transpiler_target_args=
transpiler_output=
case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
        # Cyna links Windows builds with MinGW (x86_64-pc-windows-gnu). A
        # default MSVC Rust build imports ucrt symbols such as
        # `__declspec(dllimport) _snwprintf_s`, which the GNU linker cannot
        # resolve.
        rust_target=x86_64-pc-windows-gnu
        if command -v rustup >/dev/null 2>&1; then
            rustup target add "$rust_target" >/dev/null
        fi
        transpiler_target_args="--target $rust_target"
        transpiler_output="${CARGO_TARGET_DIR:-$repo_root/libs/transpiler/target}/$rust_target/release"
        ;;
esac
cargo build --release --locked $transpiler_target_args \
    --manifest-path "$repo_root/libs/transpiler/Cargo.toml"
if [ -n "$transpiler_output" ]; then
    mkdir -p "$repo_root/libs/transpiler/target/release"
    cp "$transpiler_output/libhao_transpiler.a" \
        "$repo_root/libs/transpiler/target/release/libhao_transpiler.a"
fi
