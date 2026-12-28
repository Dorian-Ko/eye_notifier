# 20-20-20 護眼提醒系統 (Eye Protection Notifier)

依據眼科「20-20-20 護眼原則」（每用眼 20 分鐘，遠眺 6 公尺處 20 秒以上），專為 Ubuntu GNOME 桌面環境設計的極簡系統定時提醒。

## 特色

1. **零第三方軟體依賴**：完全運用系統內建的 `systemd --user`、`zenity` 與 `canberra-gtk-play`。
2. **就緒確認視窗**：跳出提醒後提供 1 分鐘（60 秒）準備期，若未點擊【開始遠眺】則於 60 秒後自動靜默關閉，絕不干擾非工作時段或關鍵會議。
3. **精準 25 秒倒數**：點擊【開始遠眺 (25秒)】後啟動 25 秒視覺化進度條，結束時播放清脆提示音。
4. **工作時間專屬排程**：預設僅於**星期一至星期五 09:00 至 18:00** 期間，每隔 20 分鐘觸發一次。
5. **動態螢幕置中**：執行時自動啟用視窗置中，確保對話方塊與進度條均於螢幕正中央呈現，結束時自動還原原本設定。
6. **智慧靜默跳過**：自動於**午休時段（12:30～13:30）**、**螢幕鎖定狀態**及 **GNOME 勿擾模式（Do Not Disturb）** 靜默跳過提醒，避免離開座位、休息時間或開會分享螢幕時發出干擾。
7. **輕量 Todo 順手看板**：護眼就緒視窗唯讀整合 `~/todo.md` 未完成事項（`- [ ]` / `* [ ]`），依序編號顯示最多前 5 條、單條超過 40 字自動截斷，無待辦時顯示 `todo add` 快速提示；搭配 `todo` 終端機指令隨時捕捉與完成待辦。

---

## 檔案架構

* [`eye_notifier.sh`](./eye_notifier.sh)：護眼提醒核心邏輯（午休／鎖屏／勿擾模式靜默跳過 + 唯讀 Todo 看板 + 就緒等待 60 秒 + 精準倒數 25 秒 + 結束提示音）。
* [`todo.sh`](./todo.sh)：`~/todo.md` 終端機待辦捕捉與管理工具（安裝時軟連結至 `~/.local/bin/todo`）。
* [`todo_common.sh`](./todo_common.sh)：`eye_notifier.sh` 與 `todo.sh` 共用的 Markdown 待辦解析模組。
* [`eye-notifier.service`](./eye-notifier.service)：`systemd` 使用者服務設定範本（安裝時自動代入專案路徑）。
* [`eye-notifier.timer`](./eye-notifier.timer)：`systemd` 使用者定時器（週一至週五 09:00~18:00 每 20 分鐘排程）。
* [`install.sh`](./install.sh)：一鍵安裝並啟用定時器。
* [`uninstall.sh`](./uninstall.sh)：一鍵停止並乾淨移除定時器。

---

## 常用操作指令

### 1. 一鍵安裝並啟用定時器
```bash
./install.sh
```

### 2. 即時測試提醒效果（免等待 20 分鐘）
```bash
./eye_notifier.sh
```

### 3. 查看定時器運行狀態與下次觸發時間
```bash
systemctl --user list-timers eye-notifier.timer
```

### 4. 臨時暫停提醒（開會或專注時）
```bash
systemctl --user stop eye-notifier.timer
```

### 5. 恢復提醒
```bash
systemctl --user start eye-notifier.timer
```

### 6. 完全解除安裝
```bash
./uninstall.sh
```

### 7. 終端機管理零散待辦（`~/todo.md`）
```bash
todo add 回覆客戶測試環境帳號   # 新增待辦
todo ls                        # 列出全部待辦（[ ] 未完成在前，[x] 已完成接續編號）
todo ls -u                     # 僅列出未完成待辦（--undone）
todo ls -d                     # 僅列出已完成待辦（--done，編號與全部清單一致）
todo done 1                    # 將第 1 項標記為已完成 (- [x])
todo undo 2                    # 將第 2 項已完成待辦還原為未完成 (- [ ])
todo rm 1                      # 直接刪除指定編號待辦（支援未完成與已完成項目）
todo prune                     # 一鍵清理所有已完成 (- [x]) 項目
todo edit                      # 以預設編輯器直接編輯 ~/todo.md
```
