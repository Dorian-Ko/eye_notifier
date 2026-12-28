#!/usr/bin/env bash
# ==============================================================================
# 腳本名稱：install.sh
# 功能說明：部署並啟用 20-20-20 護眼提醒 systemd 使用者定時器
# 語言規範：繁體中文（台灣用語）
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
TARGET_DIR="${HOME}/.config/systemd/user"

echo "==> 建立使用者 systemd 配置目錄..."
mkdir -p "${TARGET_DIR}"

echo "==> 確保執行權限..."
chmod +x "${SCRIPT_DIR}/eye_notifier.sh" "${SCRIPT_DIR}/todo.sh"

echo "==> 安裝終端機待辦指令 (todo)..."
mkdir -p "${HOME}/.local/bin"
ln -sfn "${SCRIPT_DIR}/todo.sh" "${HOME}/.local/bin/todo"

echo "==> 產生並安裝 systemd 單元檔..."
{
    while IFS= read -r line || [ -n "${line}" ]; do
        printf '%s\n' "${line//__SCRIPT_DIR__/${SCRIPT_DIR}}"
    done < "${SCRIPT_DIR}/eye-notifier.service"
} > "${TARGET_DIR}/eye-notifier.service"
cp -f "${SCRIPT_DIR}/eye-notifier.timer" "${TARGET_DIR}/"

echo "==> 重新載入 systemd 使用者守護行程..."
systemctl --user daemon-reload

echo "==> 啟用並啟動護眼定時器 (eye-notifier.timer)..."
systemctl --user enable --now eye-notifier.timer

echo ""
echo "==> 安裝成功！終端機指令已連結至 ${HOME}/.local/bin/todo"
echo "==> 目前定時器狀態如下："
systemctl --user list-timers eye-notifier.timer --all
