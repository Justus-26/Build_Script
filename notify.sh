#!/usr/bin/env bash

# ==============================================================================
# notify.sh — CREDENTIALS, TELEGRAM MESSAGE HELPERS, ERROR TRAP, STEP WRAPPER
# ==============================================================================

if [ -f "$(pwd)/.secrets.env" ]; then
  source "$(pwd)/.secrets.env"
  echo "✅ Loaded Telegram credentials"
else
  echo "⚠️ Telegram credentials file not found — notifications will be disabled."
fi
export TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
export TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-}"

get_wat_time() {
  TZ="Africa/Lagos" date +'%Y-%m-%d %H:%M:%S WAT'
}

tg_send() {
  progress_enabled || return 0
  _tg sendMessage \
    -d chat_id="${TELEGRAM_CHAT_ID}" \
    -d parse_mode=HTML \
    -d disable_web_page_preview=true \
    --data-urlencode "text=$1" >/dev/null 2>&1 || true
}

tg_send_file() {
  local FILE="$1" CAPTION="$2" SIZE
  [ -f "${FILE}" ] || { echo "⚠️ Not found: ${FILE}"; return 1; }
  progress_enabled || return 1
  SIZE="$(stat -c %s "${FILE}")"
  if [ "${SIZE}" -gt 52428800 ]; then
    tg_send "⚠️ <code>$(basename "${FILE}")</code> is over 50 MB, not sent to Telegram."
    return 1
  fi
  curl -sS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendDocument" \
    -F "chat_id=${TELEGRAM_CHAT_ID}" \
    -F "caption=${CAPTION}" \
    -F "document=@${FILE}" >/dev/null 2>&1 || true
}

# ---- Display helpers ----
CYAN="\033[1;36m"
BOLD="\033[1m"
RESET="\033[0m"

_center() {
  local text="$1" width="$2" len pad
  len=${#text}
  pad=$(( (width - len) / 2 ))
  (( pad < 0 )) && pad=0
  printf "%*s%s\n" "${pad}" "" "${text}"
}

banner() {
  local rom="$1" device="$2" branch="$3"
  local W=66

  clear 2>/dev/null || true
  echo -e "${CYAN}${BOLD}"
  cat <<'ART'

██████╗ ███████╗██████╗ ██████╗ ███████╗███████╗███████╗████████╗
██╔══██╗██╔════╝██╔══██╗██╔══██╗██╔════╝██╔════╝██╔════╝╚══██╔══╝
██║  ██║█████╗  ██████╔╝██████╔╝█████╗  █████╗  ███████╗   ██║
██║  ██║██╔══╝  ██╔══██╗██╔═══╝ ██╔══╝  ██╔══╝  ╚════██║   ██║
██████╔╝███████╗██║  ██║██║     ██║     ███████╗███████║   ██║
╚═════╝ ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝     ╚══════╝╚══════╝   ╚═╝

ART
  echo ""
  _center "built by Justus26 🔥" "${W}"
  echo ""

  local l1="ROM    : ${rom} (Android 17)"
  local l2="Device : ${device}"
  local l3="Branch : ${branch}"
  local info_w=0 l
  for l in "${l1}" "${l2}" "${l3}"; do (( ${#l} > info_w )) && info_w=${#l}; done

  local indent=$(( (W - info_w) / 2 ))
  (( indent < 0 )) && indent=0

  printf "%*s%s\n" "${indent}" "" "${l1}"
  printf "%*s%s\n" "${indent}" "" "${l2}"
  printf "%*s%s\n" "${indent}" "" "${l3}"
  echo ""
  echo -e "${RESET}"
}

section() {
  echo ""
  echo "====================================="
  echo " $1"
  echo "====================================="
}

cleanup() {
  local code=$?
  if [ "$code" -ne 0 ]; then
    echo "❌ Script aborted with exit code ${code}."
    progress_finish "❌ <b>Build failed</b>
Exit code: <code>${code}</code>
⏰ Failed at: $(get_wat_time)"
  fi
  progress_unlisten
}

run_step() {
  local name="$1"
  shift
  echo "--> Executing: ${name}..."
  progress_task "${name}"
  if ! "$@"; then
    echo "❌ Step failed: ${name}"
    progress_finish "❌ <b>Step failed:</b> $(printf '%s' "$name" | _esc)
⏰ Failed at: $(get_wat_time)"
    exit 1
  fi
}
