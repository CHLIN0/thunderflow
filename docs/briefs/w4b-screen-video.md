# w4b-screen-video：畫面紀錄的「錄影」模式（HEVC，可調 fps、解析度、碼率）

- Change class: D 多檔功能（新的錄影輸出、新檔案與日誌紀錄、面板與設定）
- Risk tags: 隱私（螢幕內容）、錄音中的 CPU 與磁碟（大檔）→ Lane 維持 Strict
- Lane: Strict
- Input domain：macOS 26+；W4a 的擷取（一個視窗或螢幕，選擇器或自我檢查的直接指定）；fps 1–30、長邊 720–原尺寸、碼率 0.5–8 Mbps；錄影中改設定；暫停／繼續錄音；用電池、低耗電、溫度 nominal–critical；磁碟剩下的空間少；一場 0–3 小時；錄到一半 App 當掉
- Branch: `task/w4b-screen-video`   Base: W4a 完成後的 head
- Builder: Codex gpt-6.2-sol（high）   Blind reviewer (planned): 新的 Claude Opus 5.5 session

## Goal

BR 的原話（2026-11-30）：「甚至可以調整碼率、fps之類的？可以調整系統的負擔？」。W4a 只存換頁的圖；這一波加「錄影」：把擷取的畫面連續錄成影片，fps、解析度、碼率都能調，面板顯示目前的碼率、檔案大小與負擔。

**延後**：影片和錄音合成一個檔；影片的剪輯或回放介面（用「預覽程式」或 QuickTime 開）；同時錄好幾個視窗。

## 設計（host 決定，builder 照做；有疑問回 host）

1. **模式**：畫面紀錄多一個預設檔「錄影」（和省電／標準／清晰／自訂並列）。選「錄影」時**同時**照常做 W4a 的換頁存圖（用「標準」的存圖規則），另外把每一張 complete 的格子寫進影片。
2. **編碼**：`AVAssetWriter`＋`AVAssetWriterInput`（video、HEVC、`AVVideoAverageBitRateKey`＝設定的碼率、`AVVideoExpectedSourceFrameRateKey`＝fps、`AVVideoMaxKeyFrameIntervalDurationKey` 2 秒、`expectsMediaDataInRealTime` true）。沒有用系統現成的錄影輸出（`SCRecordingOutput`）：SDK 裡沒有碼率的設定（推論，以 SDK header 為準；builder 先確認並寫進 DESIGN.md）。
   - 格子來自 W4a 的 `SCStream`（同一個串流；錄影時串流的 `minimumFrameInterval`＝1/fps、輸出尺寸＝錄影的長邊）。idle 的格子不寫（影片的時間軸照 presentation time，畫面沒變時就是上一張延續）。
   - 寫入在自己的序列佇列；`isReadyForMoreMediaData` 是 false 時丟掉這一格並計數（面板顯示「略過 N 格」），不排隊、不等待。和錄音路徑完全分開。
3. **檔案與時間**：
   - 錄到場次資料夾**以外**的暫存位置（W4a 的暫存資料夾規則），停止錄影、`finishWriting` 完成之後才搬進場次資料夾 `screen/0001.mov`（每開始一次錄影一個檔，序號遞增）。和 W4a 一樣在提交鎖裡：還開放才搬、才記日誌。
   - 日誌（只增不改，`schemaVersion` 維持 1）：`{"k":"video","file":"screen/0001.mov","from":<開始時的音訊時間>,"to":<結束時的音訊時間>,"fps":10,"w":1920,"h":1080,"bitrate":2000000,"dropped":3}`，在提交時寫。影片第一格的時間對應 `from`。
   - 暫停錄音：結束目前的影片（提交），繼續時開新的一個檔（不在一個檔裡留空白）。
   - 停止錄音：W4a 的停止順序，`finishWriting` 也在 3 秒的上限內；逾時就放棄這個檔（刪暫存、不記日誌），log 與橫幅說明。
   - 當機：暫存位置裡沒完成的影片在下次啟動時刪掉（W4a 的規則）；場次資料夾裡只會有完成的影片。
4. **設定**（「錄影」預設檔的設定，面板齒輪與設定頁）：fps 1–30（預設 10）、長邊 720–原尺寸（預設 1920）、碼率 0.5–8 Mbps（預設 2 Mbps）。旁邊即時算出「約每小時 0.9 GB」（碼率 × 3600 ÷ 8，取一位小數）。改設定：錄影中改了就結束目前的影片、用新設定開下一個檔（日誌兩筆 video 自然分開）。
5. **降級與磁碟**：用電池時「錄影」降成「標準」（不錄影，只存圖）；低耗電 → 省電；溫度 serious／critical → 暫停（W4a 的狀態機）。開始錄影前與錄影中每 30 秒看一次磁碟剩下的空間：少於「目前碼率錄 30 分鐘的大小」或少於 2 GB 時，停止錄影（只存圖），橫幅「磁碟空間不夠，錄影先停了，換頁存圖照常」。
6. **面板**：狀態行在「錄影中」時多顯示「錄影 10 fps · 2.0 Mbps · 已錄 3 分 12 秒 · 46 MB · 略過 0 格」；負擔行照 W4a（App CPU、畫面處理約 x%）。
7. **給 agent**：`live-status.json` 的 `files` 加 `"screenVideo"`（一律存在，沒有影片時 null，有了是 `"screen/"`）；agent 提示的「畫面」那一行後面加一句「錄影在 {byIdPath}/screen/（檔名序號，日誌的 video 紀錄寫了對應的錄音時間）」。A2／LiveStatus 的測試照新規格更新，獨立 `test:` 提交。
8. **測試用的啟動參數**：`-selfTestScreenPreset video`、`-selfTestVideoFps`、`-selfTestVideoBitrate`、`-selfTestVideoLongEdge`；結束時印 `selfTest: video files=<數> seconds=<總長> bytes=<大小> bitrate.actual=<實際平均碼率> dropped=<略過> cpu.app=<%> cpu.screen=<%>`（實際平均碼率＝檔案大小 × 8 ÷ 長度）。
9. 文件：DESIGN.md 畫面紀錄一節（錄影、碼率的實測）、5.9 節（`video`、`screen/`）、4.3／4.7 節；第 11 節 `F6`（用 AVAssetWriter 而不是 SCRecordingOutput、暫停就分檔、存圖照常的理由）。

## Scope

- May change：W4a 的畫面紀錄相關檔案、新的錄影寫入檔、`ThunderCore` 日誌型別與讀取端（`video`）、`ThunderSession`（提交、復原）、`ThunderUI/AgentPrompt.swift`、`LiveStatus.swift`、App 的面板與設定、自我檢查、對應的 Tests、DESIGN.md、TESTS.md。
- Must not touch：收音與混音、`ThunderEngines/`、`iOS/` 的行為、Library 位置、其他預設值。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 V1–V9。
- 測試先行；跑測試與打包同 W3／W4a。
- Live smoke：V8 由 builder 跑（螢幕錄製權限的問題回 host），V9 由 host 跑。

## Design gate

- [x] host 自查 prd-check
- [ ] Codex run 1

## Done when

- [ ] V1–V7 本機通過；V8 跑過並附數字；`make test` 除了起點就失敗的以外全綠；`make phone` 能編譯
- [ ] check-no-dependencies、list-tests --check、gitleaks
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA；**不 push**

## Must not

- 讓錄音路徑或音訊 callback 等待錄影；結束處理開始之後還寫入場次資料夾；場次資料夾裡出現沒寫完的影片。
- 上傳或把畫面送到任何服務；把真實的螢幕畫面放進 repo 或報告。
- 刪除、跳過或放寬任何既有測試；改 CI 設定求綠。
- 讀取鑰匙圈；改到負責人自己的設定；push、merge、force-push。
