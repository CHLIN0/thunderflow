# w1a-agent-entry：每場有短碼與固定入口，一鍵複製給 agent 的提示

- Change class: D 多檔功能（新檔案格式 `live-status.json`、新資料夾 `Agent/`、畫面新按鈕）
- Risk tags: privacy（逐字稿的路徑交給使用者自己的 agent；不上傳任何東西）→ Lane 維持 Strict
- Lane: Strict
- Input domain：一台 Mac、Library 0–5,000 場、標題含任何 Unicode 與檔名不允許的字元、Library 在本機或 iCloud 雲碟（可能暫時讀不到）、使用者在 Finder 於 Library 同一層改名／搬動、App 異常結束後重啟、短碼相同的兩場
- Branch: `task/w1a-agent-entry`   Base: `br/live-context`
- Builder: Claude Opus 5.5（medium）   Blind reviewer (planned): Codex（`review` profile）

## Goal

使用者在 T3 等 agent 工具裡只要貼上一段提示，agent 就知道是哪一場、從哪個不會變的路徑讀最新狀態與逐字稿，錄音中、結束處理中與結束後都一樣。

本波交付「手動貼提示＋錄音中的英文逐字稿＋結束後的中英對照」。**延後**（之後的波次，不在本波）：錄音中的即時中文給 agent（`live-transcript.txt` 依 D34 只有英文）、agent 不用貼提示就自動收到新內容（MCP／推送）、T3 自動索引。

## 設計（host 決定，builder 照做；有疑問回 host）

1. **短碼**：`TF-` 加上 `SessionMeta.id` 的 UUID 字串前 6 個十六進位字元（大寫），例如 `TF-6F1C2A`。由 id 算出，不存檔，`session.json` 不改。短碼只是給人看、口頭講的別名，**不保證唯一**；能保證找到那一場的是 UUID。
2. **固定入口資料夾**（agent hub）：預設 `~/Library/Application Support/ThunderFlow/Agent/`；自動測試用啟動參數 `-agentPath <資料夾>` 換掉（和 `-workingPath`、`-libraryPath` 同一種讀法，只從啟動參數讀）。裡面：
   - `by-id/<UUID>`：符號連結，指向這一場**目前**的資料夾（錄音中與還沒搬走時在工作目錄，搬進 Library 後在 Library）。這是唯一有保證的入口，提示裡只用它。
   - `by-id/TF-XXXXXX`：方便用的別名，指向同一個資料夾。**已經被另一個 UUID 的場次占用、而那一場的資料夾還在時，不覆蓋**（第一個先占的保留），這一場就沒有短碼別名，log 記一筆；占用的那一場消失後，下次重新整理時可以接手。
   - `current`：符號連結，指向這個 App 正在錄（含暫停）的那一場。沒有在錄時不存在。App 啟動時一律先移除（啟動時不可能正在錄）。
   - 支援的範圍和 App 現在找場次的方式相同（`SessionLibrary.list(root:)`：Library 與工作目錄**底下一層**的資料夾）。使用者在 Finder 裡改名、或在 Library 這一層內搬動，重新整理後連結會跟上；搬進子資料夾或 Library 以外，App 本來就找不到，該場的連結在確認不見之後移除（**延後**：子資料夾與 Library 以外的搜尋）。
   - 何時重新整理：開始錄音、結束處理的每一步之後（搬進 Library、自動命名改名都在這裡面）、使用者改名、App 啟動、回到前景重新掃描時。重新整理＝用工作目錄與 Library 的 `list(root:)` 結果，建立或修正每一場的連結。
   - **只在兩個根目錄都確實列得出來時才移除連結**：根目錄讀不到（例如 iCloud 暫時不在、權限錯誤）時這次只新增與修正、不移除任何連結。連結指向的資料夾不存在、而且這一場不在這次的清單裡，才算「確認不見」。垃圾桶裡的場次不在清單裡，所以會被移除。
   - 寫連結用「建暫存連結再 rename 取代」，不留下半套的狀態；hub 不存在時自動建立。失敗只記 log，不影響錄音與結束處理。
3. **`live-status.json`**：放在場次資料夾的根目錄（和 `live-transcript.txt` 同層），跟著資料夾搬。原子寫入（暫存檔＋取代）。內容（欄位名照這裡）：

   ```json
   {"schemaVersion":1,"id":"<UUID>","short":"TF-6F1C2A","title":"…","event":"…","speaker":"…",
    "state":"recording","startedAt":"2026-11-29T12:00:00Z","updatedAt":"…","elapsed":2538,
    "transcriptLines":233,"source":"系統音訊","keywords":["…"],
    "files":{"live":"live-transcript.txt","transcript":null,"summary":null,"workshop":null}}
   ```

   - 欄位來源：`title`／`event`／`speaker`／`keywords`／`source`／`startedAt` 照 `session.json` 當下的值（`source` 是 `SessionMeta.source` 的字串，換過來源時就是它列出的全部）；`elapsed` 是錄下的音訊秒數（整數，暫停的時間不算，和 `SessionMeta.durationSeconds`／錄音中的計時同一個來源）；`transcriptLines` 是 `live-transcript.txt` 目前的實體行數（含開頭兩行標題；檔案不在時是 0）；`updatedAt` 是寫入的時間。日期用 ISO 8601（UTC）。
   - `state`：`recording`｜`paused`｜`finishing`（按了停止、結束處理還沒全部完成）｜`finished`（`session.json` 的 state 是完成）｜`interrupted`（異常結束後留在工作目錄、還沒選「完成」）。
   - `files` 是相對於場次資料夾的路徑，**檔案在就有值，和 state 無關**：`live`＝`live-transcript.txt`、`transcript`＝`transcript.md`、`summary`＝`summary.md`、`workshop`＝`workshop/`（用 `AgentPaths` 現在的判斷）。所以結束處理寫好 `transcript.md`、刪掉 `live-transcript.txt` 的那一刻起，agent 就能改讀 `transcript.md`，不必等合併錄音、搬移與摘要。
   - 何時寫：開始、暫停、繼續、換來源、按停止、結束處理的**每一步完成或失敗後**、錄音中標題／活動／講者／關鍵詞被改時、教材下載完成時；錄音中 `live-transcript.txt` 每多一行時更新，**最多每 2 秒一次**（節流的最後一次一定要寫出最新的行數）。
   - 啟動時的重新整理：工作目錄裡 `session.json` 是 recording 或 paused 的場次（異常結束的），把它的 `live-status.json` 改寫成 `interrupted`；使用者之後選「完成」就照一般的結束處理走、狀態跟著更新；選「之後再說」維持 `interrupted`，不自動做結束處理。
   - 這個功能之前就存在的場次沒有 `live-status.json`：**不在啟動時批次補寫**（Library 可能在 iCloud、有幾千場）。按「複製給 agent」時，先替那一場寫一份最新的 `live-status.json` 並確保 `by-id/<UUID>` 存在，再放進剪貼簿；這兩件任何一件失敗，就不複製，顯示錯誤（見第 5 點）。
   - 不可以在 `RecordingSession.process`（錄音路徑）裡做任何檔案 I/O 或等待。builder 先讀 `LiveTranscriptWriter` 與它被呼叫的位置再決定掛在哪裡，PR 裡說明位置與為什麼不會擋住錄音路徑。
4. **給 agent 的提示**：ThunderKit 裡一個純函式，輸入場次資訊與 hub 路徑，輸出下面這段文字（大括號換成實際值；`{byIdPath}` 是 `Agent/by-id/<UUID>` 的絕對路徑）。文字照抄，不要改寫：

   ```text
   你正在協助我處理一場 ThunderFlow 錄音（現場英文演講或會議，App 即時翻成中文）。

   場次
   - 場次 ID：{id}（短碼 {short}）
   - 標題／活動／講者：{title}／{event}／{speaker}
   - 開始：{startedAt}；複製時狀態：{state}，已錄 {elapsed}

   一律從固定入口讀（資料夾之後會搬移、改名，入口會跟著更新）
   - 入口：{byIdPath}
   - 最新狀態：{byIdPath}/live-status.json
   - 錄音中的即時逐字稿：{byIdPath}/live-transcript.txt（英文、只追加；一段確定才加一行，比畫面晚 1–3 秒）
   - 結束後：{byIdPath}/transcript.md（中英對照）、summary.md
   - 教材：{byIdPath}/workshop/

   怎麼讀
   - 每次開始前先讀 live-status.json：files 裡有值的檔案才存在。
   - 第一次讀：files.transcript 有值就讀整份 transcript.md；否則讀整份 live-transcript.txt，記住讀到第幾行。
   - 之後只讀 live-transcript.txt 新增的行；在背景追新內容（例如 Claude Code 的 Monitor 搭配 tail -f），沒有這種工具時，等我說「更新」再讀。
   - files.transcript 一出現就改讀 transcript.md（即時逐字稿會被刪掉）。state 是 interrupted 表示 App 異常結束，內容停在那裡。

   規則
   - 只讀，不要修改、搬移或刪除資料夾裡的檔案。
   - 引用時附 [時:分:秒]；英文是語音辨識，專有名詞可能聽錯。
   - 用繁體中文（台灣用語）回答，技術詞保留英文。

   我要你做的事：
   ```

   空的欄位寫「（無）」；`{state}` 照 `live-status.json` 的英文值；`{elapsed}` 寫成 `時:分:秒`；`{startedAt}` 用本地時間 `yyyy-MM-dd HH:mm`。
5. **畫面**（`App/`，只放組裝，不放判斷）：
   - 即時翻譯頁的狀態列：錄音中（含暫停）顯示短碼；滑鼠停留的說明是「場次 ID：{UUID}（點一下複製短碼）」，點一下複製短碼，通知「已複製短碼 TF-XXXXXX」。
   - 即時翻譯頁（錄音中、暫停中）與詳細頁（任何一場，包括還在處理中、還沒有標題的）：新增按鈕「複製給 agent」，放在現有「複製逐字稿路徑」旁邊（那個按鈕保留、行為不變）；說明文字「複製一段提示，貼給 AI agent，它就知道這一場在哪裡、怎麼讀最新內容」。按下去依第 3 點最後一項準備好檔案與連結，成功時通知「已複製給 agent 的提示（TF-XXXXXX）」；失敗時不複製，通知「沒辦法建立 agent 的入口：{錯誤說明}」。通知用 `notify` 現有的樣式（和 `copyLiveTranscriptPath` 相同）。
   - 按鈕的動作在 `AppModel`，自我檢查要呼叫同一個動作（不是另外產生文字），再把剪貼簿的內容印出來（見 A9）。
6. **文件**：DESIGN.md 4.3、4.6、5.9 節補上這些行為與檔案；第 11 節新增決策 `F1`（fork 的第一個決策，寫背景、理由與不選的做法：只給路徑會因搬移改名失效；啟動時批次補寫狀態檔；MCP 是下一步）。

## Scope

- May change：`Packages/ThunderKit/Sources/ThunderUI/`（AgentPaths 旁邊新增檔案）、`Packages/ThunderKit/Sources/ThunderSession/`（寫 `live-status.json` 的地方、搬移與改名的時機點）、`App/Sources/ThunderFlow/`（按鈕、狀態列、啟動參數 `-agentPath`、自我檢查印出 hub 狀態）、對應的 `Tests/`、DESIGN.md、`docs/test-matrix.md` 的 W1a 列只能加測試位置與結果。
- Must not touch：`ThunderAudio/`、`ThunderEngines/`（W1b 在改）、`Tools/thunderbench/`、`iOS/`、`session.json` 與日誌格式、Library 預設位置。

## 與另一條線共用的檔案（W1a 與 W1b 同時進行）

- `App/Sources/ThunderFlow/AppSettings.swift`、`AppModel.swift`：W1b 只改「加速翻譯」相關的幾行（設定的屬性、讀取、接到 `configuration.translation`）；W1a 的 hub 位置與 `-agentPath` 放在 App 裡**新的檔案**，`AppModel.swift` 只加呼叫點，不重排既有程式碼。
- DESIGN.md 第 11 節：W1a 只在表格最後加 `F1` 一列，W1b 只加 `F2` 一列；其他章節各改各的段落。合併時的衝突由 host 處理。
- `docs/test-matrix.md`：只填自己那幾列的「測試位置」。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 A1–A11。
- 測試先行：先提交會失敗的測試（`test:`），再實作（`feat:`），照 CLAUDE.md 的規則。
- New tests expected：ThunderKit 單元測試（短碼、提示文字、`live-status.json` 內容與寫入節流、hub 連結的建立／更新／修復／移除），用暫存資料夾；自我檢查（`-selfTestFile`）擴充成：錄音中與結束後印出 hub 連結與 `live-status.json`；在錄音中與結束後各呼叫一次「複製給 agent」的動作並印出剪貼簿內容（供 A9 使用）。
- Live smoke required：yes（A9：隱藏的自我檢查用合成音檔跑一整場，約 US$0.03）。Key 的取得方式：host 會用 FIFO 從 App 的鑰匙圈項目（service `io.github.ruan330.thunderflow`、account `openai-api-key`）傳入；builder 不要自己讀鑰匙圈，live smoke 由 host 跑。

## Design gate

- [x] host 自查 prd-check（補上與 W1b 共用的檔案）
- [x] Codex（gpt-6.1-sol high）run 1：REVISE，6 個 P1（短碼衝突、結束處理中讀不到逐字稿、既有場次沒有狀態檔、異常結束、Finder 搬移範圍、提示的起始行）與 4 個 P2/P3；全部改進第 1–5 點與 A1–A11，見 commit 訊息。run 2（verify）：8 項全部 FIXED，沒有新的 P1，VERDICT: READY（2026-11-29）

## Open questions / builder discretion

- `live-status.json` 的寫入與 hub 的重新整理要掛在哪個元件（只要不在錄音路徑上、可以用 ThunderKit 測試）。
- 狀態列與按鈕的確切位置與圖示，跟現有的複製按鈕一致即可。

## Done when

- [ ] A1–A8、A10、A11 本機通過（`make test` 全綠）；A9 由 host 跑並附輸出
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

## 審查紀錄（host）

- Builder：Claude Opus 5.5 medium（T3 child），head 0d238f7。
- 盲審 Codex gpt-6.1-sol high：round 1 CHANGES（R1-1 refresh 用舊快照讓入口倒退、R1-2 開始／停止無順序讓 current 復活，皆重現；R1-3 複製寫回舊狀態、R1-4 停止等待 agent I/O、CI 的 TESTS.md 未更新 → fixed_in_pr）；round 2 CHANGES（R1 全數 fixed；R2-1 新的序列佇列讓慢掃描卡住結束處理 → 回歸；R2-2 停止交接未早於第一筆結束處理寫入 → fixed_in_pr）；round 3 MERGE（全部 fixed，無新 P0/P1）。
- A9 live smoke（host）：0d238f7 上合成音檔整場通過，by-id 由工作目錄跟到 Library、current 移除、state=finished、剪貼簿是完整提示。
- 偏離 brief 而接受的：hub 預設是「工作目錄的上一層 /Agent」（一般使用就是 brief 的位置，測試實例不碰使用者的 hub）；停止時先把交接排進順序點、不等待，再停止收音。
