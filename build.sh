#!/usr/bin/env bash
# ==============================================================================
# build.sh — ENTRY: same build as build_derpfest.sh, kept for existing callers
# ==============================================================================
set -o pipefail

export TZ="Africa/Lagos"

# ---- CONFIG ----
export ROM_NAME="${ROM_NAME:-DerpFest}"
export DEVICE="${DEVICE:-violet}"
export BUILD_TYPE="${BUILD_TYPE:-user}"
export PROGRESS_DIR="${PROGRESS_DIR:-$HOME/progress}"

# ---- SHARED LIBS — fetched from the repo at runtime, sourced in order ----
RAW_BASE="${RAW_BASE:-https://raw.githubusercontent.com/justus-26/build_script/refs/heads/main}"
LIB_DIR="${LIB_DIR:-/tmp/build-libs}"
mkdir -p "${LIB_DIR}"

fetch_lib() {
  local name="$1" dest="${LIB_DIR}/$1"
  if ! curl -fsSL -o "${dest}" "${RAW_BASE}/${name}"; then
    echo "❌ Could not download ${name} — aborting." >&2
    exit 1
  fi
  [ -s "${dest}" ] || { echo "❌ ${name} downloaded empty — aborting." >&2; exit 1; }
  source "${dest}"
}

fetch_lib "deps.sh"
fetch_lib "notify.sh"
fetch_lib "progress.sh"
fetch_lib "keys.sh"
fetch_lib "upload.sh"
fetch_lib "compile.sh"

# ---- RUN ----
check_deps
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

compile_rom
exit $?
