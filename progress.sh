#!/usr/bin/env bash
PROGRESS_DIR="${PROGRESS_DIR:-$HOME/progress}"
PROGRESS_TICK="${PROGRESS_TICK:-15}"
PROGRESS_SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

progress_enabled() {
  [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ]
}

# Banner: assets/banners/<rom>-<device>.jpg in the repo (e.g. derpfest-violet.jpg).
# Downloaded to LIB_DIR on first use. When present, the progress message is a photo
# and the status text is its caption. Missing banner -> plain text message.
_banner_url() {
  local name
  name="$(printf '%s' "${ROM_NAME:-DerpFest}" | tr '[:upper:]' '[:lower:]')-${DEVICE:-violet}.jpg"
  echo "${RAW_BASE:-https://raw.githubusercontent.com/justus-26/build_script/refs/heads/main}/assets/banners/${name}"
}

banner_file() {
  local url dest
  url="$(_banner_url)"
  dest="${LIB_DIR:-/tmp/build-libs}/$(basename "$url")"
  if [ ! -s "$dest" ]; then
    mkdir -p "$(dirname "$dest")"
    curl -fsSL -o "$dest" "$url" 2>/dev/null || { rm -f "$dest"; return 1; }
  fi
  echo "$dest"
}

_tg() {
  local method=$1; shift
  curl -sf --max-time 40 -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN:-}/${method}" "$@"
}

_esc() {
  sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

_fmt() {
  local s=$1
  printf '%dh %dm %ds' $(( s / 3600 )) $(( (s % 3600) / 60 )) $(( s % 60 ))
}

_keyboard() {
  if [ -n "$1" ]; then
    jq -cn --arg d "refresh:$1" '{inline_keyboard:[[{text:"🔄 Refresh",callback_data:$d}]]}'
  else
    echo '{"inline_keyboard":[]}'
  fi
}

progress_render() {
  if [ -f "$PROGRESS_DIR/final" ]; then
    cat "$PROGRESS_DIR/final"
    return 0
  fi
  local started elapsed task title device logf pct last
  started=$(cat "$PROGRESS_DIR/started" 2>/dev/null || date +%s)
  elapsed=$(( $(date +%s) - started ))
  task=$(cat "$PROGRESS_DIR/task" 2>/dev/null || echo "Starting")
  title=$(cat "$PROGRESS_DIR/title" 2>/dev/null)
  device=$(cat "$PROGRESS_DIR/device" 2>/dev/null)
  logf=$(cat "$PROGRESS_DIR/log" 2>/dev/null)
  pct=""
  last=""
  if [ -n "$logf" ] && [ -f "$logf" ]; then
    pct=$(grep -o '\[ *[0-9]*% [0-9]*/[0-9]*\]' "$logf" | tail -n 1)
    last=$(tail -n 1 "$logf" | cut -c1-110)
  fi
  cat <<EOT
<b>$(printf '%s' "$title" | _esc)</b>
⚙️ <b>Task:</b> $(printf '%s' "$task" | _esc)

📱 Device: <code>$(printf '%s' "$device" | _esc)</code>
📊 Progress: $(printf '%s' "${pct:-n/a}" | _esc)
🕛 Elapsed: $(_fmt "$elapsed")

🖥 <b>System</b>
⚙️ CPU load: $(cut -d' ' -f1 /proc/loadavg) (cores: $(nproc))
💾 RAM: $(free -m | awk '/^Mem:/{printf "%s / %s MB", $3, $2}')
📁 Disk: $(df -h / | awk 'NR==2{printf "%s free of %s", $4, $2}')
⏳ Uptime: $(_fmt "$(cut -d. -f1 /proc/uptime)")

📝 Last line: $(printf '%s' "$last" | _esc)
⏰ Updated: $(TZ=Africa/Lagos date +'%Y-%m-%d %H:%M:%S WAT')
EOT
}

progress_push() {
  progress_enabled || return 0
  local id run kb text
  id=$(cat "$PROGRESS_DIR/msg_id" 2>/dev/null)
  [ -n "$id" ] || return 0
  run=$(cat "$PROGRESS_DIR/run_id" 2>/dev/null)
  if [ -f "$PROGRESS_DIR/final" ]; then
    kb=$(_keyboard "")
  else
    kb=$(_keyboard "$run")
  fi
  text=$(progress_render)
  if [ "$(cat "$PROGRESS_DIR/mode" 2>/dev/null)" = "photo" ]; then
    _tg editMessageCaption \
      --form-string chat_id="${TELEGRAM_CHAT_ID}" \
      --form-string message_id="$id" \
      --form-string parse_mode=HTML \
      --form-string caption="${text}" \
      --form-string reply_markup="${kb}" >/dev/null 2>&1 || true
  else
    _tg editMessageText \
      -d chat_id="${TELEGRAM_CHAT_ID}" \
      -d message_id="$id" \
      -d parse_mode=HTML \
      -d disable_web_page_preview=true \
      --data-urlencode "text=${text}" \
      --data-urlencode "reply_markup=${kb}" >/dev/null 2>&1 || true
  fi
}

progress_start() {
  progress_enabled || return 0
  mkdir -p "$PROGRESS_DIR"
  printf '%s\n' "$1" > "$PROGRESS_DIR/title"
  printf '%s\n' "$2" > "$PROGRESS_DIR/device"
  printf '%s\n' "$3" > "$PROGRESS_DIR/log"
  printf '%s\n' "Starting" > "$PROGRESS_DIR/task"
  date +%s > "$PROGRESS_DIR/started"
  rm -f "$PROGRESS_DIR/final" "$PROGRESS_DIR/msg_id"
  printf '%s-%s\n' "${GITHUB_RUN_ID:-$(date +%s)}" "${GITHUB_RUN_ATTEMPT:-1}" > "$PROGRESS_DIR/run_id"
  local resp banner
  resp=""
  banner=$(banner_file 2>/dev/null || true)
  if [ -n "$banner" ]; then
    echo "progress: banner $banner, sending as photo" >&2
    resp=$(_tg sendPhoto \
      --form-string chat_id="${TELEGRAM_CHAT_ID}" \
      --form-string parse_mode=HTML \
      -F photo=@"$banner" \
      --form-string caption="$(progress_render)" \
      --form-string reply_markup="$(_keyboard "$(cat "$PROGRESS_DIR/run_id")")") && echo photo > "$PROGRESS_DIR/mode" \
      || { echo "progress: photo send failed, falling back to text" >&2; resp=""; }
  else
    echo "progress: no banner for ${ROM_NAME:-?}-${DEVICE:-?}, sending text" >&2
  fi
  if [ -z "$resp" ]; then
    echo text > "$PROGRESS_DIR/mode"
    resp=$(_tg sendMessage \
      -d chat_id="${TELEGRAM_CHAT_ID}" \
      -d parse_mode=HTML \
      -d disable_web_page_preview=true \
      --data-urlencode "text=$(progress_render)" \
      --data-urlencode "reply_markup=$(_keyboard "$(cat "$PROGRESS_DIR/run_id")")") || {
        echo "warning: progress message not sent" >&2
        return 0
      }
  fi
  jq -r '.result.message_id' <<<"$resp" > "$PROGRESS_DIR/msg_id"
  progress_listen
}

progress_task() {
  mkdir -p "$PROGRESS_DIR"
  printf '%s\n' "$1" > "$PROGRESS_DIR/task"
  progress_push
}

progress_listen() {
  progress_enabled || return 0
  setsid nohup bash "$PROGRESS_SELF" _loop > "$PROGRESS_DIR/listener.log" 2>&1 < /dev/null &
  echo $! > "$PROGRESS_DIR/listener.pid"
}

progress_unlisten() {
  if [ -f "$PROGRESS_DIR/listener.pid" ]; then
    kill "$(cat "$PROGRESS_DIR/listener.pid")" 2>/dev/null || true
    rm -f "$PROGRESS_DIR/listener.pid"
  fi
  return 0
}

progress_finish() {
  progress_unlisten
  progress_enabled || return 0
  [ -f "$PROGRESS_DIR/msg_id" ] || return 0
  [ -f "$PROGRESS_DIR/final" ] && return 0
  local elapsed
  elapsed=$(( $(date +%s) - $(cat "$PROGRESS_DIR/started") ))
  {
    echo "<b>$(cat "$PROGRESS_DIR/title" | _esc)</b>"
    echo ""
    echo "$1"
    echo ""
    echo "📱 Device: <code>$(cat "$PROGRESS_DIR/device" | _esc)</code>"
    echo "🕛 Total time: $(_fmt "$elapsed")"
  } > "$PROGRESS_DIR/final"
  progress_push
}

_loop() {
  progress_enabled || exit 0
  local offset=0 last now resp u id data cbid run
  last=$(date +%s)
  while [ ! -f "$PROGRESS_DIR/final" ]; do
    resp=$(curl -s --max-time 35 "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/getUpdates?timeout=20&offset=${offset}&allowed_updates=%5B%22callback_query%22%5D") || resp=""
    run=$(cat "$PROGRESS_DIR/run_id" 2>/dev/null)
    while IFS= read -r u; do
      [ -n "$u" ] || continue
      id=$(jq -r '.update_id' <<<"$u")
      offset=$(( id + 1 ))
      data=$(jq -r '.callback_query.data // empty' <<<"$u")
      [ "$data" = "refresh:${run}" ] || continue
      cbid=$(jq -r '.callback_query.id' <<<"$u")
      _tg answerCallbackQuery -d callback_query_id="$cbid" -d text="Refreshed" >/dev/null 2>&1 || true
      progress_push
      last=$(date +%s)
    done < <(jq -c '.result[]?' <<<"$resp" 2>/dev/null)
    now=$(date +%s)
    if [ $(( now - last )) -ge "$PROGRESS_TICK" ]; then
      progress_push
      last=$now
    fi
  done
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    _loop) _loop ;;
    *) echo "progress.sh is a library. Source it from compile.sh." >&2; exit 2 ;;
  esac
fi
