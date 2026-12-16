#!/bin/sh
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$repo_root"

if ! cyna_bin=$(command -v "${HAO_CYNA_BIN:-cyna}"); then
    echo 'Hao requires Cyna 0.9.3 on PATH or in HAO_CYNA_BIN' >&2
    exit 1
fi
required_cyna='cyna 0.9.3'
if ! installed_cyna=$("$cyna_bin" version 2>&1); then
    echo "Hao requires $required_cyna; could not run $cyna_bin" >&2
    exit 1
fi
if [ "$installed_cyna" != "$required_cyna" ]; then
    echo "Hao requires $required_cyna; found $installed_cyna" >&2
    exit 1
fi

sh build_deps.sh
"$cyna_bin" build .
"$cyna_bin" build cyna.lib.toml --output build/libhao-cyna-embed.a
sh tools/prepare_std_modules.sh
