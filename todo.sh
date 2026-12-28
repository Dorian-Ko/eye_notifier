#!/usr/bin/env bash
# ==============================================================================
# 腳本名稱：todo.sh
# 功能說明：管理 ~/todo.md 零散待辦事項之極簡終端機工具
# 語言規範：繁體中文（台灣用語）
# ==============================================================================

set -euo pipefail
export LANG="${LANG:-zh_TW.UTF-8}"

SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=todo_common.sh
source "${SCRIPT_DIR}/todo_common.sh"

print_help() {
    cat << EOF
用法：todo <指令> [參數]

指令：
  ls [-u|-d]       列出待辦清單（預設顯示全部；-u 僅未完成、-d 僅已完成；省略指令時預設執行 ls）
  add <內容>       新增一筆未完成待辦至待辦檔
  done <編號...>   將指定編號的待辦標記為已完成 (- [x])
  undo <編號...>   將指定編號的已完成待辦還原為未完成 (- [ ])
  rm <編號...>     直接刪除指定編號的待辦（支援未完成與已完成項目）
  prune, clear     一鍵清理所有已完成的項目 (- [x])
  edit             使用預設編輯器開啟待辦檔
  -h, --help       顯示此說明訊息

目前待辦檔案：${TODO_FILE}
EOF
}

cmd_ls() {
    local filter="all"
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -u|--undone|--todo)
                if [ "${filter}" = "done" ]; then
                    printf '錯誤：選項 -u 與 -d 不可同時使用。\n' >&2
                    return 1
                fi
                filter="undone"
                ;;
            -d|--done)
                if [ "${filter}" = "undone" ]; then
                    printf '錯誤：選項 -u 與 -d 不可同時使用。\n' >&2
                    return 1
                fi
                filter="done"
                ;;
            *)
                printf '錯誤：未知的 ls 選項「%s」。\n' "$1" >&2
                return 1
                ;;
        esac
        shift
    done

    scan_todos
    local total="${#TODO_TEXTS[@]}"
    local done_total="${#DONE_TEXTS[@]}"

    case "${filter}" in
        all)
            if [ "${total}" -eq 0 ] && [ "${done_total}" -eq 0 ]; then
                printf '目前沒有任何待辦事項。\n'
                return 0
            fi
            ;;
        undone)
            if [ "${total}" -eq 0 ]; then
                printf '目前沒有未完成的待辦事項。\n'
                return 0
            fi
            ;;
        done)
            if [ "${done_total}" -eq 0 ]; then
                printf '目前沒有已完成的待辦事項。\n'
                return 0
            fi
            ;;
    esac

    if [ "${filter}" = "all" ] || [ "${filter}" = "undone" ]; then
        local i=0
        for ((i = 0; i < total; i++)); do
            printf '%d. [ ] %s\n' "$((i + 1))" "${TODO_TEXTS[$i]}"
        done
    fi

    if [ "${filter}" = "all" ] || [ "${filter}" = "done" ]; then
        local j=0
        for ((j = 0; j < done_total; j++)); do
            printf '%d. [x] %s\n' "$((total + j + 1))" "${DONE_TEXTS[$j]}"
        done
    fi
}

cmd_add() {
    if [ "$#" -eq 0 ]; then
        printf '錯誤：請輸入待辦事項內容。用法：todo add <內容>\n' >&2
        return 1
    fi

    local raw="$*"
    raw="${raw//$'\r'/ }"
    raw="${raw//$'\n'/ }"
    local content=""
    content="$(trim "${raw}")"
    if [ -z "${content}" ]; then
        printf '錯誤：待辦事項內容不可為空白。\n' >&2
        return 1
    fi

    local target_file=""
    target_file="$(readlink -m "${TODO_FILE}")"
    mkdir -p "$(dirname "${target_file}")"

    # 若檔案非空且結尾缺少換行符，先補上換行再附加項目
    if [ -s "${target_file}" ] && [ "$(tail -c 1 "${target_file}" | wc -l)" -eq 0 ]; then
        printf '\n' >> "${target_file}"
    fi

    printf -- '- [ ] %s\n' "${content}" >> "${target_file}"

    scan_todos
    printf '已新增待辦 #%d：%s\n' "${#TODO_TEXTS[@]}" "${content}"
}

declare -A TARGET_LINES=()
SELECTED_NUMS=()
SELECTED_TEXTS=()
SELECTED_IS_DONE=()
REWRITE_COUNT=0
REWRITE_TMP_FILE=""

# 驗證所有待辦編號並收集對應行號與文字（任一編號無效即拒絕修改）
resolve_todo_targets() {
    local mode="$1"
    local usage_cmd="$2"
    shift 2

    local action_name="完成"
    case "${mode}" in
        undo) action_name="還原" ;;
        rm)   action_name="刪除" ;;
    esac

    if [ "$#" -eq 0 ]; then
        printf '錯誤：請指定要%s的待辦編號。用法：%s\n' "${action_name}" "${usage_cmd}" >&2
        return 1
    fi

    scan_todos
    local total="${#TODO_TEXTS[@]}"
    local done_total="${#DONE_TEXTS[@]}"
    local all_total=$((total + done_total))

    if [ "${mode}" = "rm" ] && [ "${all_total}" -eq 0 ]; then
        printf '錯誤：目前沒有任何待辦事項。\n' >&2
        return 1
    fi
    if [ "${mode}" = "done" ] && [ "${all_total}" -eq 0 ]; then
        printf '錯誤：目前沒有未完成的待辦事項。\n' >&2
        return 1
    fi
    if [ "${mode}" = "undo" ] && [ "${all_total}" -eq 0 ]; then
        printf '錯誤：目前沒有已完成的待辦事項可還原。\n' >&2
        return 1
    fi

    TARGET_LINES=()
    SELECTED_NUMS=()
    SELECTED_TEXTS=()
    SELECTED_IS_DONE=()
    declare -A seen_nums=()
    local arg=""
    local done_idx=0

    for arg in "$@"; do
        if [[ ! "${arg}" =~ ^[1-9][0-9]*$ ]]; then
            printf '錯誤：無效的待辦編號「%s」。\n' "${arg}" >&2
            return 1
        fi

        if [ "${mode}" = "done" ]; then
            if (( arg > total && arg <= all_total )); then
                done_idx=$((arg - total - 1))
                printf '錯誤：待辦 #%d 已經是完成狀態（%s）。\n' "${arg}" "${DONE_TEXTS[$done_idx]}" >&2
                return 1
            fi
            if [ "${total}" -eq 0 ]; then
                printf '錯誤：目前沒有未完成的待辦事項。\n' >&2
                return 1
            fi
            if (( arg > all_total )); then
                printf '錯誤：無效的待辦編號「%s」（未完成有效範圍：1～%d）。\n' "${arg}" "${total}" >&2
                return 1
            fi
        elif [ "${mode}" = "undo" ]; then
            if (( arg >= 1 && arg <= total )); then
                printf '錯誤：待辦 #%d 目前就是未完成狀態（%s）。\n' "${arg}" "${TODO_TEXTS[$((arg - 1))]}" >&2
                return 1
            fi
            if [ "${done_total}" -eq 0 ]; then
                printf '錯誤：目前沒有已完成的待辦事項可還原。\n' >&2
                return 1
            fi
            if (( arg > all_total )); then
                printf '錯誤：無效的待辦編號「%s」（已完成有效範圍：%d～%d）。\n' "${arg}" "$((total + 1))" "${all_total}" >&2
                return 1
            fi
        else
            if (( arg < 1 || arg > all_total )); then
                printf '錯誤：無效的待辦編號「%s」（有效範圍：1～%d）。\n' "${arg}" "${all_total}" >&2
                return 1
            fi
        fi

        if [ -z "${seen_nums[${arg}]:-}" ]; then
            seen_nums["${arg}"]=1
            SELECTED_NUMS+=("${arg}")
            if (( arg <= total )); then
                TARGET_LINES["${TODO_LINE_NUMS[$((arg - 1))]}"]=1
                SELECTED_TEXTS+=("${TODO_TEXTS[$((arg - 1))]}")
                SELECTED_IS_DONE+=(0)
            else
                done_idx=$((arg - total - 1))
                TARGET_LINES["${DONE_LINE_NUMS[$done_idx]}"]=1
                SELECTED_TEXTS+=("${DONE_TEXTS[$done_idx]}")
                SELECTED_IS_DONE+=(1)
            fi
        fi
    done
}

# 以原子暫存檔方式重寫 TODO_FILE（保留軟連結）；mode 支援 done、undo、rm 與 prune
rewrite_todo_file() {
    local mode="$1"
    local target_file=""
    target_file="$(readlink -f "${TODO_FILE}")"
    REWRITE_COUNT=0
    REWRITE_TMP_FILE="$(mktemp "${target_file}.XXXXXX")"
    trap 'rm -f "${REWRITE_TMP_FILE:-}"' EXIT

    local lineno=0
    local line=""
    local has_cr=0
    local changed=0

    {
        while IFS= read -r line || [ -n "${line}" ]; do
            ((lineno += 1))
            has_cr=0
            if [[ "${line}" == *$'\r' ]]; then
                has_cr=1
                line="${line%$'\r'}"
            fi

            case "${mode}" in
                done)
                    if [ -n "${TARGET_LINES[${lineno}]:-}" ]; then
                        # 精準將該行第一個 [ ] 替換為 [x]，保留原本縮排、符號與內容特殊字元
                        line="${line/\[ \]/[x]}"
                        ((changed += 1))
                    fi
                    ;;
                undo)
                    if [ -n "${TARGET_LINES[${lineno}]:-}" ]; then
                        # 精準將該行第一個 [x] 或 [X] 還原為 [ ]，保留原本縮排、符號與內容特殊字元
                        line="${line/\[[xX]\]/[ ]}"
                        ((changed += 1))
                    fi
                    ;;
                rm)
                    if [ -n "${TARGET_LINES[${lineno}]:-}" ]; then
                        ((changed += 1))
                        continue
                    fi
                    ;;
                prune)
                    if [[ "${line}" =~ ${DONE_LINE_REGEX} ]]; then
                        ((changed += 1))
                        continue
                    fi
                    ;;
            esac

            if [ "${has_cr}" -eq 1 ]; then
                printf '%s\r\n' "${line}"
            else
                printf '%s\n' "${line}"
            fi
        done < "${target_file}"
    } > "${REWRITE_TMP_FILE}"

    REWRITE_COUNT="${changed}"
    if [ "${mode}" = "prune" ] && [ "${changed}" -eq 0 ]; then
        rm -f "${REWRITE_TMP_FILE}"
        REWRITE_TMP_FILE=""
        trap - EXIT
        return 0
    fi

    chmod --reference="${target_file}" "${REWRITE_TMP_FILE}" 2>/dev/null || true
    mv -f "${REWRITE_TMP_FILE}" "${target_file}"
    REWRITE_TMP_FILE=""
    trap - EXIT
}

cmd_done() {
    resolve_todo_targets "done" "todo done <編號...>" "$@"
    rewrite_todo_file "done"

    local i=0
    for ((i = 0; i < ${#SELECTED_NUMS[@]}; i++)); do
        printf '已完成待辦 #%d：%s\n' "${SELECTED_NUMS[$i]}" "${SELECTED_TEXTS[$i]}"
    done
}

cmd_undo() {
    resolve_todo_targets "undo" "todo undo <編號...>" "$@"
    rewrite_todo_file "undo"

    local i=0
    for ((i = 0; i < ${#SELECTED_NUMS[@]}; i++)); do
        printf '已還原待辦 #%d：%s\n' "${SELECTED_NUMS[$i]}" "${SELECTED_TEXTS[$i]}"
    done
}

cmd_rm() {
    resolve_todo_targets "rm" "todo rm <編號...>" "$@"
    rewrite_todo_file "rm"

    local i=0
    for ((i = 0; i < ${#SELECTED_NUMS[@]}; i++)); do
        if [ "${SELECTED_IS_DONE[$i]}" -eq 1 ]; then
            printf '已刪除已完成待辦 #%d：%s\n' "${SELECTED_NUMS[$i]}" "${SELECTED_TEXTS[$i]}"
        else
            printf '已刪除待辦 #%d：%s\n' "${SELECTED_NUMS[$i]}" "${SELECTED_TEXTS[$i]}"
        fi
    done
}

cmd_prune() {
    if [ ! -f "${TODO_FILE}" ]; then
        printf '目前沒有已完成項目需要清理。\n'
        return 0
    fi

    rewrite_todo_file "prune"
    if [ "${REWRITE_COUNT}" -eq 0 ]; then
        printf '目前沒有已完成項目需要清理。\n'
        return 0
    fi

    printf '已清理 %d 筆已完成待辦。\n' "${REWRITE_COUNT}"
}

cmd_edit() {
    local target_file=""
    target_file="$(readlink -m "${TODO_FILE}")"
    mkdir -p "$(dirname "${target_file}")"
    [ -f "${target_file}" ] || touch "${target_file}"
    exec "${VISUAL:-${EDITOR:-nano}}" "${target_file}"
}

main() {
    local subcmd="${1:-ls}"
    if [ "$#" -gt 0 ]; then
        shift
    fi

    case "${subcmd}" in
        ls|list)
            cmd_ls "$@"
            ;;
        add)
            cmd_add "$@"
            ;;
        done)
            cmd_done "$@"
            ;;
        undo)
            cmd_undo "$@"
            ;;
        rm|del|remove)
            cmd_rm "$@"
            ;;
        prune|clear)
            cmd_prune "$@"
            ;;
        edit)
            cmd_edit "$@"
            ;;
        -h|--help|help)
            print_help
            ;;
        *)
            printf '錯誤：未知的指令「%s」。請執行 todo --help 查看用法。\n' "${subcmd}" >&2
            return 1
            ;;
    esac
}

main "$@"
