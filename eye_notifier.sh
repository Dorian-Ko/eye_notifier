#!/usr/bin/env bash
# ==============================================================================
# 腳本名稱：eye_notifier.sh
# 功能說明：20-20-20 護眼提醒腳本（倒數 25 秒，60 秒逾時自動關閉）
# 語言規範：繁體中文（台灣用語）
# ==============================================================================

set -euo pipefail
export LANG="${LANG:-zh_TW.UTF-8}"

# 午休時段（12:30～13:30，含起訖分鐘）靜默跳過提醒
# 支援以環境變數 EYE_NOTIFIER_NOW_HHMM 覆寫時間以利驗證
NOW_HHMM="${EYE_NOTIFIER_NOW_HHMM:-$(date '+%H%M')}"
if [[ "$NOW_HHMM" =~ ^[0-9]{4}$ ]] && (( 10#$NOW_HHMM >= 1230 && 10#$NOW_HHMM <= 1330 )); then
    exit 0
fi

# 確保圖形會話環境變數正確配置
# 僅在 DISPLAY 與 WAYLAND_DISPLAY 皆未設定時才回退至 :1
if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    export DISPLAY=":1"
fi
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -e "${XDG_RUNTIME_DIR}/bus" ]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"
fi

SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=todo_common.sh
source "${SCRIPT_DIR}/todo_common.sh"

# Todo 看板顯示設定（僅唯讀顯示，不提供編輯互動）
TODO_MAX_ITEMS=5
TODO_MAX_CHARS=40

escape_pango() {
    local s="$1"
    local out=""
    local i=0
    local len="${#s}"
    local ch=""
    for ((i = 0; i < len; i++)); do
        ch="${s:i:1}"
        case "${ch}" in
            '&') out="${out}&amp;" ;;
            '<') out="${out}&lt;" ;;
            '>') out="${out}&gt;" ;;
            *)   out="${out}${ch}" ;;
        esac
    done
    printf '%s' "${out}"
}

# 讀取 ~/todo.md 未完成項目並組裝為 Pango Markup（無未完成項目時回傳 1）
build_todo_markup() {
    scan_todos
    local total="${#TODO_TEXTS[@]}"
    if [ "${total}" -eq 0 ]; then
        return 1
    fi

    local nl=$'\n'
    local markup="<b>📌 順手提醒（待辦）</b>"
    local limit="${total}"
    if [ "${limit}" -gt "${TODO_MAX_ITEMS}" ]; then
        limit="${TODO_MAX_ITEMS}"
    fi

    local i=0
    local item=""
    local escaped=""
    for ((i = 0; i < limit; i++)); do
        item="${TODO_TEXTS[$i]}"
        if [ "${#item}" -gt "${TODO_MAX_CHARS}" ]; then
            item="${item:0:${TODO_MAX_CHARS}}…"
        fi
        escaped="$(escape_pango "${item}")"
        markup="${markup}${nl}<b>$((i + 1)).</b> ${escaped}"
    done

    if [ "${total}" -gt "${TODO_MAX_ITEMS}" ]; then
        markup="${markup}${nl}<i><small>…還有 $((total - TODO_MAX_ITEMS)) 項未顯示</small></i>"
    fi

    printf '%s' "${markup}"
}

QUESTION_TEXT=""
DIALOG_WIDTH=380

# 組裝階段一就緒視窗文字與寬度（以真實換行字元組裝，避免待辦內容反斜線干擾）
prepare_question_dialog() {
    local nl=$'\n'
    local todo_markup=""
    QUESTION_TEXT="<b>已經專注用眼 20 分鐘！</b>${nl}${nl}請讓雙眼遠眺 6 公尺遠處放鬆。${nl}<i>（若 1 分鐘內未啟動，視窗將自動關閉）</i>"
    if todo_markup="$(build_todo_markup)"; then
        QUESTION_TEXT="${QUESTION_TEXT}${nl}${nl}${todo_markup}"
        DIALOG_WIDTH=440
    else
        QUESTION_TEXT="${QUESTION_TEXT}${nl}${nl}<i><small>💡 目前沒有待辦，可用 <tt>todo add 零散工作</tt> 隨時記下</small></i>"
        DIALOG_WIDTH=420
    fi
}

# 測試模式：僅輸出組裝後文字並提前退出，不影響勿擾判斷、鎖屏、檔案鎖、視窗設定或音效
if [ "${EYE_NOTIFIER_PRINT_TEXT_ONLY:-0}" = "1" ]; then
    prepare_question_dialog
    printf '%s\n' "${QUESTION_TEXT}"
    exit 0
fi

# GNOME 勿擾模式（Do Not Disturb）開啟時靜默跳過提醒（避免開會或分享螢幕時彈窗與曝光待辦）
# 支援以環境變數 EYE_NOTIFIER_SHOW_BANNERS 覆寫以利驗證
SHOW_BANNERS=""
if [ -n "${EYE_NOTIFIER_SHOW_BANNERS:-}" ]; then
    SHOW_BANNERS="${EYE_NOTIFIER_SHOW_BANNERS}"
elif command -v gsettings >/dev/null 2>&1; then
    SHOW_BANNERS="$(gsettings get org.gnome.desktop.notifications show-banners 2>/dev/null || true)"
fi
if [ "${SHOW_BANNERS}" = "false" ]; then
    exit 0
fi

# 螢幕鎖定時靜默跳過提醒（避免離開座位鎖屏時發出音效或彈窗）
if command -v gdbus >/dev/null 2>&1; then
    SCREEN_LOCKED="$(gdbus call --session --timeout 2 \
        --dest org.gnome.ScreenSaver \
        --object-path /org/gnome/ScreenSaver \
        --method org.gnome.ScreenSaver.GetActive 2>/dev/null || true)"
    if [[ "${SCREEN_LOCKED}" == "(true,)" ]]; then
        exit 0
    fi
fi

# 鎖定機制：防止多個視窗同時彈出
LOCK_FILE="${XDG_RUNTIME_DIR}/eye_notifier.lock"
exec 200>"${LOCK_FILE}"
if ! flock -n 200; then
    # 若已有執行個體在等待或倒數中，直接靜默退出
    exit 0
fi

# 動態視窗置中機制：先註冊清理陷阱，僅在原本非 true 時暫時啟用 Mutter 置中並在結束時還原
ORIG_CENTER=""
cleanup() {
    if [ -n "${ORIG_CENTER}" ] && command -v gsettings >/dev/null 2>&1; then
        gsettings set org.gnome.mutter center-new-windows "${ORIG_CENTER}" 2>/dev/null || true
        ORIG_CENTER=""
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if command -v gsettings >/dev/null 2>&1; then
    ORIG_CENTER="$(gsettings get org.gnome.mutter center-new-windows 2>/dev/null || echo '')"
    if [ "${ORIG_CENTER}" = "true" ]; then
        # 原本即為置中設定，略過無謂的 dconf 寫入與還原
        ORIG_CENTER=""
    else
        gsettings set org.gnome.mutter center-new-windows true 2>/dev/null || true
    fi
fi

# 輔助音效播放函式
play_sound() {
    local sound_name="$1"
    local sound_file="/usr/share/sounds/freedesktop/stereo/${sound_name}.oga"

    if command -v canberra-gtk-play >/dev/null 2>&1; then
        canberra-gtk-play -i "${sound_name}" 2>/dev/null || true
    elif [ -f "${sound_file}" ] && command -v paplay >/dev/null 2>&1; then
        paplay "${sound_file}" 2>/dev/null || true
    fi
}

# ------------------------------------------------------------------------------
# 階段一：就緒確認視窗（倒數計時 60 秒，未操作自動退出）
# ------------------------------------------------------------------------------
prepare_question_dialog
play_sound "message-new-instant"

# zenity 參數說明：
# --timeout=60 : 60 秒未動作自動以退出碼 5 關閉
# --ok-label    : 開始按鈕
# --cancel-label: 略過按鈕
if ! zenity --question \
    --title="護眼提醒 (20-20-20)" \
    --width="${DIALOG_WIDTH}" \
    --text="${QUESTION_TEXT}" \
    --ok-label="開始遠眺 (25秒)" \
    --cancel-label="略過本次" \
    --timeout=60; then
    # 使用者點選【略過本次】或 60 秒逾時未動作，直接結束
    exit 0
fi

# ------------------------------------------------------------------------------
# 階段二：遠眺倒數進度視窗（精準 25 秒倒數）
# ------------------------------------------------------------------------------
TOTAL_SECONDS=25

# 產生進度條資料流並導向 zenity（精準 25 秒，由 25 秒倒數至 0 秒）
progress_stream() {
    for ((elapsed=0; elapsed<TOTAL_SECONDS; elapsed++)); do
        local remaining=$((TOTAL_SECONDS - elapsed))
        local percent=$((elapsed * 100 / TOTAL_SECONDS))
        printf '# 正在遠眺放鬆雙眼...\\n剩餘時間：%d 秒\n' "${remaining}"
        printf '%d\n' "${percent}"
        sleep 1
    done
    printf '# 遠眺放鬆完成！\n'
    printf '100\n'
}

# 執行 zenity 進度條
# --auto-close   : 達 100% 自動關閉
# --cancel-label : 允許使用者臨時提早結束
if progress_stream | zenity --progress \
    --title="放鬆眼睛中..." \
    --text=$'正在遠眺放鬆雙眼...\n'"剩餘時間：${TOTAL_SECONDS} 秒" \
    --width=380 \
    --percentage=0 \
    --auto-close \
    --cancel-label="提早結束"; then
    
    # 順利完成 25 秒倒數：僅播放完成提示音，不產生桌面通知氣泡
    play_sound "complete"
fi

exit 0
