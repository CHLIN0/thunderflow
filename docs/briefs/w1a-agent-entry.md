# w1a-agent-entry：每場有短碼與固定入口，一鍵複製給 agent 的提示

- Change class: D 多檔功能（新檔案格式 `live-status.json`、新資料夾 `Agent/`、畫面新按鈕）
- Risk tags: privacy（逐字稿的路徑交給使用者自己的 agent；不上傳任何東西）→ Lane 維持 Strict
- Lane: Strict
- Input domain：一台 Mac、Library 0–5,000 場、標題含任何 Unicode 與檔名不允許的字元、Library 在本機或 iCloud 雲碟、使用者在 Finder 搬移／改名場次資料夾、App 異常結束後重啟
- Branch: `task/w1a-agent-entry`   Base: `br/live-context`
- Builder: Claude Opus 5.5（medium）   Blind reviewer (planned): Codex（`review` profile）

## Goal

使用者在 T3 等 agent 工具裡只要貼上一段提示，agent 就知道是哪一場、從哪個不會變的路徑讀最新狀態與逐字稿，錄音中與結束後都一樣。

## 設計（host 決定，builder 照做；有疑問回 host）

1. **短碼**：`TF-` 加上 `SessionMeta.id` 的 UUID 字串前 6 個十六進位字元（大寫），例如 `TF-6F1C2A`。由 id 算出，不存檔，`session.json` 不改。
2. **固定入口資料夾**（agent hub）：預設 `~/Library/Application Support/ThunderFlow/Agent/`；自動測試用啟動參數 `-agentPath <資料夾>` 換掉（和 `-workingPath`、`-libraryPath` 同一種讀法，只從啟動參數讀）。裡面：
   - `by-id/<UUID>` 與 `by-id/TF-XXXXXX`：符號連結，指向這一場**目前**的資料夾（錄音中在工作目錄，結束後在 Library）。
   - `current`：符號連結，指向正在錄（含暫停）的那一場；沒有在錄時不存在。
   - 何時更新：開始錄音、搬進 Library、自動命名或使用者改名造成資料夾改名、App 啟動與回到前景重新掃描 Library 時（使用者在 Finder 搬過也能修正）。指向已經不存在的資料夾的連結在重新掃描時移除；刪到垃圾桶的場次移除。
   - 寫連結用「建暫存連結再 rename 取代」，不留下半套的狀態；失敗只記 log，不影響錄音與結束處理。
3. **`live-status.json`**：放在場次資料夾的根目錄（和 `live-transcript.txt` 同層），跟著資料夾搬。原子寫入（暫存檔＋取代）。內容（欄位名照這裡）：

   ```json
   {"schemaVersion":1,"id":"<UUID>","short":"TF-6F1C2A","title":"…","event":"…","speaker":"…",
    "state":"recording","startedAt":"2026-11-29T12:00:00Z","updatedAt":"…","elapsed":2538,
    "transcriptLines":233,"source":"系統音訊","keywords":["…"],
    "files":{"live":"live-transcript.txt","transcript":null,"summary":null,"workshop":null}}
   ```

   - `state`：`recording`｜`paused`｜`finishing`｜`finished`。`files` 裡是相對於場次資料夾的檔名，檔案存在才有值（`workshop` 用 `AgentPaths` 現在的判斷）；`finished` 且 `transcript.md` 做好之後 `files.transcript` 才有值，`files.live` 在 `live-transcript.txt` 被刪掉之後是 null。
   - 何時寫：開始、暫停、繼續、換來源、按停止、結束處理完成；錄音中 `live-transcript.txt` 每多一行時更新，**最多每 2 秒一次**。
   - 不可以在 `RecordingSession.process`（錄音路徑）裡寫：放在已經處理 live transcript 的同一層之外，或另一個不會擋住錄音的地方。builder 先讀 `LiveTranscriptWriter` 與它被呼叫的位置再決定，PR 裡說明放在哪裡、為什麼不會擋住錄音路徑。
4. **給 agent 的提示**：ThunderKit 裡一個純函式，輸入場次資訊與 hub 路徑，輸出下面這段文字（大括號換成實際值；`{byIdPath}` 是 `Agent/by-id/<UUID>` 的絕對路徑，`{nextLine}` 是 `transcriptLines + 1`）。文字照抄，不要改寫：

   ```text
   你正在協助我處理一場 ThunderFlow 錄音（現場英文演講或會議，App 即時翻成中文）。

   場次
   - 場次 ID：{id}（短碼 {short}）
   - 標題／活動／講者：{title}／{event}／{speaker}
   - 開始：{startedAt}；複製時狀態：{state}，已錄 {elapsed}

   一律從固定入口讀（錄音結束後資料夾會搬移、改名，入口會跟著更新）
   - 入口：{byIdPath}
   - 最新狀態：{byIdPath}/live-status.json
   - 即時逐字稿：{byIdPath}/live-transcript.txt（英文、只追加；一段確定才加一行，比畫面晚 1–3 秒）
   - 結束後：{byIdPath}/transcript.md（中英對照）、summary.md
   - 教材：{byIdPath}/workshop/

   怎麼讀
   - 先讀 live-status.json，再從逐字稿第 {nextLine} 行開始讀；記住讀到哪一行，之後只讀新增的部分。
   - 在背景追新內容（例如 Claude Code 的 Monitor 搭配 tail -f）；沒有這種工具時，等我說「更新」再讀。
   - state 變成 finished 且 files.transcript 有值後，改讀 transcript.md。

   規則
   - 只讀，不要修改、搬移或刪除資料夾裡的檔案。
   - 引用時附 [時:分:秒]；英文是語音辨識，專有名詞可能聽錯。
   - 用繁體中文（台灣用語）回答，技術詞保留英文。

   我要你做的事：
   ```

   空的欄位寫「（無）」；`{elapsed}` 寫成 `時:分:秒`；`{startedAt}` 用本地時間 `yyyy-MM-dd HH:mm`。
5. **畫面**（`App/`，只放組裝，不放判斷）：
   - 即時翻譯頁的狀態列：錄音中顯示短碼；滑鼠停留顯示完整 UUID，點一下複製短碼。
   - 即時翻譯頁與詳細頁：新增「複製給 agent」按鈕（放在現有「複製逐字稿路徑」旁邊，那個按鈕保留）。按下去把第 4 點的提示放進剪貼簿，顯示和現有複製按鈕一樣的回饋。
   - 詳細頁在 `AgentPaths.finished` 還不能給路徑時（還沒搬進 Library 或還沒標題），「複製給 agent」仍然可以用（入口是 by-id，不怕改名），但 `by-id` 連結必須已經存在。
6. **文件**：DESIGN.md 4.3、4.6、5.9 節補上這些行為與檔案；第 11 節新增決策 `F1`（fork 的第一個決策，寫背景、理由與不選的做法：只給路徑會因搬移改名失效；MCP 是下一步）。

## Scope

- May change：`Packages/ThunderKit/Sources/ThunderUI/`（AgentPaths 旁邊新增檔案）、`Packages/ThunderKit/Sources/ThunderSession/`（寫 `live-status.json` 的地方、搬移與改名的時機點）、`App/Sources/ThunderFlow/`（按鈕、狀態列、啟動參數 `-agentPath`、自我檢查印出 hub 狀態）、對應的 `Tests/`、DESIGN.md、`docs/test-matrix.md` 的 W1a 列只能加測試位置與結果。
- Must not touch：`ThunderAudio/`、`ThunderEngines/`（W1b 在改）、`Tools/thunderbench/`、`iOS/`、`session.json` 與日誌格式、Library 預設位置。

## 與另一條線共用的檔案（W1a 與 W1b 同時進行）

- `App/Sources/ThunderFlow/AppSettings.swift`、`AppModel.swift`：W1b 只改「加速翻譯」相關的幾行（設定的屬性、讀取、接到 `configuration.translation`）；W1a 的 hub 位置與 `-agentPath` 放在 App 裡**新的檔案**，`AppModel.swift` 只加呼叫點，不重排既有程式碼。
- DESIGN.md 第 11 節：W1a 只在表格最後加 `F1` 一列，W1b 只加 `F2` 一列；其他章節各改各的段落。合併時的衝突由 host 處理。
- `docs/test-matrix.md`：只填自己那幾列的「測試位置」。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 A1–A9。
- 測試先行：先提交會失敗的測試（`test:`），再實作（`feat:`），照 CLAUDE.md 的規則。
- New tests expected：ThunderKit 單元測試（短碼、提示文字、`live-status.json` 內容與寫入節流、hub 連結的建立／更新／修復／移除），用暫存資料夾；自我檢查（`-selfTestFile`）擴充成印出 hub 與 `live-status.json` 的狀態，供 A8 使用。
- Live smoke required：yes（A8：隱藏的自我檢查用合成音檔跑一整場，約 US$0.03）。Key 的取得方式：host 會用 FIFO 從 App 的鑰匙圈項目（service `io.github.ruan330.thunderflow`、account `openai-api-key`）傳入；builder 不要自己讀鑰匙圈，live smoke 由 host 跑。

## Design gate

- [ ] host 自查 prd-check；Codex 審 brief，VERDICT: READY（紀錄寫在這裡）

## Open questions / builder discretion

- `live-status.json` 的寫入要掛在哪個元件（只要不在錄音路徑上、可以測試）。
- 狀態列與按鈕的確切位置與圖示，跟現有的複製按鈕一致即可。

## Done when

- [ ] A1–A9 本機通過（`make test` 全綠；A8 由 host 跑並附輸出）
- [ ] `Scripts/check-no-dependencies.sh` 通過；secret scan（`gitleaks`，沒有就註明）乾淨
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA；**不 push**（這個 repo 沒有 grant，host 與 BR 審過才推）

## Must not

- 刪除、跳過或放寬任何既有測試；改 CI 設定求綠。
- 為了通過測試改產品行為、預設值或測試設定（停下來回報 host）。
- 在錄音路徑上做檔案 I/O 或等待。
- 讀取鑰匙圈、把任何憑證寫進檔案或 log。
- push、merge、force-push。

## Notes / pointers

- DESIGN.md 4.3、4.6、5.9、D34；`ThunderUI/AgentPaths.swift`、`ThunderCore/LiveTranscript.swift`、`ThunderSession/RecordingSession.swift`、`SessionFinalizer.swift`。
- 計畫：`docs/plans/2026-11-29-live-context.md`。
