#!/usr/bin/env bash

# ==============================================================================
# upload.sh — SOURCEFORGE UPLOAD, OTA MANIFEST, ARTIFACT DISPATCH
# ==============================================================================

SF_USER="${SF_USER:-justus-26}"
SF_PROJECT="${SF_PROJECT:-derp-violet}"
SF_RECOVERY_DIR="${SF_RECOVERY_DIR:-recovery-derp}"
SF_ROM_DIR="${SF_ROM_DIR:-}"
SF_KEY="${SF_KEY:-$(pwd)/.ssh/sourceforge_ed25519}"

sf_upload() {
  local FILE="$1" SUB="${2:-}" FNAME DEST_DIR SSH DEST URL CODE i
  [ -n "${SF_USER:-}" ] || { echo "❌ SF_USER is not set" >&2; return 1; }
  [ -f "${FILE}" ] || { echo "❌ File not found: ${FILE}" >&2; return 1; }

  FNAME="$(basename "${FILE}")"
  DEST_DIR="${SUB:+$SUB/}"
  SSH="ssh -i ${SF_KEY} -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30"
  DEST="${SF_USER},${SF_PROJECT}@frs.sourceforge.net:/home/frs/project/${SF_PROJECT}/${DEST_DIR}"

  for i in 1 2 3 4 5; do
    rsync -a --partial --mkpath --timeout=120 --chmod=D755,F644 --info=progress2 -e "${SSH}" "${FILE}" "${DEST}" >&2 && break
    [ "${i}" -eq 5 ] && return 1
    echo "SourceForge attempt ${i} failed, retrying in 30s..." >&2
    sleep 30
  done

  URL="https://sourceforge.net/projects/${SF_PROJECT}/files/${DEST_DIR}${FNAME}/download"
  CODE="$(curl -sL -r 0-0 -o /dev/null -w '%{http_code}' "${URL}" || true)"
  case "${CODE}" in
    200|206) ;;
    *) echo "⚠️ URL check returned HTTP ${CODE} (may just be indexing lag): ${URL}" >&2 ;;
  esac
  echo "${URL}"
}

update_ota_json() {
  local ZIP="$1" URL="$2" JSON="${OUT_DIR}/${DEVICE}.json" SIZE
  [ -f "${JSON}" ] || return 0
  SIZE="$(stat -c %s "${ZIP}")"
  jq --arg url "${URL}" --arg id "${ROM_SHA}" --arg fn "$(basename "${ZIP}")" \
     --argjson size "${SIZE}" --argjson dt "$(date +%s)" '
    if has("response") then
      .response[0] += {url:$url, id:$id, filename:$fn, size:$size, datetime:$dt}
    else
      . + {url:$url, id:$id, filename:$fn, size:$size, datetime:$dt}
    end' "${JSON}" > "${JSON}.tmp" && mv "${JSON}.tmp" "${JSON}" \
    || { rm -f "${JSON}.tmp"; echo "⚠️ Could not update ${DEVICE}.json" >&2; return 1; }
}

gofile_upload() {
  local FILE="$1" SERVER HOST LINK
  [ -f "${FILE}" ] || { echo "❌ File not found: ${FILE}" >&2; return 1; }
  SERVER="$(curl -fsS https://api.gofile.io/getServer | jq -r '.data.server' 2>/dev/null || true)"
  HOST="${SERVER:+${SERVER}.}upload.gofile.io"
  LINK="$(curl -fsS -F "file=@${FILE}" "https://${HOST}/uploadfile" | jq -r '.data.downloadPage' 2>/dev/null || true)"
  [ -n "${LINK}" ] && [ "${LINK}" != "null" ] || { echo "⚠️ GoFile upload failed" >&2; return 1; }
  echo "${LINK}"
}

# Sets RESULT_LINE, ROM_LINK, ROM_SHA, ROM_SIZE, RECOVERY_LINK, GOFILE_LINK for the final report.
upload_artifacts() {
  ROM_ZIP="$(ls -t "${OUT_DIR}"/DerpFest-*.zip 2>/dev/null | head -1)"
  ROM_LINK=""
  GOFILE_LINK=""
  ROM_SHA=""
  ROM_SIZE="not built"
  RECOVERY_LINK=""
  RESULT_LINE=""

  if [ "${SKIP_UPLOAD:-0}" = "1" ]; then
    RESULT_LINE="⏭️ Upload skipped (test build)"
  elif [ "${BUILD_OK}" -ne 1 ]; then
    RESULT_LINE="❌ Build failed. Nothing uploaded."
  elif [ -n "${ROM_ZIP}" ] && [ -f "${ROM_ZIP}" ]; then
    progress_task "Uploading ROM to SourceForge"
    ROM_SIZE="$(du -h "${ROM_ZIP}" | cut -f1)"
    ROM_SHA="$(sha256sum "${ROM_ZIP}" | cut -d' ' -f1)"
    ROM_LINK="$(sf_upload "${ROM_ZIP}" "${SF_ROM_DIR}" || true)"
    if [ -n "${ROM_LINK}" ]; then
      update_ota_json "${ROM_ZIP}" "${ROM_LINK}"
      tg_send_file "${OUT_DIR}/${DEVICE}.json" "OTA json"
    fi

    if [ -f "${OUT_DIR}/recovery.img" ]; then
      progress_task "Uploading recovery image"
      REC_FILE="${OUT_DIR}/derp-recovery-$(date +%Y%m%d).img"
      cp "${OUT_DIR}/recovery.img" "${REC_FILE}"
      RECOVERY_LINK="$(sf_upload "${REC_FILE}" "${SF_RECOVERY_DIR}" || true)"
      rm -f "${REC_FILE}"
    fi

    if [ -z "${ROM_LINK}" ]; then
      progress_task "SourceForge failed, uploading ROM to GoFile"
      GOFILE_LINK="$(gofile_upload "${ROM_ZIP}" || true)"
    fi

    RESULT_LINE="📤 <b>SourceForge (ROM):</b> ${ROM_LINK:-upload failed}"
    [ -n "${GOFILE_LINK}" ] && RESULT_LINE="${RESULT_LINE}
🗂️ <b>GoFile (ROM):</b> ${GOFILE_LINK}"
    RESULT_LINE="${RESULT_LINE}
🔐 <b>SHA256:</b> <code>${ROM_SHA}</code>"
  else
    RESULT_LINE="❌ ROM zip not found in ${OUT_DIR}"
  fi
}
