#!/usr/bin/env bash
# ==============================================================================
# 腳本名稱：todo_common.sh
# 功能說明：eye_notifier.sh 與 todo.sh 共用之 Markdown 待辦解析模組（單一真相來源）
# 語言規範：繁體中文（台灣用語）
# ==============================================================================

TODO_FILE="${EYE_NOTIFIER_TODO_FILE:-${HOME}/todo.md}"
# 嚴格匹配未完成與已完成 Markdown 核取方塊（- [ ] / * [ ] / - [x] / * [x]，允許前導空白）
TODO_REGEX='^[[:space:]]*[-*][[:space:]]+\[[[:space:]]\][[:space:]]+(.+)$'
DONE_REGEX='^[[:space:]]*[-*][[:space:]]+\[[xX]\][[:space:]]+(.+)$'
DONE_LINE_REGEX='^[[:space:]]*[-*][[:space:]]+\[[xX]\]([[:space:]]+.*)?$'

# 去除字串首尾空白
trim() {
    local s="$1"
    if [[ -z "${s//[[:space:]]/}" ]]; then
        printf '%s' ""
        return 0
    fi
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "${s}"
}

# 掃描待辦檔案，收集未完成與已完成項目的行號與內容
TODO_LINE_NUMS=()
TODO_TEXTS=()
DONE_LINE_NUMS=()
DONE_TEXTS=()

scan_todos() {
    TODO_LINE_NUMS=()
    TODO_TEXTS=()
    DONE_LINE_NUMS=()
    DONE_TEXTS=()

    if [ ! -f "${TODO_FILE}" ]; then
        return 0
    fi

    local lineno=0
    local line=""
    local text=""
    while IFS= read -r line || [ -n "${line}" ]; do
        ((lineno += 1))
        line="${line%$'\r'}"
        if [[ "${line}" =~ ${TODO_REGEX} ]]; then
            text="$(trim "${BASH_REMATCH[1]}")"
            if [ -n "${text}" ]; then
                TODO_LINE_NUMS+=("${lineno}")
                TODO_TEXTS+=("${text}")
            fi
        elif [[ "${line}" =~ ${DONE_REGEX} ]]; then
            text="$(trim "${BASH_REMATCH[1]}")"
            if [ -n "${text}" ]; then
                DONE_LINE_NUMS+=("${lineno}")
                DONE_TEXTS+=("${text}")
            fi
        fi
    done < "${TODO_FILE}"
}
