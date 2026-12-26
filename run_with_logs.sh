#!/usr/bin/env bash
# ==============================================================================
# run_with_logs.sh — runs one build entry script unchanged, saves the full log,
# and sends it to the Telegram chat in .secrets.env when the run ends.
#
# Usage (from the build folder, with .secrets.env in it):
#   bash run_with_logs.sh                      # build_derpfest.sh
#   bash run_with_logs.sh build.sh             # build.sh
#   bash run_with_logs.sh builds.sh            # builds.sh (both trees)
# Or without saving anything first:
#   curl -sLS RAW/run_with_logs.sh | bash -s -- builds.sh
# The target is downloaded from the repo if it is not in this folder.
# ==============================================================================

TARGET="${1:-build_derpfest.sh}"
RAW_BASE="${RAW_BASE:-https://raw.githubusercontent.com/Justadeayo/build_script/refs/heads/main}"
BUILD_SCRIPT="${BUILD_SCRIPT:-$(pwd)/${TARGET}}"
LOG_FILE="$(pwd)/build-$(date +%Y%m%d-%H%M%S).log"
SPLIT_SIZE=45M   # Telegram bot uploads are capped at 50 MB per file

case "${TARGET}" in
  build.sh|builds.sh|build_derpfest.sh) ;;
  *) echo "❌ Unknown target '${TARGET}'. Use build.sh, builds.sh or build_derpfest.sh."; exit 2 ;;
esac

# Fetch the target from the repo if it isn't in this folder yet
if [ ! -f "${BUILD_SCRIPT}" ]; then
  echo "--> ${TARGET} not found here, downloading from the repo..."
  curl -fsSL -o "${BUILD_SCRIPT}" "${RAW_BASE}/${TARGET}" \
    || { echo "❌ Could not download ${TARGET}."; exit 2; }
fi

# Load Telegram credentials (TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID)
if [ -f "$(pwd)/.secrets.env" ]; then
  source "$(pwd)/.secrets.env"
else
  echo "⚠️ .secrets.env not found — the log will be saved but not sent to Telegram."
fi

tg_doc() {
  local file="$1" caption="$2"
  [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ] || return 1
  curl -sS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendDocument" \
    -F "chat_id=${TELEGRAM_CHAT_ID}" \
    -F "caption=${caption}" \
    -F "document=@${file}" >/dev/null
}

send_log() {
  local rc="$1" status tmpdir gz part i total

  if [ "${rc}" -eq 0 ]; then status="✅ Build finished successfully"
  else status="❌ Build failed (exit code ${rc})"; fi

  [ -s "${LOG_FILE}" ] || { echo "⚠️ Log file is empty, nothing to send."; return 0; }

  tmpdir="$(mktemp -d)"
  gz="${tmpdir}/$(basename "${LOG_FILE}").gz"
  gzip -c "${LOG_FILE}" > "${gz}"

  # Split into Telegram-sized parts if needed
  split -b "${SPLIT_SIZE}" -d -a 2 "${gz}" "${tmpdir}/part."
  total=$(ls "${tmpdir}"/part.* | wc -l)
  base="$(basename "${LOG_FILE}" .log)"

  i=0
  for part in "${tmpdir}"/part.*; do
    i=$((i + 1))
    if [ "${total}" -eq 1 ]; then
      name="${base}.log.gz"
    else
      name="${base}.part$(printf '%02d' "${i}")of$(printf '%02d' "${total}").log.gz"
    fi
    mv "${part}" "${tmpdir}/${name}"
    tg_doc "${tmpdir}/${name}" "${status}
📄 Log part ${i}/${total}
⏰ $(TZ=Africa/Lagos date +'%Y-%m-%d %H:%M:%S WAT')" \
      || echo "⚠️ Could not send log part ${i}/${total} to Telegram."
  done

  rm -rf "${tmpdir}"
}

echo "=== Running ${TARGET} — log: ${LOG_FILE} ==="

# Run the build script, showing output on screen and writing it to the log
bash "${BUILD_SCRIPT}" 2>&1 | tee -a "${LOG_FILE}"
RC=${PIPESTATUS[0]}

echo "=== ${TARGET} exited with code ${RC} ==="
send_log "${RC}"
exit "${RC}"
