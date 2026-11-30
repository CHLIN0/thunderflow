# w4-screen-record：畫面紀錄（W4a 換頁存圖＋旁邊的畫面面板＋可調品質與負擔；W4b 錄影與碼率）

- Change class: D 多檔功能（新的擷取、新檔案與日誌紀錄、給 agent 的提示多一行）
- Risk tags: 隱私（螢幕內容）、權限（螢幕擷取）、常駐指示（agent 提示文字）、錄音中的 CPU 預算 → Lane 維持 Strict
- Lane: Strict
- Input domain：macOS 26 以上（App 的最低版本，`Package.swift`、`Info.plist`）；擷取一個視窗或一個螢幕；畫面靜止很久（投影片）或一直在變（影片、捲動）；接電源／用電池／低耗電模式／溫度 nominal–critical；錄音中、暫停中開關；選擇器取消或失敗；擷取被系統停止；視窗關掉或螢幕拔掉；一場 0–3 小時；寫圖寫到一半 App 當掉
- Branch: `task/w4a-screen-stills`   Base: W3 完成後的 head（W3 與 W4a 都改即時翻譯頁的版面，依序做）
- Builder: Claude Opus 5.5（medium）   Blind reviewer (planned): Codex（`review` profile）

## Goal

BR 的原話（2026-11-30）：「另外還有把螢幕畫面擷取也做進來在旁邊，甚至可以調整碼率、fps之類的？可以調整系統的負擔？」。更早（2026-11-28）：持續擷取、品質與耗電可以選、不做 OCR。

分兩步，一步一波：

- **W4a（本 brief 的範圍）**：錄音中可以打開「畫面紀錄」，擷取一個視窗或螢幕；開始時存一張，之後畫面**明顯換了**才再存一張（投影片換頁），日誌記時間，agent 讀得到；即時翻譯頁右邊有可以收起的「畫面」面板：最新的畫面、存了幾張、App 自己的負擔、設定（預設檔＋自訂頻率、解析度、存圖品質、換頁門檻）；用電池、低耗電、過熱時自動降級。
- **W4b（下一波，先寫設計、不在本波做）**：「錄影」模式，連續錄成 HEVC 影片，可以調 fps、解析度、**碼率**。

**延後**：畫面的解讀（交給 agent，不做 OCR）；`transcript.md` 裡插入圖；擷取好幾個視窗；只放本機、不跟 Library 同步的儲存方式。

## 現況

- App 沒有螢幕擷取（D6：系統音訊用 Process Tap，不需要螢幕錄製權限）。
- 場次資料夾、日誌（`journal.jsonl`）、即時逐字稿（結束處理時刪掉）、`transcript.md`（每段有 `### 00:00:02` 這種錄音時間）、`live-status.json` 與 agent 提示（F1；A2 測試逐字比對）。
- 停止錄音：`AppModel.stop` → `LiveRecording.stop` → `RecordingSession.finish`（關掉日誌、交出場次的鎖，`RecordingSession.swift` 約 424–453 行），之後才是結束處理與搬進 Library（Library 可以在 iCloud 雲碟，D37）。
- 當機復原（`SessionRecovery`）只修音訊相關的中繼資料。

## 設計（host 決定，builder 照做；有疑問回 host）

1. **兩條取得畫面的路**
   - **正式使用：系統選擇器** `SCContentSharingPicker`（一個視窗或一個螢幕）。依 Apple 的說明（WWDC23「What's new in ScreenCaptureKit」），使用者在選擇器選了內容，就等於允許這一次擷取那個內容，不需要另外的「螢幕錄製」權限；**這一點在這台 Mac 上要實測**（E10）。App 不在打開選擇器之前要求權限。
   - **自我檢查：程式直接指定** App 自己的測試視窗（`SCShareableContent` 找到它），這條路需要「螢幕錄製」權限；隱藏啟動時視窗能不能被擷取要實測，不行就用看得到的小視窗並回報 host。重新打包後會不會再問權限，**沒有驗證過**，遇到就回 host。
   - 擷取：`SCStream`，BGRA、輸出尺寸依設定、`minimumFrameInterval` 依設定、`queueDepth` 3；callback 在自己的 dispatch queue，**和錄音路徑完全分開**：不碰 RingBuffer、`RecordingSession.process` 與音訊 callback 不呼叫任何畫面相關的程式。
2. **狀態機**（純函式，有測試）：
   - 使用者的意圖 `requested`（按「開始畫面紀錄」並選好目標後為 true；按「停止」、目標消失、擷取被拒或失敗時為 false）。
   - 阻擋條件：錄音暫停中、溫度 `serious` 或 `critical`。
   - **擷取在跑 ⇔ requested 且錄音中（不是暫停）且沒有阻擋條件。** 阻擋條件解除時，只有 requested 還是 true、錄音中、目標還在，才自動繼續。例：錄音暫停中降溫 → 不繼續，直到按「繼續」；使用者停了畫面紀錄後降溫 → 不繼續。
   - 實際用的預設檔＝f(使用者選的預設檔, 用電池, 低耗電模式)：用電池 → 降一級（清晰→標準→省電；自訂不動）；低耗電 → 省電。電源或低耗電變了就重算，用 `SCStream.updateConfiguration` 套用。
3. **選擇器的各種結果**
   - 第一次選：取消 → 畫面紀錄維持關閉、不顯示橫幅；選好 → 開始；開始失敗（例如 `SCStream` 回報錯誤）→ 維持關閉，面板顯示錯誤說明（第 9 點），日誌 `screen on:false why:error`。
   - 「換一個視窗…」：取消 → 保留原本的目標照常擷取；選好 → 用 `updateContentFilter` 換目標、重設比較的基準（第 4 點）、日誌 `screen on:true why:targetChanged`；換失敗 → 原本的串流還在就照常、不在就停止並說明。
   - 錄音已經停止（或換了一場）之後才回來的選擇結果、擷取結果、存檔結果，一律丟掉：每次開始畫面紀錄有一個代號，回來的結果代號不符就不處理。
   - 擷取被系統停止（`stream didStopWithError`，包括使用者在系統的選單列停止分享、權限被收回、目標視窗關掉、螢幕拔掉）：requested 變 false，橫幅說明，日誌 `why:targetGone` 或 `why:error`。
4. **存圖的判斷**（純函式，有測試）：
   - 只看 `SCFrameStatus.complete` 的格子。
   - **開始、繼續、換目標之後的第一張 complete 格子一定存**（這就是基準）。之後每張 complete 的格子縮成 64×36 的灰階圖，和「上一張存下來的」比平均差異；超過換頁門檻、距離上一張至少「最短存圖間隔」、這一分鐘（滑動 60 秒）還沒到上限，才存。
5. **寫圖與提交**（不讓結束處理之後還有寫入）：
   - 一個序列的寫圖佇列，最多排 3 張，滿了就丟最新的並計數（面板顯示「略過 N 張」）。HEIC 用 ImageIO 寫在**場次資料夾以外**的暫存資料夾（`FileManager.default.temporaryDirectory/ThunderFlow-frames/<場次 UUID>/NNNN.heic`），寫完、關檔之後才進入提交；場次資料夾裡永遠不會有寫到一半的檔案。
   - **提交**＝在同一把鎖裡：確認畫面紀錄還是「開放」→ 把暫存檔搬進 `frames/NNNN-HHhMMmSSs.heic`（同一個磁碟就是 rename，否則複製完再刪暫存檔）→ 日誌加 `frame` → 已提交張數 +1 → 即時逐字稿加「〔畫面：…〕」。不開放了就刪掉暫存檔、什麼都不記。停止畫面紀錄時、App 啟動時，刪掉這個暫存資料夾裡的舊檔。
   - **停止順序**：停止錄音時，`AppModel.stop` **在 `agentRecordingStopping` 與 `LiveRecording.stop`（也就是 `RecordingSession.finish` 關日誌）之前** 先停畫面紀錄（host 2026-11-30 補充：提交後的 `live-status.json` 更新也要排在 `agentRecordingStopping` 之前）：停掉串流 → 不再收新的格子 → 等佇列做完，最多 3 秒 → 在鎖裡把「開放」設成 false（之後才完成的寫圖會在提交時被丟掉）→ 日誌 `screen on:false why:stopped`。之後才照原本的流程停止錄音。
   - 寫圖失敗：只記 log 與一次橫幅，錄音不受影響。
6. **日誌、檔案與復原**（只增不改，`schemaVersion` 維持 1）：
   - `{"k":"screen","on":true,"at":<音訊時間>,"target":"<視窗標題或螢幕名稱>","preset":"standard","why":"user|targetChanged|resumed"}`、`{"k":"screen","on":false,"at":<音訊時間>,"why":"user|paused|thermal|stopped|targetGone|error"}`
   - `{"k":"frame","at":<音訊時間>,"file":"frames/0001-00h01m12s.heic","w":1600,"h":900}`
   - **已提交的圖＝日誌裡有 `frame` 紀錄、而且檔案存在。** 張數一律由此算出；`session.json` 不加欄位。
   - 當機後復原：`frames/` 裡不會有暫存檔（寫在外面）；App 啟動時刪掉外面的暫存資料夾；有檔案沒有日誌紀錄的圖保留但不算（log 記一筆）；有日誌紀錄但檔案不見的不算。復原後畫面紀錄是關的。復原與結束處理的測試要涵蓋這三種。
7. **給 agent**：
   - 每次提交成功後，經過 `AgentEntryWiring` 的狀態更新佇列排一次 `live-status.json` 更新（不靠逐字稿有沒有變；host 2026-11-30 補充）。
   - `live-status.json` 的 `files` 加 `"frames"`（一律存在：沒有已提交的圖時是 null，有了是 `"frames/"`）、頂層 `"frameCount"`（一律存在，已提交張數，沒有時是 0）。和既有的 `files.*` 一樣鍵固定、值可以是 null（host 2026-11-30 回覆 builder：既有 LiveStatusTests 的鍵集合斷言只加這兩個鍵，獨立 `test:` 提交）。
   - agent 提示在「錄音中的即時逐字稿」那一行之後加一行：`- 畫面：{byIdPath}/frames/（投影片換頁時存的圖；檔名裡是錄音時間，例如 0003-00h12m40s，對應逐字稿的 ### 00:12:40 附近）`。這會改到 A2 的逐字比對：**用獨立的 `test:` 提交照新的規格更新 A2 的預期文字**（host 核准），不可以放寬比對。
   - 限制（寫進 DESIGN.md）：「〔畫面：…〕」只在錄音中的即時逐字稿；結束後即時逐字稿會刪掉，`transcript.md` 不插圖（延後），對應靠檔名的錄音時間。
8. **預設檔**（設定頁「畫面紀錄」區，也可以在面板的設定裡選；記住選擇）：

   | 預設檔 | 最高頻率（每秒幾格） | 最短存圖間隔 | 長邊 | 存圖品質 | 每分鐘最多 | 換頁門檻 |
   |---|---|---|---|---|---|---|
   | 省電 | 0.5 | 4 秒 | 1280 px | 0.6 | 4 張 | 高 |
   | 標準（預設） | 1 | 2 秒 | 1600 px | 0.75 | 8 張 | 中 |
   | 清晰 | 2 | 1 秒 | 2560 px（不超過原尺寸） | 0.85 | 20 張 | 低 |
   | 自訂 | 0.2–5 | 0.5–30 秒 | 960–原尺寸 | 0.5–0.95 | 1–60 | 低／中／高 |

   低／中／高對應的平均差異由 builder 用合成投影片與捲動畫面實測後定，寫進 DESIGN.md。「包含滑鼠游標」預設關。
9. **畫面面板**（即時翻譯頁右邊，可以收起；W3 的輸入面板維持在字幕下面）：
   - 最新存下的那一張（縮圖，點一下用「預覽程式」打開原圖）、下面一排最近 6 張。
   - 狀態行：「畫面紀錄中 · 已存 12 張 · 38 MB · 目前：標準」；降級時「目前：省電（用電池自動降級）」；暫停時「畫面紀錄暫停（錄音暫停中）」或「畫面紀錄暫停（Mac 太熱）」。
   - **負擔行**（每 2 秒更新，照 D31 用 AppKit 自己畫）：「App CPU 11% · 畫面處理約 2%」。App CPU＝這個 process 的 CPU 時間（`task_info`）；畫面處理＝App 在擷取 callback 與寫圖上花的**執行緒 CPU 時間**，滑鼠停留說明「估計值：只算 ThunderFlow 自己處理畫面的時間，不含系統擷取與合成畫面的負擔」。
   - 按鈕：「開始畫面紀錄…」／「停止畫面紀錄」／「換一個視窗…」；齒輪：預設檔與自訂的值，改了立刻套用。
   - 沒在錄音時：「開始錄音後可以打開畫面紀錄」。
   - 錯誤說明（擷取開始失敗或被系統停止時）：「畫面紀錄停了：<原因>。錄音照常。」原因是權限時：「請到「系統設定 → 隱私權與安全性 → 螢幕與系統錄音」允許 ThunderFlow，然後再按一次開始畫面紀錄。」
   - 收起時只剩一條窄邊：紅點＋張數；收起狀態記在設定 `screenPanelCollapsed`（預設 false）。
10. **生命週期**：每一場開始時畫面紀錄是關的（只記住預設檔）。暫停錄音 → 暫停擷取；繼續 → 依第 2 點。停止錄音 → 第 5 點的停止順序。
11. **隱私**：設定頁的說明：「畫面紀錄的圖和這一場的錄音放在同一個資料夾：結束後跟著搬進 Library（Library 在 iCloud 雲碟時也會同步）。ThunderFlow 不會把圖送給任何服務；複製給 agent 時，agent 讀得到這些圖。」報告與測試資料只用合成畫面。
12. **測試用的啟動參數**：`-selfTestScreen ownWindow`（App 開自己的測試視窗，每 3 秒換一張合成投影片：純色＋大字序號；`-selfTestScreenStatic YES` 時不換）、`-selfTestScreenPreset saver|standard|sharp`、`-selfTestScreenSteps "<秒>:stop|start|pause|resume"`（呼叫面板同一個方法）；結束時印 `selfTest: screen frames=<張數> skipped=<略過> bytes=<大小> cpu.app=<%> cpu.screen=<%> journal.frames=<日誌的 frame 數> journal.screen=<screen 紀錄>`。
13. 文件：DESIGN.md 4.3 節（畫面面板）、4.7 節（設定）、5.x 新增「畫面紀錄」一節（含第 1 點選擇器與權限的實測結果、換頁門檻的數值）、5.9 節（`screen`／`frame`、`frames/`、復原）、F1 的 agent 提示；第 11 節新增 `F5`（開始存一張、之後換頁才存、不做 OCR、預設關的理由；不選的做法：固定間隔截圖（靜止時浪費）、一開始就錄影（耗電與容量）、自己列視窗（要處理私密視窗、需要更大的權限））。

### W4b（下一波，先記下設計，不在本波做）

- 「錄影」預設檔：連續錄成 `screen.mov`（HEVC），fps 1–30（預設 10）、長邊 720–原尺寸（預設 1920）、**碼率 0.5–8 Mbps**（預設 2 Mbps，約每小時 0.9 GB）。
- 做法（推論，要實測）：系統現成的錄影輸出（`SCRecordingOutput`）可以選編碼與檔案格式，但 SDK 裡沒有看到碼率的設定；要能調碼率，改用 `AVAssetWriter` 接 `SCStream` 的格子，用 VideoToolbox 的 HEVC 與 `AverageBitRate`。
- 日誌記影片開始時的錄音時間，讓影片和逐字稿對得上；面板顯示目前的碼率與檔案大小；負擔顯示同 W4a。

## Scope（W4a）

- May change：
  - 新檔：`ThunderUI`／`ThunderCore` 的純函式（狀態機、存圖判斷、預設檔、面板文字）、App 裡擷取的轉接、面板、設定區。
  - 既有檔：`ThunderCore` 的日誌型別與讀取端（加 `screen`／`frame`，含所有要窮舉日誌種類的地方，例如 `TranscriptBlock.swift`）、即時逐字稿、`ThunderSession/RecordingSession.swift`、`LiveRecording.swift`、`SessionRecovery.swift`（`frames/` 的復原）、`SessionFinalizer.swift`（只在需要時：張數的計算）、`ThunderUI/AgentPrompt.swift`、`LiveStatus.swift`、`App/Sources/ThunderFlow/` 的 `LiveView.swift`、`AppModel.swift`（畫面紀錄的狀態與停止順序）、`SettingsView.swift`、`AppSettings.swift`、`ThunderFlowApp.swift`（自我檢查）、`Info.plist`（如需要）、對應的 `Tests/`（含 A2 的預期文字，獨立提交）、DESIGN.md、TESTS.md。
- Must not touch：收音與混音（W2／W3）、`ThunderEngines/`、翻譯與轉錄設定、`iOS/` 的行為（iPhone 版不顯示、要能編譯）、Library 的位置與其他預設值。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 E1–E12。
- 測試先行；跑測試與打包的指令同 W3 brief。
- Live smoke required：yes。E10 由 builder 跑（要「螢幕錄製」權限時回 host 請 BR 按允許）；E11 host；E12 BR。

## Design gate

- [x] host 自查 prd-check
- [x] Codex（gpt-6.1-sol high）run 1：REVISE，9 個 P1：最低版本寫錯（App 是 macOS 26）、把選擇器和螢幕錄製權限混在一起、選擇器取消與換目標失敗沒有規則、第一張怎麼存沒定（靜止時的驗收自相矛盾）、自動繼續沒有綜合的規則、停止時的 3 秒沒有阻止晚到的寫入、已提交張數與當機復原沒有依據、「只存在這台 Mac」和 Library 在 iCloud 矛盾、效能驗收沒有通過條件；4 個 P2：可以改的檔案不完整、畫面處理的 CPU 定義、`screen` 紀錄沒有時間、結束後〔畫面〕記號會消失。全部改進（本版）
- [x] run 2（verify）：P1-1～5、7～9 與 4 個 P2 FIXED；P1-6 PARTIAL（暫存檔寫在場次資料夾裡，逾時後編碼器還開著檔案時，資料夾搬走後仍可能被寫入）；新的 P2：E10 混了 builder 跑的與 BR 操作才知道的項目。
- [x] 上限 2 次已用完，host 依 run 2 的說明補上：第 5 點改成寫在場次資料夾以外、寫完才搬進來；第 6 點復原；E6 加真的卡住寫檔的情況；E10 的第 (5) 項移到 E12。不再跑第 3 次，盲審 round 1 一併核對

## Done when

- [ ] E1–E9 本機通過；E10 跑過並附數字；`make test` 除了起點就失敗的以外全綠；`make phone` 能編譯
- [ ] `Scripts/check-no-dependencies.sh`、`Scripts/list-tests.py --check` 通過；gitleaks 乾淨
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA；**不 push**；E11、E12 標為待 host／BR

## Must not

- 讓錄音路徑或音訊 callback 等待畫面擷取或存檔；結束處理開始之後還寫入場次資料夾。
- 上傳或把畫面送到任何服務；把真實的螢幕畫面放進 repo 或報告。
- 刪除、跳過或放寬任何既有測試（A2 只能照新的規格更新預期文字，獨立提交）；改 CI 設定求綠。
- 讀取鑰匙圈、把任何憑證寫進檔案或 log；改到負責人自己的設定。
- push、merge、force-push。

## 審查與驗收紀錄（host）

- Builder：Codex gpt-6.2-sol high（T3 child），head da200c4（base W3 9963805）。五個既有檔的修改被 decision-safety 擋下（事件 065650ccdabd882f10bf10fc，理由「可能覆蓋未提交變更」，事後確認五檔乾淨、可能是誤判），照規則留給 BR：review patch `scratchpad/w4a-blocked-065650cc.patch`，在 da200c4 上 `git apply --check` 乾淨；沒套用前 package 編不過。
- 盲審新的 Claude Opus 5.5 high（在 /tmp 副本套 patch）：round 1（1b7a6f6）CHANGES：3 個 P1（每場只存得下第一張：每次提交都建 `frames/`、測試 target 編不過、`make app` 的 Sendable 錯誤）、P2（提交時 epoch 檢查沒有測試）、P3 兩個。round 2（da200c4）：全部 FIXED，突變 M1–M5 都紅，**VERDICT MERGE**（以套上 patch 為前提）。完整測試 925 個：2 個已知 CAF ＋ 8 個負載下的逾時（單獨重跑都過）。`make app`、`make phone` 通過。
- follow-up（P3，owner host）：`recoversAndPublishesOnlyIndexedFrames` 的 5 秒期限在平行全套時偶爾逾時；`ScreenCaptureController.reconcile` 的 `isCapturing` 判斷與選擇器的 ObjectIdentifier 比對只能實機驗（E10／E12）。
- 待 BR：套用被擋的 patch（或改由其他方式核准）；E10 的自我檢查需要「螢幕錄製」權限（隱藏啟動時回報 permission=denied，沒有重試）；E11 host 在權限之後量；E12 BR 操作。
