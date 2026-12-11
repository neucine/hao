#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

export PATH="$HOME/.bun/bin:/opt/homebrew/bin:$PATH"

bun x tsc@5.5.4 -p tsconfig.json --pretty false
bun x tsc@5.5.4 -p test/types/tsconfig.json --pretty false
cc -Iinclude -c examples/native-addon/native.c -o /tmp/hao-addon-example.o
printf '#include "addon.h"\n_Static_assert(JS_ADDON_ABI_VERSION == 4, "addon ABI version");\n' \
  | cc -Iinclude -x c -c -o /tmp/hao-addon-header.o -
printf '#include "hao.h"\n_Static_assert(HAO_EMBED_ABI_VERSION == 5, "embed ABI version");\n' \
  | cc -Iinclude -x c -c -o /tmp/hao-embed-header.o -
sh -n build.sh
sh -n build_deps.sh
sh -n test/port/smoke.sh
