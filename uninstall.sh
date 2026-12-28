#!/usr/bin/env bash
# ==============================================================================
# 腳本名稱：uninstall.sh
# 功能說明：停用並移除 20-20-20 護眼提醒 systemd 使用者定時器
# 語言規範：繁體中文（台灣用語）
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
TARGET_DIR="${HOME}/.config/systemd/user"

echo "==> 停止並停用定時器..."
systemctl --user disable --now eye-notifier.timer 2>/dev/null || true

echo "==> 移除單元檔與指令軟連結..."
rm -f "${TARGET_DIR}/eye-notifier.service"
rm -f "${TARGET_DIR}/eye-notifier.timer"
if [ -L "${HOME}/.local/bin/todo" ]; then
    if [ "$(readlink -f "${HOME}/.local/bin/todo")" = "${SCRIPT_DIR}/todo.sh" ]; then
        rm -f "${HOME}/.local/bin/todo"
    else
        echo "==> 偵測到 ${HOME}/.local/bin/todo 指向其他工具，已略過移除。"
    fi
fi

echo "==> 重新載入 systemd 使用者守護行程..."
systemctl --user daemon-reload

echo "==> 護眼提醒定時器與 todo 指令已成功移除！"
echo "==> 您的個人待辦檔 ~/todo.md 已保留，未被刪除。"
