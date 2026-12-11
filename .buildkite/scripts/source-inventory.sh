#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

git fetch --no-tags --depth=1 origin legacy:refs/remotes/origin/legacy
python3 test/port/source_inventory.py
