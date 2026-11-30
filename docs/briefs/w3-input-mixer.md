# w3-input-mixer：即時翻譯頁下方的輸入面板（每個來源的音量、大小、靜音）

- Change class: D 多檔功能（即時音訊 callback、錄音中會一直更新的畫面、日誌多一種紀錄）
- Risk tags: 即時音訊執行緒（DESIGN.md 5.3）、錄音中的 CPU 預算（D31）→ Lane 維持 Strict
- Lane: Strict
- Input domain：1–4 個來源（電腦聲音、內建／藍牙／USB／iPhone 麥克風、測試用音檔）；大小 0–200%；錄音中、暫停中任意拖動與切換靜音；全部靜音；錄音中換來源（D35／F3）、裝置不見後縮小組合
- Branch: `task/w3-input-mixer`   Base: `task/w2-multi-source` ca0e1b9（W2 還沒合併；BR 決定合併方式後再 rebase）
- Builder: Claude Opus 5.5（medium）   Blind reviewer (planned): Codex（`review` profile）

## Goal

BR 的原話（2026-11-30）：「我是覺得即時翻譯下面可以秀出當前所有input的聲音，甚至可以讓我手動調整他的大小、是否靜音(對應電腦聲音所選擇的選項)」。

做到：錄音中，即時翻譯頁的字幕下面有一條「輸入」面板，來源選單勾的每一個來源一列：名稱、即時音量條、大小（0–200%）、靜音。調整立刻生效（不重新開始收音、不留空檔），只影響送去辨識與錄進音檔的那一路。

**延後**：錄音開始之前的試音（要在沒有場次時開收音）；分軌存檔；每個來源各自辨識；自動調整大小（AGC）。

## 現況（讀過的程式碼，base ca0e1b9）

- `CaptureMixer`（ThunderAudio）：`.mixed` 時開始前 `configure(_:)` 分組，callback 裡每個來源先平均、再相加、限幅；每個來源的「到目前為止最大音量」存在 atomic（`sourcePeaks`）。單一來源時不分組，單聲道直接寫進 RingBuffer。
- 錄音中的整體音量：`LiveRecording.level`，畫面上 `LevelMeterView`（AppKit 自己畫，D31）。
- 來源與選擇：`SourceSelection`／`sourceKeys`（F3），`LiveRecording.source`、`sourceDescription`。

## 設計（host 決定，builder 照做；有疑問回 host）

1. **混音的控制值**：每個來源一組 `gain`（0.0–2.0，預設 1.0）與 `muted`（預設 false），存成 atomic（Float 的位元），callback 只讀、不上鎖、不配置記憶體。混音順序：每個來源平均之後乘上 `muted ? 0 : gain`，再相加、限幅 ±1（現有的限幅）。
   - **單一來源也有一列**，同樣可以調：單一來源也走「一組」的路（或在現有的直接寫入路徑乘上 gain），但 **gain 是 1.0、沒有靜音時，輸出要和現在逐位元相同**（現有的 CaptureMixer 測試照樣通過，另加一個測試比對）。
   - **音檔來源**（測試用）不經過 `CaptureMixer`：`FilePlayer` 自己把音檔混成單聲道寫進 RingBuffer（`FilePlayer.swift` 約 60 行）。它也要接同一種控制值：寫進 RingBuffer 之前乘上 `muted ? 0 : gain`、限幅，並更新「最近音量」。來源鍵是 `file`。gain 1.0 沒靜音時輸出和現在逐位元相同。
   - **控制值的身分跟著「選擇」走**（`sourceKeys` 的鍵：`system`、裝置 UID、`""`＝系統預設的麥克風、`file`），不是跟著實際用的裝置、也不是串流的位置：系統預設的麥克風改用了別的裝置（fallback）時，那一列的名稱顯示實際的裝置，控制值仍是 `""` 那一組。`LiveRecording` 對外提供「目前每一列：來源鍵、顯示名稱、控制值、最近音量」，面板只讀它。
   - **初始值的順序**：一個來源加入收音時（開始錄音、換來源加進來、拿掉後又加回來），大小用 `sourceGains` 記住的值，沒有記過就是 100%；靜音一律是沒有。錄音中拖動滑桿時立刻寫回 `sourceGains`，所以「這一場的值」和「記住的值」不會分岔。換來源、裝置不見縮小組合時，還在的來源保留目前的大小與靜音。
2. **每個來源的即時音量**：每個來源多一個「最近的音量」atomic（這一次 callback 的峰值，乘上 gain 之前；靜音時照樣量，畫面上看得到它其實有聲音）。畫面和現有的 `LevelMeterView` 一樣直接把讀到的最新值換成亮幾格，不做衰減；更新頻率和它相同。`sourcePeaks`（到目前為止最大）保留給 diagnose。
3. **畫面：輸入面板**（字幕區下方，錄音中與暫停中顯示；沒在錄時不顯示）
   - 每個來源一列：名稱（和來源選單同一份名稱＋種類）、音量條、大小滑桿（0–200%，旁邊顯示數字，例如「100%」）、靜音按鈕（喇叭圖示，靜音時是劃掉的喇叭，滑鼠停留「靜音」／「取消靜音」）。
   - 面板可以收起來（標題列「輸入」，點一下收起或展開）。收起的狀態記在設定的 `inputPanelCollapsed`（Bool，預設 false，經過 AppSettings，所以自我檢查的 `-selfTestDefaultsSuite` 也適用）。收起時只剩標題列與一個小的總音量。
   - 音量條、數字這些會一直變的部分照 D31 用 AppKit 自己畫，SwiftUI 不參與每一次更新；拖動滑桿時才更新設定。錄音中的 CPU 不可以比 base 增加超過 1 個百分點：用 `make measure-recording`（看得到的視窗、取樣 process CPU）量 base（ca0e1b9）、面板展開、面板收起三次。`-reportPerf YES` 只報開始時間與主執行緒卡頓，只當補充。
   - 全部的來源都靜音時，面板標題顯示「全部靜音中」，收不到聲音的提醒不出現：`SilenceWarning.check` 多一個「全部靜音」的參數（是 true 時不提醒），App 的呼叫端照實傳入；變成全部靜音、以及取消全部靜音時，把「聽過聲音」（`heardSound`）與安靜的計數重設，之後照常計算。
   - 雙擊滑桿回到 100%。
4. **記住的值**：每個來源的大小記在設定（新的 UserDefaults 鍵 `sourceGains`：`[來源鍵: Double]`，來源鍵和 `sourceKeys` 同一種寫法）。**靜音不記**：每一場開始時都是沒有靜音（避免上一場靜音了忘記、下一場收不到聲音）。自我檢查用 `-selfTestDefaultsSuite`（F3）時寫進那個 suite。
5. **日誌與逐字稿**：靜音與取消靜音各記一筆新的日誌紀錄 `{"k":"mix","src":"電腦聲音","mute":true}`（只增不改：不認識的讀取端會跳過，`schemaVersion` 維持 1）；即時逐字稿寫「〔靜音：電腦聲音〕」「〔取消靜音：電腦聲音〕」。拖動大小不記（太頻繁）。DESIGN.md 5.9 節的日誌說明一起更新。
6. **和來源選單的分工**：來源選單的勾選＝要不要收這個裝置（改了會重新開始收音、有約 0.1 秒空檔）；輸入面板的靜音＝還在收，只是不送辨識、不錄進音檔（立刻、沒有空檔）。面板標題的滑鼠停留說明：「靜音：還在收音，只是不送辨識、不錄進音檔。要完全不用某個裝置，請在來源選單取消勾選。」
7. **測試用的啟動參數**：`-selfTestSourceSteps` 加動作：`mute=<來源>`／`unmute=<來源>`、`gain=<來源>:<0–200>`、`reset=<來源>`（和雙擊滑桿同一個方法）、`collapse`／`expand`（來源用 `system`、`builtin`、`file` 或 UID）。這些動作**必須呼叫面板的控制項呼叫的同一個 AppModel 方法**。每個動作之後與每秒印 `selfTest: step … → rows=[<來源鍵>:<名稱>:<大小%>:<靜音>:<最近音量>] collapsed=<是否> silence.quiet=<安靜的秒數> banner=<橫幅>`，其中 rows 讀的是**面板顯示用的同一份資料**（不是另外算）。自我檢查結束時印每個來源最後的音量峰值，以及 `sourceGains`、`inputPanelCollapsed` 的值；用同一個 suite 重開時開始前印出還原的值。
   - 面板的滑桿與靜音按鈕本身有沒有接到那個方法，看 diff 與 BR 操作（D10）確認。
8. 文件：DESIGN.md 4.3 節（輸入面板）、5.4 節（混音的控制值）、5.9 節（`mix` 紀錄）；第 11 節新增 `F4`（靜音在混音裡做、不記靜音的理由；不選的做法：靜音＝取消勾選（有空檔、要重新開始收音）、記住靜音（下一場可能收不到聲音））。

## Scope

- May change：`ThunderAudio/CaptureMixer.swift`、`FilePlayer.swift`（音檔來源的控制值）、`AudioCapture.swift`（把控制值接到 mixer 與 FilePlayer）、`ThunderSession/LiveRecording.swift`、`RecordingSession.swift`（`mix` 紀錄）、`ThunderCore` 的日誌型別與即時逐字稿（加 `mix`）、`ThunderUI/`（新檔：面板的狀態與文字的純函式）、`App/Sources/ThunderFlow/`（LiveView、新的 AppKit 面板檔、AppModel 的混音部分、AppSettings 的 `sourceGains`、ThunderFlowApp 的自我檢查）、對應的 `Tests/`、DESIGN.md、TESTS.md。
- Must not touch：來源選單與 F3 的行為、`ThunderEngines/`、W1a／W1b 的功能、`iOS/` 的行為（iPhone 版要能編譯；iPhone 不顯示面板）、其他預設值。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 D1–D10。
- 測試先行：先提交會失敗的測試（`test:`），再實作（`feat:`）。
- 跑測試：`/private/tmp/claude-501/-Users-br--t3-scratch-2026-11-25-https-github-com-ruan330-thunderflow-ec8f906d/b80a7cf9-7576-4950-90ca-880462debe32/scratchpad/swift-clt test --package-path Packages/ThunderKit [--filter X]`；打包 `PATH=/Library/Developer/CommandLineTools/usr/bin:$PATH make app`；`make phone`。
- 起點就失敗的 2 個 CAF 測試、機器忙時的逾時：分開列。
- Live smoke required：yes。自我檢查開始錄音一定要 Key，所以 **D8、D9 由 host 跑**；builder 交付時附上要跑的指令。builder 不讀鑰匙圈。

## Design gate

- [x] host 自查 prd-check
- [x] Codex（gpt-6.1-sol high）run 1：REVISE，4 個 P1（音檔來源不經過 mixer、builder 沒有 Key 跑不了 App 的整場、App 入口的流程沒被驗到（暫停中調整、雙擊、收起、重開、全部靜音時的提醒）、`-reportPerf` 不量 CPU）、4 個 P2（控制值的身分、初始值的順序、收起狀態的鍵、音量條的衰減）。全部改進第 1、2、3、7 點、Tests 與 D1、D5、D7–D10
- [x] run 2（verify）：P1-1、2、4 與 P2-1、3、4 FIXED；P1-3 PARTIAL（全部靜音時的提醒沒有確定會紅的入口驗證；重開的還原檢查用的是預設的 100%）、P2-2 PARTIAL（D4 和 D5 對新加入的大小說法不一致）；沒有新的 P1。
- [x] 上限 2 次已用完，host 依 run 2 的具體說明補上：第 3 點全部靜音時重設 `heardSound` 與計數、`SilenceWarning.check` 多一個參數；第 7 點每秒印 `silence.quiet`；D8 (1)(2) 還原 70%、(3) 用 quiet 超過門檻但不提醒當判準；D4 改成用記住的大小。不再跑第 3 次，盲審 round 1 一併核對

## Done when

- [ ] D1–D7 本機通過；`make test` 除了起點就失敗的以外全綠；`make phone` 能編譯；D8、D9 的指令交給 host
- [ ] `Scripts/check-no-dependencies.sh`、`Scripts/list-tests.py --check` 通過；gitleaks 乾淨
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA；**不 push**

## Must not

- 在即時音訊 callback 裡配置記憶體、上鎖、寫 log、等待；讓錄音路徑等待畫面。
- 刪除、跳過或放寬任何既有測試；改 CI 設定求綠。
- 讀取鑰匙圈、把任何憑證寫進檔案或 log；改到負責人自己的設定。
- push、merge、force-push。

## 審查與驗收紀錄（host）

- Builder：Claude Opus 5.5 medium（T3 child），最後 head 9963805。
- 盲審 Codex gpt-6.2-astra high：round 1（5fe22be）CHANGES：2 個 P1（換來源途中面板的鍵和名稱兜錯、分組改單一來源後仍走分組的路且可能指向已釋放的控制值）、3 個 P2（全部靜音時已顯示的提醒不收、沒給樣本的來源音量不歸零、空的 RingBuffer 讓分組檢查白過）；突變：音檔 gain 改成 1 → 紅；分組大小不是 1 就不寫 → 沒紅（P2-3）；拿掉全部靜音的判斷 → 紅。round 2（a587d6a）：P1 兩個與 P2-1 FIXED、沒有新的 P0/P1，P2-2、P2-3 PARTIAL，VERDICT HOST。host 交 builder 修完（9963805），host 自己核對 red→green（`allGroupedInputsMissingClearLatestLevels` 修前紅、修後 40 個相關測試全綠）；`mix` 沒有 `at` 的舊格式容錯：declined（只存在沒釋出的 5fe22be）。
- Host 決定：`mix` 紀錄加 `at`（音訊時間）；`SessionTestSupport.swift` 的編譯相容一行與 `Scripts/measure-recording.sh --panel` 核准。
- Host 實機（真的服務）：D8 (1)(2) 在 5fe22be 與 9963805 各跑一次：每一步的 rows 照預期、暫停中改的值繼續後還在、reset 100%、靜音那段整體音量 0.0、日誌兩筆 `mix`（9963805 帶 at 6.04／11.28）、同一個 suite 重開還原 70% 與收起。D8 (3)（真的麥克風與系統音訊，9963805，BR 2026-11-30 08:47 按了允許之後跑完）：`mixed:system,builtin` 兩個都靜音後 `silence.quiet` 從 0.75 一路加到 16.75 秒，橫幅始終沒有收不到聲音的提醒；20 秒取消靜音後歸零、整體音量回到 0.05–0.06。單一麥克風的對照組（靜音再取消）同樣沒有提醒。沒驗到：標題「全部靜音中」（自我檢查沒印標題，截圖在取消靜音之後）。兩場剛好碰上網路不通，都沒有字幕（重跑音檔來源正常），因此發現下面的 follow-up。D9：見下方數字。
- D9（host，9963805，`make measure-recording` 看得到的視窗，每種 3 輪取中位數；機器負載 7–14，另一個 builder 同時在跑）：base（ca0e1b9）6.5%（6.5／5.3／6.9）、面板展開 6.1%（6.1／6.1／6.6）、面板收起 7.2%（7.5／7.2／6.1）。同一種設定各輪就差到 1.6 個百分點，雜訊比面板的差距大；展開沒有比 base 高，收起高 0.7 是雜訊範圍。較早一輪（5fe22be，負載 9–17）：base 5.4／5.3、展開 5.6／5.7、收起 5.0。判定：沒有量到面板造成的增加；建議在空閒的機器上複量。base 本身就超過 5% 的預算（上游已知的 P9）。
- 注意：`measure-recording.sh` 每次都會重新打包它所在 worktree 的 App；量 base 時重新打包了 `wt-w2`，而負責人那時開著 `wt-w2` 的 App（PID 12479，02:44 啟動）。之後量 base 改用另一份副本，不再動 `wt-w2`。
