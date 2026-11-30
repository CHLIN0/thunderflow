# w4b-screen-video：畫面紀錄的「錄影」模式（可調 fps、解析度、碼率）

- Change class: D 多檔功能（新的錄影輸出、新檔案與日誌紀錄、面板與設定）
- Risk tags: 隱私（螢幕內容）、錄音中的 CPU 與磁碟（大檔）→ Lane 維持 Strict
- Lane: Strict
- Input domain：macOS 26+；W4a 的擷取（一個視窗或螢幕，選擇器或自我檢查的直接指定）；fps 1–30、長邊 720–原尺寸、碼率 0.5–8 Mbps；錄影中改設定或換目標；暫停／繼續錄音；用電池、低耗電、溫度 nominal–critical；磁碟剩下的空間少或查不到；一場 0–3 小時；錄到一半 App 當掉；寫入失敗
- Branch: `task/w4b-screen-video`   Base: W4a 完成後的 head
- Builder: Codex gpt-6.2-sol（high）   Blind reviewer (planned): 新的 Claude Opus 5.5 session

## Goal

BR 的原話（2026-11-30）：「另外還有把螢幕畫面擷取也做進來在旁邊，甚至可以調整碼率、fps之類的？可以調整系統的負擔？這塊我覺得你也在設計看看」。W4a 做了「在旁邊」的畫面面板與換頁存圖；這一波在同一個面板加「錄影」：把擷取的畫面連續錄成影片，fps、解析度、碼率都能調，面板顯示這一段的大小與負擔。W4a brief 裡暫定的檔名 `screen.mov` 由這裡的 `screen/NNNN.mov`（分段）取代。

**延後**：影片和錄音合成一個檔；回放介面（用 QuickTime 開）；同時錄好幾個視窗；W4a 已經延後的 OCR、在 `transcript.md` 插圖。

## 設計（host 決定，builder 照做；有疑問回 host）

0. **先做可行性實驗（第一個提交之前）**：SDK 標示 `AVVideoAverageBitRateKey`、`AVVideoMaxKeyFrameIntervalDurationKey` 是 H.264 用的；HEVC 的碼率要透過 `AVVideoCompressionPropertiesKey` 放 VideoToolbox 的 `kVTCompressionPropertyKey_AverageBitRate`（與 `kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration`）。在這台 Mac 上用**一直在動的合成畫面**（例如每格捲動的條紋），固定 10 fps、1920 長邊，各錄 30 秒 1 Mbps 與 4 Mbps 的 HEVC：**4 Mbps 的實際平均碼率至少是 1 Mbps 的 2.5 倍**，而且兩者都在設定值的 50%–130% 才算 HEVC 的碼率控制有效。無效時改用 H.264（同樣的實驗要通過），都無效就停下來回 host。結果寫進 DESIGN.md。
1. **模式**：畫面紀錄多一個預設檔「錄影」。降級（W4a 第 2 點的預設檔計算加上錄影）：用電池 → 錄影降成「標準」（不錄影、存圖）；低耗電 → 省電；接回電源、關掉低耗電時，從使用者選的「錄影」重算，畫面紀錄還在跑（沒停止、沒暫停）就開新的一段。**錄影時不另外存換頁的圖**（只有一種輸出，串流設定只有一套）；離開錄影（使用者換預設檔、降級、磁碟不夠、寫入失敗）時回到 W4a 的存圖。fps 是擷取的上限（`minimumFrameInterval`＝1/fps）與編碼的提示，畫面沒變時實際格數會比較少。
2. **分段規則（一條）**：**一段影片＝畫面紀錄「在跑」（W4a 第 2 點的狀態機）、實際的預設檔是「錄影」、目標與錄影設定都沒變的一個連續區間。** 任何一個條件變了（暫停錄音、過熱、使用者停止、換目標、改錄影設定、降級、磁碟不夠、寫入失敗、停止錄音）就關掉這一段；條件又都成立時，用最新的設定開新的一段（序號遞增）。同一時間最多一段在寫、一段在收尾：前一段還在收尾時要開新的一段，就等它完成或到 3 秒期限，等待期間的格子丟掉並計數。**只有目前這一段**的失敗會改變擷取狀態（回到標準）；已經在收尾的舊段失敗只記 log 與橫幅。
   - 換目標（錄影模式）：**不用 `updateContentFilter`**，改成停掉舊的 `SCStream`、用新目標建一個新的 `SCStream`；格子的來源用 callback 給的 stream 物件判斷，不是目前這個 stream 的格子一律丟掉（ScreenCaptureKit 已經排在佇列裡的舊格子也不會進新的一段）。換的空檔照實記在兩段的 to／from。取消或建新串流失敗、舊串流還在：照常寫原本那一段。目標消失：關掉並提交。
3. **編碼與時間**：
   - `AVAssetWriter`（`.mov`）＋一個 video `AVAssetWriterInput`（第 0 點選定的編碼、碼率、關鍵格間隔 2 秒、`expectsMediaDataInRealTime` true）。`SCStream` 給的 BGRA `CVPixelBuffer` 直接 append（輸入會自己轉換；V8 在兩個尺寸的端點確認解得出來）。
   - 尺寸：依長邊設定縮放、保持比例、兩邊都取偶數（四捨五入到偶數）、不放大（目標比設定小就用目標的大小）。串流的輸出尺寸和 writer 一樣；尺寸變了就是設定變了（第 2 點）。
   - 時間：共同的時鐘是 host time（`CMClockGetHostTimeClock`）；`SCStream` 格子的 presentation time 用的就是它（推論，builder 用 V8 確認，不是的話換算後寫進 DESIGN.md）。每段的 `startSession(atSourceTime:)`＝這一段第一張被接受的格子的 presentation time；同時讀 `LiveRecording` 的音訊時間當這一段的 `from`。關掉時：讀 host time 當結束時間 T、讀音訊時間當 `to`；**把最後一張畫面再 append 一次，presentation time＝T**（讓最後一張的長度明確），然後 `endSession(atSourceTime: T)`。畫面一直不動的一段也有完整的長度。對齊的誤差目標在 0.5 秒內（實機量）；錄音中斷（`gap`）時影片照常，`from`／`to` 是音訊時間，所以中間有音訊缺口時影片會比 `to - from` 長，DESIGN.md 寫明這是近似對應。
   - 一張格子都沒有的一段：不建立檔案、不記日誌。
4. **寫入與失敗**：
   - 格子進 writer 之前就節流：writer 的佇列裡等待的格子超過 2 張、或 `isReadyForMoreMediaData` 是 false，這一格直接丟掉並計數（`dropped`），不等待。
   - 只有 `finishWriting` 完成且 `status == .completed` 才算成功；開始、append、finish 任何一步失敗：這一段放棄（刪暫存檔、不記日誌），橫幅「錄影出了問題，這一段沒有存下來；改成換頁存圖，錄音照常。」，實際的預設檔回到「標準」。
   - 停止錄音：和 W4a 共用一個 3 秒的期限（從開始停止算起）。期限一到，設定一個 atomic 的 `closed` 旗標（**不需要拿鎖**）：提交在 rename 之前與記日誌之前各檢查一次，已經 closed 就不提交（rename 之後才發現的，檔案照第 5 點的孤兒規則留著、不算）。之後才完成的 `finishWriting`（不論成功或失敗）都不會提交。`cancelWriting` 放在 writer 的序列佇列上（排在任何進行中的 append 之後），刪暫存檔也在背景做，都不在停止的路上等。逾時的橫幅「停止時錄影來不及寫完，最後一段沒有存下來。」。錄影的任何等待都不影響錄音（音訊不掉樣本）。
5. **暫存、提交與復原**（同一個磁碟，提交只做 rename）：
   - 暫存在**工作目錄的同一個磁碟、場次資料夾以外**：`<工作目錄>/.screen-staging/<App 實例的 UUID>/<場次 UUID>-<這一段的 UUID>.mov`（每段的暫存路徑都不同，晚到的清理只會刪到自己那一個），資料夾裡放一個寫著 PID 的鎖檔。錄音中的場次在工作目錄，所以提交時一定是同一個磁碟的 rename。
   - 提交（W4a 的提交鎖裡，區段只做 rename 與一行日誌，都是本機的快速操作）：沒有 closed → 用不會覆蓋的方式 rename 成 `screen/NNNN.mov`（序號已存在就往後找）→ 沒有 closed → 日誌加 `video` 紀錄。rename 失敗：這一段放棄、刪暫存、橫幅同寫入失敗；記日誌失敗：檔案照孤兒規則留著不算、log 與橫幅。
   - **已提交的影片＝日誌裡有 `video` 紀錄、而且檔案存在**（和 W4a 的圖同一個規則）。有檔沒紀錄（rename 之後、記日誌之前當掉）：保留、不算、log 一筆；有紀錄沒檔：不算。
   - App 啟動時清 `.screen-staging/` 下**鎖檔的 PID 已經不在**的資料夾；其他實例正在用的不動。復原與搬進 Library 之後的檢查都照這個規則（測試涵蓋：寫到一半當掉、rename 之後記日誌之前當掉、搬進 Library 之後復原）。
6. **日誌**（只增不改，`schemaVersion` 維持 1）：`{"k":"video","file":"screen/0001.mov","from":12.3,"to":204.9,"fps":10,"w":1920,"h":1080,"bitrate":2000000,"codec":"hevc","dropped":3}`，提交時寫。
7. **磁碟**：看工作目錄所在磁碟的 `volumeAvailableCapacityForImportantUsage`。開始一段之前、錄影中每 30 秒看一次：**少於 2 GB**（不隨碼率變）→ 不開始／關掉並提交這一段，實際的預設檔回到「標準」，橫幅「磁碟剩下的空間不到 2 GB，錄影先停了，改成換頁存圖。」；查不到 → 同樣處理，橫幅「查不到磁碟剩下的空間，錄影先停了，改成換頁存圖。」。不自動回到錄影：使用者再選一次「錄影」時重新檢查。
8. **面板**（W4a 的畫面面板）：
   - 錄影中狀態行：「錄影中 · 10 fps · 2.0 Mbps · 這一段 3:12 · 46 MB · 略過 0 格」：fps 與碼率是**設定值**；時間是這一段開始到現在的實際時間；大小是暫存檔的大小（每 2 秒讀一次）；略過是這一段的 `dropped`。
   - 收尾中：「錄影收尾中…」。離開錄影時照 W4a 的狀態行，後面加原因：「（用電池，錄影先停）」「（磁碟空間不夠，錄影先停）」「（錄影出了問題）」。
   - 「畫面處理約 x%」包含錄影的寫入與編碼的執行緒時間（硬體編碼器本身不算，說明照 W4a）。
   - 設定（面板齒輪與設定頁的「錄影」區）：fps 1–30（預設 10）、長邊 720–原尺寸（預設 1920）、碼率 0.5–8 Mbps（預設 2），旁邊「約每小時 0.9 GB」（碼率 × 3600 ÷ 8，取一位小數）。設定記住；重開 App 時記住的預設檔與數值還在，畫面紀錄照 W4a 是關的。
9. **給 agent**：`live-status.json` 的 `files` 加 `"screenVideo"`（一律存在；沒有已提交的影片時是 null，有了是 `"screen/"`；舊的 JSON 沒有這個鍵時讀成 null）。**提交成功後**經過現有的 agent 排序點（`AgentEntryWiring` 的狀態更新佇列）排一次狀態更新，不靠逐字稿有沒有變。停止順序：`AppModel.stop` 先停畫面紀錄（含最後一段的提交與它的狀態更新排進佇列），**之後**才呼叫 `agentRecordingStopping` 與 `LiveRecording.stop`；V10 用假的佇列驗證這個順序。agent 提示在 W4a 的「畫面」那一行之後加一行（逐字）：`- 錄影：{byIdPath}/screen/（每段一個 NNNN.mov；每段對應的錄音時間在 {byIdPath}/.thunderflow/journal.jsonl 的 video 紀錄）`。A2 與 LiveStatus 的測試照新規格更新（整段逐字比對不變），獨立 `test:` 提交。
10. **隱私**：設定頁的說明改成：「畫面紀錄的圖和影片和這一場的錄音放在同一個資料夾：結束後跟著搬進 Library（Library 在 iCloud 雲碟時也會同步）。ThunderFlow 不會把圖或影片送給任何服務；複製給 agent 時，agent 讀得到它們。」
11. **測試用的啟動參數**：`-selfTestScreenPreset video`、`-selfTestVideoFps`、`-selfTestVideoBitrate`（bps）、`-selfTestVideoLongEdge`、`-selfTestScreenMotion scroll|slides|static`（自我檢查視窗的內容）、沿用 W4a 的 `-selfTestScreenSteps`（多 `preset=<名稱>`、`target=second`：換到第二個測試視窗）；結束時印 `selfTest: video segments=<數> seconds=<各段長度> bytes=<大小> bitrate.actual=<各段實際平均碼率> dims=<各段 w×h> dropped=<略過> cpu.app=<%> cpu.screen=<%> audio.discontinuities=<數>`。
12. 文件：DESIGN.md 畫面紀錄一節（第 0 點的實驗、分段規則、時間對應的近似）、5.9 節（`video`、`screen/`、`.screen-staging`）、4.3／4.7 節；第 11 節 `F6`（AVAssetWriter 而不是 SCRecordingOutput、錄影時不存圖、分段規則的理由）。

## Scope

- May change：
  - ThunderKit：新的錄影協調器與純函式（分段規則、尺寸、設定、磁碟判斷、面板文字）放在 `ThunderUI`／`ThunderCore` 的新檔；`ThunderCore` 日誌型別與讀取端（`video`）；`ThunderSession` 的提交、復原；`ThunderUI/AgentPrompt.swift`、`LiveStatus.swift`。
  - App：W4a 的畫面紀錄檔案、新的 writer 轉接檔、面板與設定、`AgentEntryWiring.swift`（提交後的狀態更新）、自我檢查。
  - 對應的 Tests、DESIGN.md、TESTS.md；`Benchmarks/perf-budgets.json` 只有在新增 V9 的預算時才改（新增，不放寬既有的）。
- Must not touch：收音與混音、`ThunderEngines/`、`iOS/` 的行為、Library 位置、其他預設值。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 V0–V10。
- 測試先行；跑測試與打包同 W3／W4a。
- Live smoke：V0、V8 由 builder 跑（螢幕錄製權限的問題回 host）；V9 由 host 跑（交付時標為待 host）。

## Design gate

- [x] host 自查 prd-check
- [x] Codex gpt-6.2-sol high run 1：REVISE，12 個 P1（HEVC 碼率鍵是 H.264 用的、時間對應與最後一格、錄影與存圖同時跑的設定衝突、分段的轉換規則、換目標的邊界、writer 失敗與期限、跨磁碟提交與復原、磁碟規則、agent 狀態不會更新、面板文字沒有通過條件、V9 沒有證明有錄到、隱私文字與 Library 同步矛盾）、2 個 P2。全部改進（本版）
- [x] run 2（verify）：P1-1、3、8、10、11、12 與兩個 P2 FIXED；P1-2、4、5、6、7、9 PARTIAL；新 P1 兩個（暫存路徑跨場次撞名、收尾中的 writer 沒有上限與失敗的優先順序）；新 P2 兩個、P3 一個。
- [x] 上限 2 次已用完，host 依 run 2 的說明補上：第 1 點降級；第 2 點收尾上限與只有目前這段的失敗改變狀態、換目標改成新的 SCStream；第 3 點共同時鐘與最後一張再 append；第 4 點 closed 旗標不拿鎖、cancel 排在 append 之後；第 5 點每段唯一的暫存路徑、rename 與記日誌失敗；第 7 點查不到的文字；第 9 點停止順序；V3、V4、V5、V8、V10 對應補上。不再跑第 3 次，盲審 round 1 一併核對

## Done when

- [ ] V0 的實驗數字；V1–V7、V10 本機通過；V8 跑過並附數字；`make test` 除了起點就失敗的以外全綠；`make phone` 能編譯
- [ ] check-no-dependencies、list-tests --check、gitleaks
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA；**不 push**；V9 標為待 host

## Must not

- 讓錄音路徑或音訊 callback 等待錄影；結束處理開始之後還寫入場次資料夾；場次資料夾裡出現沒寫完的影片。
- ThunderFlow 自己把圖或影片送到任何服務（Library 的同步是系統的行為，照第 10 點說明）；把真實的螢幕畫面放進 repo 或報告。
- 刪除、跳過或放寬任何既有測試；改 CI 設定求綠。
- 讀取鑰匙圈；改到負責人自己的設定；push、merge、force-push。

## 進度紀錄（host）

- 2026-11-30 builder Codex gpt-6.2-sol high：head 893e1b7（e5065d6 brief、1aa367d agent 驗收、893e1b7 錄影合成驗收與介面）。V0 通過：直接把合成移動畫格送進 AVAssetWriter（螢幕錄製權限沒給，改用不擷取螢幕的編碼實驗），1920×1080、10 fps、各 30 秒：1 Mbps → 實測 1.006 Mbps、4 Mbps → 4.032 Mbps（4.01 倍），選 HEVC。
- 卡住：在 /tmp 副本修自己新測試（Swift Testing `#require` 展開）時，混合指令被 decision-safety 擋下（1d5f4c7ed1e32be8840ef175，0.84，「覆寫未提交變更」；目的地是驗證副本，可能誤判）。修改寫成 `scratchpad/w4b-test-compile-review.patch`（3 個本波新檔），在 893e1b7 上 `git apply --check` 乾淨，待 BR。實作、DESIGN.md、全套測試、打包都還沒做。
