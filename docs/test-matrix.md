# 驗收矩陣（fork：br/live-context）

Host 擁有這份檔案，派工前寫好。builder 只能補「測試位置」與結果，不能刪、跳過或放寬任何一列。
每一列從真正的入口描述行為；builder 自己的測試只是輔助證據。標明每列是真的服務、mock 還是沒跑。

## W1a agent 入口（brief：`docs/briefs/w1a-agent-entry.md`）

Input domain：一台 Mac、Library 0–5,000 場、任何 Unicode 標題、本機或 iCloud 的 Library（可能暫時讀不到）、Finder 在同一層改名／搬動、異常結束後重啟、短碼相同的兩場。

| 列 | 驗收（入口看到的行為） | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| A1 | 同一個 UUID 永遠得到同一個短碼 `TF-` ＋前 6 碼大寫十六進位 | ThunderKit 公開 API | unit | 盲審 | 改成取後 6 碼 → 紅 | synthetic | `ThunderUITests/AgentPromptTests`：shortCode、paths | yes | |
| A2 | 提示文字和 brief 第 4 點逐字一致；空欄位是「（無）」，`{elapsed}` 是 時:分:秒，`{byIdPath}` 是 UUID 的入口（不是短碼） | ThunderKit 公開 API | unit | 盲審 | 改一個字或改用短碼路徑 → 紅 | synthetic | `ThunderUITests/AgentPromptTests`：fullText、emptyFields、noAliasPath | yes | 用固定的場次資訊比對整段文字 |
| A3 | 開始錄音後 `by-id/<UUID>`、`by-id/TF-…`、`current` 都指向工作目錄裡這一場；hub 不存在時自動建立 | ThunderKit（hub 元件，暫存資料夾） | unit | 盲審 | 不建 current → 紅 | synthetic | `ThunderUITests/AgentHubTests`：recordingStarted、atomicLinks | yes | |
| A4 | 結束處理每一步之後（含搬進 Library、自動命名改名）與使用者改名之後，by-id 指向新的資料夾；`current` 在停止後消失 | ThunderKit | unit | 盲審 | 改名不更新 → 紅 | synthetic | `ThunderUITests/AgentHubTests`：stopping；`AgentFinalizationTests`：followsEveryStep、followsRegeneratedSummary | yes | |
| A5 | 重新整理：在 Library 同一層被改名的場次修正連結；確認不見（不在清單、目標不存在）的連結移除；根目錄讀不到時一條都不移除 | ThunderKit | unit | 盲審 | 讀不到時也移除 → 紅 | synthetic | `ThunderUITests/AgentHubTests`：renamedInFinder、removesMissing、bothRoots、unreadableRootKeepsLinks、permissionDeniedKeepsLinks | yes | 用不存在或沒有權限的根目錄模擬 |
| A6 | 短碼相同的兩場：先占的保留別名，第二場不覆蓋、仍有 UUID 入口；先占的那一場消失後，下次重新整理第二場接手別名 | ThunderKit | unit | 盲審 | 覆蓋別名 → 紅 | synthetic（刻意相同前綴的 UUID） | `ThunderUITests/AgentHubTests`：sameShortCode、ownerRenamedKeepsAlias | yes | |
| A7 | `live-status.json` 的欄位與來源照 brief 第 3 點；`state` 跟著開始／暫停／繼續／按停止（finishing）／完成（finished）變化；`files` 只列存在的檔案；寫好 `transcript.md`、刪掉即時逐字稿之後，state 還是 finishing 時 `files.transcript` 就有值、`files.live` 是 null | ThunderKit | unit | 盲審 | 等到 finished 才給 transcript → 紅 | synthetic | `ThunderUITests/LiveStatusTests`：fields、files、json、stateFromMeta、followsRecording；`AgentFinalizationTests`：transcriptBeforeFinished、laterStepFails、summaryFails；`ThunderSessionTests/SessionSourcesTests` | yes | 結束處理後面的步驟失敗時也要驗 |
| A8 | 錄音中連續新增很多行時，`live-status.json` 最多每 2 秒寫一次，最後一次一定反映最新行數；寫入不在 `RecordingSession.process` 裡 | ThunderKit（假時鐘） | unit | 盲審 | 拿掉節流 → 紅 | synthetic | `ThunderUITests/LiveStatusTests`：throttle、noChangeNoWrite | yes | 搭配讀 diff 確認不在錄音路徑 |
| A9 | 隱藏的自我檢查用合成音檔跑一整場：錄音中與結束後印出 by-id 指向、`current` 有無、`live-status.json` 的 state 與 files；錄音中與結束後各按一次「複製給 agent」（同一個動作），印出的剪貼簿內容就是提示；結束後 by-id 指向 Library 的資料夾、state＝finished、files.transcript 有值；即時頁截圖看得到短碼 | App（`-selfTestFile -agentPath`） | live smoke＋e2e | host | — | 真的服務（約 US$0.03） | 手動，指令附在 PR | no | 附 head SHA 與截圖 |
| A10 | 異常結束後重啟：`current` 被移除；留在工作目錄的那一場 `live-status.json` 是 interrupted、by-id 仍指向它；選「完成」後照一般流程走到 finished；選「之後再說」維持 interrupted、不做結束處理 | ThunderKit（模擬留在工作目錄、state 是 recording 的場次）＋App 的復原流程讀 diff | unit | 盲審 | 啟動時沒改成 interrupted → 紅 | synthetic | `ThunderUITests/AgentLaunchTests`：interruptedOnLaunch、finishAfterInterrupted | yes | |
| A11 | 這個功能之前就存在、沒有 `live-status.json` 的場次：啟動時不補寫；在詳細頁按「複製給 agent」時才寫出狀態檔與 by-id，再複製；寫不進去時不複製、顯示錯誤 | ThunderKit（準備動作）＋自我檢查 | unit | 盲審 | 啟動時批次補寫、或寫失敗仍複製 → 紅 | synthetic | `ThunderUITests/AgentLaunchTests`：noBackfillOnLaunch、prepareCopyWritesStatus、prepareCopyWhileRecording、prepareCopyFailsWhenFolderReadOnly、prepareCopyFailsWhenHubBlocked | yes | |

## W1b 處理等級（brief：`docs/briefs/w1b-translation-tiers.md`）

Input domain：tier nil／priority；scope 全部／只定稿；hedge 0.5–10 秒；give-up 2–30 秒；整句模式與暫定譯文的四種組合。

| 列 | 驗收 | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| B1 | scope＝全部時行為和現在完全相同（既有 `ServiceTierTests` 不改、照樣通過） | ThunderKit | unit | 盲審 | — | synthetic | `ServiceTierTests`（未改）；`ServiceTierScopeTests`「預設的範圍是全部」「範圍是全部：每一種請求都帶 priority」（8 種組合） | yes | |
| B2 | scope＝只定稿：逐段定稿、整句、定稿的重試與備援帶 priority；逐段暫定與整句暫定是 nil | `TranslationPlanner` | unit | 盲審 | 暫定也帶 → 紅 | synthetic | `ServiceTierScopeTests`「只加速定稿：…」（8 種組合）、「簡體字的重試沿用定稿的處理等級」；`EngineStatisticsTests` | yes | 整句模式與暫定譯文的四種組合都要涵蓋 |
| B3 | serviceTier 是 nil 時，任何 scope 下所有請求都是 nil | `TranslationPlanner` | unit | 盲審 | | synthetic | `ServiceTierScopeTests`「沒有指定處理等級：不論範圍，所有請求都不帶」（8 種組合 × 2 種範圍） | yes | |
| B4 | 請求統計：腳本化輸入造出備援、重試、取消各至少一次，統計的每個數字都對 | `TranslationPlanner`／引擎的公開讀法 | unit | 盲審 | 備援不計 → 紅 | synthetic | `TranslationStatisticsTests`（在 `ServiceTierScopeTests.swift`）；引擎的讀法 `EngineStatisticsTests` | yes | |
| B5 | `TranslationSpeed`：只有舊鍵 true → all；只有舊鍵 false 或都沒有 → off；新鍵與舊鍵都有時用新鍵；三種選項對到正確的 (tier, scope) | ThunderKit | unit | 盲審 | 舊鍵沒轉或新鍵不優先 → 紅 | synthetic | `TranslationSpeedTests` | yes | |
| B6 | `thunderbench live --dry-run` 搭配每個新參數，印出的「設定：」行反映那個參數；超出範圍、非數字、hedge ≥ give-up、未知 scope 時印「參數錯誤」並以非 0 結束；不需要 API Key | CLI | e2e（不連網） | host（盲審可跑） | 拔掉任何一個參數的接線 → 印出的值不變 → 紅 | — | 手動，指令附在 PR（builder 跑過的 `thunderbench live --dry-run …` 指令與輸出在 W1b 的 builder 報告） | no | |
| B7 | 對真的服務的實驗：三段 10 分鐘語料（講座、ES2004a、EN2002a）各跑一次 `--service-tier priority --tier-scope finals`。**驗收條件**：請求統計顯示逐段暫定與整句暫定的 priority 是 0、定稿類全部是 priority；新產生的 `events.jsonl` 能被 `provisional-sim.py real` 讀進來；隱藏的自我檢查以 `-translationSpeed finals` 開始時印出 tier=priority scope=finalsOnly。**實驗結果**（白字與第一個中文字的中位數／P95，和 `f1-tier-baseline-report.md` 的基準與「全部」比較）照實寫進報告交給 BR，不是通過條件：結果不好也是有效的結論，決定預設值的是 BR | CLI＋App（真的服務） | live smoke | host | 統計顯示暫定帶 priority → 紅 | 真的服務（約 US$0.6） | 手動 | no | 附 head SHA |
