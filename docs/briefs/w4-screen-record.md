# w4-screen-record：畫面紀錄（W4a 換頁存圖＋旁邊的畫面面板＋可調品質與負擔；W4b 錄影與碼率）

- Change class: D 多檔功能（新權限、新的擷取、新檔案與日誌紀錄、給 agent 的提示多一行）
- Risk tags: 隱私（螢幕內容）、權限（螢幕錄製）、常駐指示（agent 提示文字）、錄音中的 CPU 預算 → Lane 維持 Strict
- Lane: Strict
- Input domain：一台 Mac（macOS 15 以上；這台是 macOS 26）；擷取一個視窗或一個螢幕；畫面靜止很久（投影片）或一直在變（影片、捲動）；接電源／用電池／低耗電模式／機器過熱；錄音中、暫停中開關；權限未決定／拒絕／被系統要求再確認；視窗關掉或螢幕拔掉；一場 0–3 小時
- Branch: `task/w4a-screen-stills`   Base: W3 完成後的 head（W3 與 W4a 都改即時翻譯頁的版面，依序做）
- Builder: Claude Opus 5.5（medium）   Blind reviewer (planned): Codex（`review` profile）

## Goal

BR 的原話（2026-11-30）：「另外還有把螢幕畫面擷取也做進來在旁邊，甚至可以調整碼率、fps之類的？可以調整系統的負擔？」。更早（2026-11-28）：持續擷取、品質與耗電可以選、不做 OCR。

分兩步，一步一波：

- **W4a（本 brief 的範圍）**：錄音中可以打開「畫面紀錄」，擷取一個視窗或螢幕；畫面**明顯換了**才存一張圖（投影片換頁），日誌記時間，agent 讀得到；即時翻譯頁右邊有可以收起的「畫面」面板：最新的畫面、存了幾張、目前的負擔、設定（預設檔＋自訂 fps、解析度、存圖品質、換頁門檻）；用電池、低耗電、過熱時自動降級。
- **W4b（下一波，先寫設計、不在本波做）**：「錄影」模式，連續錄成 HEVC 影片，可以調 fps、解析度、**碼率**。

**延後**：畫面的解讀（交給 agent，不做 OCR）；`transcript.md` 裡插入圖；擷取好幾個視窗。

## 現況

- App 沒有任何螢幕擷取（D6 為了不要「螢幕錄製」權限，系統音訊用 Process Tap）。這一波第一次需要這個權限，只在使用者打開畫面紀錄時才要。
- 場次資料夾、日誌（`journal.jsonl`）、即時逐字稿、`live-status.json`（F1）與 agent 提示（F1、A2 測試逐字比對）。

## 設計（host 決定，builder 照做；有疑問回 host）

1. **擷取**：ScreenCaptureKit 的 `SCStream`。目標用系統的選擇器 `SCContentSharingPicker` 選（一個視窗或一個螢幕）；不自己列視窗。輸出：BGRA、輸出尺寸依設定（長邊像素），`minimumFrameInterval` 依設定，`queueDepth` 3。callback 在自己的 dispatch queue，**和錄音路徑完全分開**：不碰 RingBuffer、不讓 `RecordingSession.process` 等待任何東西。
2. **只處理有變的格子**：只看 `SCFrameStatus.complete` 的格子（畫面沒變時系統標 idle，不處理）。每張 complete 的格子縮成小灰階圖（例如 64×36），和「上一張存下來的」比平均差異；超過換頁門檻、而且距離上一張至少「最短存圖間隔」、這一分鐘還沒到上限，才存。比較與節流是純函式，有測試。
3. **存檔**：`<場次>/frames/NNNN-HHhMMmSSs.heic`（序號＋錄音時間），HEIC 用 ImageIO 在背景寫（品質依設定）；寫不出來只記 log 與一次橫幅，不影響錄音。日誌新增兩種紀錄（只增不改，`schemaVersion` 維持 1）：
   - `{"k":"screen","on":true,"target":"<視窗標題或螢幕名稱>","preset":"standard"}`／`{"k":"screen","on":false,"why":"user|paused|stopped|targetGone|thermal|denied"}`
   - `{"k":"frame","at":<錄音的音訊時間>,"file":"frames/0001-00h01m12s.heic","w":1600,"h":900}`
   - 即時逐字稿在那個位置寫「〔畫面：frames/0001-00h01m12s.heic〕」；`session.json` 加 `frameCount`（可省略）。
4. **給 agent**：`live-status.json` 的 `files` 加 `"frames":"frames/"`（有存過圖才有值）與頂層 `"frameCount"`；agent 提示在「錄音中的即時逐字稿」那一行之後加一行：`- 畫面：{byIdPath}/frames/（投影片換頁時存的圖，檔名有錄音時間；即時逐字稿裡的〔畫面：…〕標出位置）`。這會改到 A2 的逐字比對：**用獨立的 `test:` 提交更新 A2 的預期文字**（host 核准；理由：規格改了），不可以放寬比對。
5. **預設檔**（設定頁「畫面紀錄」區，也可以在面板的設定裡選）：

   | 預設檔 | 最高頻率（每秒幾格） | 長邊 | 存圖品質 | 每分鐘最多 | 換頁門檻 |
   |---|---|---|---|---|---|
   | 省電 | 0.5 | 1280 px | 0.6 | 4 張 | 高 |
   | 標準（預設） | 1 | 1600 px | 0.75 | 8 張 | 中 |
   | 清晰 | 2 | 2560 px（不超過原尺寸） | 0.85 | 20 張 | 低 |
   | 自訂 | 0.2–5 | 960–原尺寸 | 0.5–0.95 | 1–60 | 低／中／高 |

   「換頁門檻」的數值（低／中／高對應的平均差異）由 builder 用投影片與影片實測後定，寫進 DESIGN.md。另有「包含滑鼠游標」（預設關）。
6. **自動降級**（看系統狀態，不輪詢：`ProcessInfo` 的低耗電與溫度通知、電源來源的通知）：用電池 → 降一級（標準→省電；清晰→標準；自訂不動）；低耗電模式 → 省電；溫度 `serious` → 暫停畫面紀錄、橫幅「Mac 太熱，畫面紀錄先暫停，錄音照常」；回到 `nominal`／`fair` 自動繼續。降級時面板顯示「目前：省電（用電池自動降級）」。規則是純函式，有測試。
7. **畫面面板**（即時翻譯頁右邊，可以收起；收起時只剩一條窄邊，顯示紅點＋張數）：
   - 最新存下的那一張（縮圖，點一下用「預覽程式」打開原圖）、下面一排最近 6 張的小縮圖。
   - 一行狀態：「畫面紀錄中 · 已存 12 張 · 38 MB · 目前：標準」。
   - **負擔**：「負擔：App CPU 11%（其中畫面 2%）」，每 2 秒更新；App CPU 用 `task_info` 的執行緒時間算，畫面那部分用擷取 callback 與存檔花的時間算。數字照 D31 用 AppKit 自己畫。
   - 按鈕：「開始畫面紀錄…」（打開系統選擇器）／「停止畫面紀錄」／「換一個視窗…」；設定（齒輪）：預設檔與自訂的值，改了立刻套用（`SCStream.updateConfiguration`）。
   - 沒在錄音時面板顯示「開始錄音後可以打開畫面紀錄」。
8. **權限**：第一次打開時 macOS 會問「螢幕錄製」。被拒或之後被關掉：面板顯示「沒有螢幕錄製的權限。請到「系統設定 → 隱私權與安全性 → 螢幕與系統錄音」允許 ThunderFlow，然後再按一次開始畫面紀錄。」，日誌記 `screen on:false why:denied`。錄音不受影響。
9. **生命週期**：每一場開始時畫面紀錄是關的（不記住開或關；預設檔記住）。暫停錄音 → 暫停擷取；繼續 → 繼續；停止錄音 → 停止擷取、等存檔寫完才進入結束處理的搬移（最多等 3 秒，超過就放棄沒寫完的那一張並記 log）。目標視窗關了或螢幕拔了 → 停止，橫幅說明，日誌 `why:targetGone`。
10. **隱私**：圖只存在這一場的資料夾，App 不上傳；設定頁的說明：「畫面紀錄只存在這台 Mac 的場次資料夾。複製給 agent 時，agent 讀得到這些圖。」報告與測試資料只用合成畫面。
11. **測試用的啟動參數**：`-selfTestScreen ownWindow`：自我檢查時，App 開一個自己的測試視窗，每 3 秒換一張合成投影片（純色＋大字的序號），擷取那個視窗（不經過系統選擇器）；`-selfTestScreenPreset saver|standard|sharp`；結束時印 `selfTest: screen frames=<張數> bytes=<大小> cpu.app=<%> cpu.screen=<%>`。（隱藏執行時視窗能不能被擷取要實測；不行就改成看得到的小視窗並回報 host。）
12. 文件：DESIGN.md 4.3 節（畫面面板）、4.7 節（設定）、5.x 新增「畫面紀錄」一節、5.9 節（`screen`／`frame` 紀錄、`frames/`、`frameCount`）、F1 的 agent 提示；第 11 節新增 `F5`（換頁才存圖、不做 OCR、預設關的理由；不選的做法：固定間隔截圖（靜止時浪費）、一開始就錄影（耗電與容量）、自己列視窗（要另外處理私密視窗））。

### W4b（下一波，先記下設計，不在本波做）

- 「錄影」預設檔：連續錄成 `screen.mov`（HEVC），fps 1–30（預設 10）、長邊 720–原尺寸（預設 1920）、**碼率 0.5–8 Mbps**（預設 2 Mbps，約每小時 0.9 GB）。
- 做法（推論，要實測）：系統現成的錄影輸出（`SCRecordingOutput`）可以選編碼與檔案格式，但沒有看到碼率的設定；要能調碼率，改用 `AVAssetWriter` 接 `SCStream` 的格子，用 VideoToolbox 的 HEVC 與 `AverageBitRate`。
- 日誌記影片開始時的錄音時間，讓影片和逐字稿對得上；面板顯示目前的碼率與檔案大小；負擔顯示同 W4a。

## Scope（W4a）

- May change：新的 `ThunderUI`／`ThunderCore` 檔（存圖判斷、節流、預設檔、降級規則、日誌型別）、`ThunderSession`（`screen`／`frame` 紀錄、`session.json` 的 `frameCount`、即時逐字稿、`live-status.json` 與 agent 提示）、App 裡新的檔案（擷取的轉接、面板、設定區）、`LiveView.swift`（加面板）、`AppModel.swift`（畫面紀錄的狀態）、`SettingsView.swift`、`AppSettings.swift`、`ThunderFlowApp.swift`（自我檢查）、`Info.plist`（如需要）、對應的 `Tests/`（含 A2 的預期文字，獨立提交）、DESIGN.md、TESTS.md。
- Must not touch：收音與混音（W2／W3）、`ThunderEngines/`、翻譯與轉錄設定、`iOS/` 的行為（iPhone 版不顯示、要能編譯）、其他預設值。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 E1–E12。
- 測試先行；跑測試與打包的指令同 W3 brief。
- 每次重新打包後，第一次擷取螢幕會再問「螢幕錄製」權限：live 檢查集中在最後一個 build，由 host 請 BR 按一次「允許」。
- Live smoke required：yes（E10–E12）。

## Design gate

- [x] host 自查 prd-check
- [ ] Codex（`review` profile）run 1

## Done when

- [ ] E1–E9 本機通過；`make test` 除了起點就失敗的以外全綠；`make phone` 能編譯
- [ ] `Scripts/check-no-dependencies.sh`、`Scripts/list-tests.py --check` 通過；gitleaks 乾淨
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA；**不 push**

## Must not

- 讓錄音路徑或音訊 callback 等待畫面擷取或存檔。
- 上傳或把畫面送到任何服務；把真實的螢幕畫面放進 repo 或報告。
- 刪除、跳過或放寬任何既有測試（A2 只能照新的規格更新預期文字，獨立提交）；改 CI 設定求綠。
- 讀取鑰匙圈、把任何憑證寫進檔案或 log；改到負責人自己的設定。
- push、merge、force-push。
