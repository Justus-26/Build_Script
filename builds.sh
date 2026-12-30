#!/usr/bin/env bash
# ==============================================================================
# builds.sh — ENTRY: first-tree build (compile_rom), then a second device tree
# build_second_tree. Uses the same shared libs as build_derpfest.sh.
# ==============================================================================
set -o pipefail

export TZ="Africa/Lagos"

# ---- CONFIG ----
export ROM_NAME="${ROM_NAME:-DerpFest}"
export DEVICE="${DEVICE:-violet}"
export BUILD_TYPE="${BUILD_TYPE:-user}"
export PROGRESS_DIR="${PROGRESS_DIR:-$HOME/progress}"
SECOND_TREE_URL="${SECOND_TREE_URL:-https://github.com/Justadeayo/device_xiaomi_violet}"
SECOND_TREE_BRANCH="${SECOND_TREE_BRANCH:-dev}"
SECOND_SF_PROJECT="${SECOND_SF_PROJECT:-justus-test-builds}"
SECOND_SF_ROM_DIR="${SECOND_SF_ROM_DIR:-Alt}"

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

# ---- SECOND TREE ----
build_second_tree() {
  banner "${ROM_NAME}" "${DEVICE}" "second tree"
  progress_start "${ROM_NAME} (Android 17) second tree" "${DEVICE}" "${PROGRESS_DIR}/build2.log"

  run_step "Cloning second device tree" bash -c \
    'rm -rf device/xiaomi/violet && git clone --depth 1 -b "$2" "$1" device/xiaomi/violet' \
    _ "${SECOND_TREE_URL}" "${SECOND_TREE_BRANCH}"

  progress_task "Setting up build environment"
  . build/envsetup.sh
  run_step "Selecting lunch target" lunch "lineage_${DEVICE}-cp2a-${BUILD_TYPE}"
  run_step "Cleaning previous output" make installclean

  export LC_ALL="C.UTF-8"
  export R8_MAX_HEAP_SIZE=8192M
  export NINJA_ARGS="-k 0"

  progress_task "Compiling second tree"
  local compile_start compile_time
  compile_start="$(date +%s)"
  BUILD_OK=0
  if m derp -j"${BUILD_JOBS}" 2>&1 | tee "${PROGRESS_DIR}/build2.log"; then
    BUILD_OK=1
  fi
  compile_time="$(_fmt $(( $(date +%s) - compile_start )))"

  SF_PROJECT="${SECOND_SF_PROJECT}"
  SF_ROM_DIR="${SECOND_SF_ROM_DIR}"
  upload_artifacts

  local status_line
  if [ "${BUILD_OK}" -eq 1 ]; then
    status_line="✅ <b>Second tree finished</b>"
  else
    status_line="❌ <b>Second tree failed</b>"
  fi
  progress_finish "${status_line}
⏱ Compile time: <code>${compile_time}</code>
📏 Size: <code>${ROM_SIZE}</code>
🔑 ${KEY_STATUS}
⏰ Finished at: $(get_wat_time)

${RESULT_LINE}"

  [ "${BUILD_OK}" -eq 1 ] || return 1
  return 0
}

# ---- RUN ----
check_deps
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

rc=0
compile_rom || rc=$?
build_second_tree || rc=$?
exit "${rc}"
