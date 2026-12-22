#!/usr/bin/env bash

# ==============================================================================
# compile.sh — BUILD PIPELINE (sync, keys, lunch, make, upload, report)
# Sourced by the entry scripts after the other shared libs. compile_rom returns 0/1.
# ==============================================================================

REPO_MANIFEST_URL="https://github.com/DerpFest-AOSP/android_manifest"
REPO_MANIFEST_BRANCH="17"
MANIFEST_LOCAL_REPO="https://github.com/Justadeayo/Manifest.git"
MANIFEST_LOCAL_BRANCH="${MANIFEST_LOCAL_BRANCH:-main}"

OUT_DIR="out/target/product/${DEVICE}"
JOBS="${JOBS:-23}"
SYNC_JOBS="${SYNC_JOBS:-23}"
BUILD_JOBS="${BUILD_JOBS:-23}"
BUILD_LOG="${PROGRESS_DIR}/build.log"

compile_rom() {
  banner "${ROM_NAME}" "${DEVICE}" "${REPO_MANIFEST_BRANCH}"
  progress_start "${ROM_NAME} (Android 17) build" "${DEVICE}" "${BUILD_LOG}"

  run_step "Initializing repository" repo init -u "${REPO_MANIFEST_URL}" -b "${REPO_MANIFEST_BRANCH}" --git-lfs --depth=1
  rm -rf .repo/local_manifests
  run_step "Fetching local device manifests" git clone --depth=1 -b "${MANIFEST_LOCAL_BRANCH}" "${MANIFEST_LOCAL_REPO}" .repo/local_manifests
  run_step "Syncing sources" repo sync -c --force-sync --force-remove-dirty --no-tags --no-clone-bundle --prune -j"${SYNC_JOBS}"

  progress_task "Checking release keys"
  setup_signing_keys

  progress_task "Setting up build environment"
  . build/envsetup.sh
  run_step "Selecting lunch target" lunch "lineage_${DEVICE}-cp2a-${BUILD_TYPE}"
  run_step "Cleaning previous output" make installclean

  export LC_ALL="C.UTF-8"
  export R8_MAX_HEAP_SIZE=8192M
  export NINJA_ARGS="-k 0"

  progress_task "Compiling"
  local compile_start compile_time
  compile_start="$(date +%s)"
  BUILD_OK=0
  if m derp -j"${BUILD_JOBS}" 2>&1 | tee "${BUILD_LOG}"; then
    BUILD_OK=1
  fi
  compile_time="$(_fmt $(( $(date +%s) - compile_start )))"

  upload_artifacts

  echo "ROM LINK: ${ROM_LINK}"
  echo "ROM SHA: ${ROM_SHA}"

  local status_line
  if [ "${BUILD_OK}" -eq 1 ]; then
    status_line="✅ <b>Build finished</b>"
  else
    status_line="❌ <b>Build failed</b>"
  fi

  progress_finish "${status_line}
⏱ Compile time: <code>${compile_time}</code>
📏 Size: <code>${ROM_SIZE}</code>
🔑 ${KEY_STATUS}
🧰 Recovery: ${RECOVERY_LINK:-not uploaded}
⏰ Finished at: $(get_wat_time)

${RESULT_LINE}"

  [ "${BUILD_OK}" -eq 1 ] || return 1
  if [ "${SKIP_UPLOAD:-0}" != "1" ] && [ -z "${ROM_LINK}" ] && [ -z "${GOFILE_LINK}" ]; then
    return 1
  fi
  return 0
}
