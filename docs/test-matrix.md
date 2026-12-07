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

## W2 多來源收音（brief：`docs/briefs/w2-multi-source.md`）

Input domain：一台 Mac；輸出是內建喇叭、耳機孔、藍牙耳機、USB、HDMI；輸入是內建、藍牙、USB、iPhone、虛擬裝置；錄音中接上或拔掉；同時選 1–4 個來源。

| 列 | 驗收（入口看到的行為） | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| C1 | 選單項目照 brief 第 4 點：電腦聲音、每個裝置一列（名稱＋種類：內建→電腦、藍牙／藍牙 LE→藍牙、USB→USB、接續互通相機→iPhone、其他不標）、「系統預設的麥克風（開始時決定）」、音檔；藍牙那一列與系統預設那一列有 brief 的說明文字 | ThunderKit 公開 API（純函式） | unit | 盲審 | 藍牙標成電腦 → 紅 | synthetic 裝置清單 | | yes | |
| C2 | 勾選規則：可以複選；「系統預設的麥克風（開始時決定）」與其他互斥；取消最後一個不動作；標題一個時是名稱、兩個以上用「＋」連起來 | ThunderKit 公開 API | unit | 盲審 | 允許全部取消 → 紅 | synthetic | | yes | |
| C3 | 設定：新鍵 `sourceKeys` 優先；沒有新鍵時舊鍵 `sourceKey` 讀成一個；只選一個時對應到原本的 `.systemAudio`／`.microphone`，兩個以上才是 `.mixed`；記住的裝置不在時用還在的，全部不在時用系統預設並說明 | ThunderKit 公開 API | unit | 盲審 | 單選也變成 `.mixed` → 紅 | synthetic | | yes | |
| C4 | 混音：兩個來源、一個靜音時另一個的音量不變（不被平均掉一半）；兩個都有聲音時相加並限幅在 ±1；不屬於選到的來源的串流不混；只有一個來源時和現在的結果完全相同；從非主執行緒呼叫、不配置記憶體 | ThunderKit（`CaptureMixer`，合成的 AudioBufferList） | unit | 盲審 | 改回全部平均 → 紅 | synthetic | | yes | 既有 CaptureMixer 測試不改 |
| C5 | `.mixed` 的 aggregate 組成（純函式）：選到的麥克風是子裝置、主裝置是第一個（內建優先）、其他子裝置與擷取點開 drift compensation、私有；沒選電腦聲音時沒有擷取點；系統音訊的組成照第 1 點實驗的選擇 | ThunderKit 公開 API | unit | 盲審 | 主裝置不是內建 → 紅 | synthetic UID | | yes | |
| C6 | `CaptureWatch`：`.mixed` 裡任何一個麥克風不在 → deviceLost；含電腦聲音且預設輸出換了 → 依第 6 點與實驗結果；不含電腦聲音時輸出換了 → 不重建；單一來源的判斷和現在相同 | ThunderKit 公開 API | unit | 盲審 | 漏掉第二個麥克風 → 紅 | synthetic | | yes | 既有 CaptureWatch 測試不改 |
| C7 | 裝置不見後重新開始用的組合：剩下還在的；一個都不剩且沒有電腦聲音 → 系統預設的輸入；拿掉的裝置接回來不自動加回 | ThunderKit 公開 API（純函式）＋`LiveRecording` 用假的收音來源 | unit | 盲審 | 接回來自動加回 → 紅 | synthetic | | yes | |
| C8 | 回音提醒：電腦聲音＋麥克風且輸出是內建喇叭、HDMI、DisplayPort、AirPlay、判斷不出來 → 提醒；輸出是耳機孔、藍牙、USB → 不提醒；只有一個來源 → 不提醒；文字照 brief 第 7 點 | ThunderKit 公開 API | unit | 盲審 | 耳機也提醒 → 紅 | synthetic | | yes | |
| C9 | 錄音中改勾選：日誌一筆 `sourceChanged`、`src` 與逐字稿的「〔音訊來源：電腦聲音＋…〕」、`session.json` 的來源列出用過的組合；新組合開始不了時改回原本的接著錄 | ThunderKit（`LiveRecording`，假的收音來源） | unit | 盲審 | 不記 sourceChanged → 紅 | synthetic | | yes | |
| C10 | 實機（這台 Mac，內建喇叭與內建麥克風）：(1) 第 1 點的實驗三種組成 (a)(b)(c) 各自有播放／沒播放的 `ratio` 與 discontinuity，(c) 印出 stream usage 讀回的值；(2) `-diagnoseCapture` 用 `mixed:system,builtin`：沒有 App 播放時擷取點那一組最大音量正好 0、麥克風那一組 > 0；系統音量 0 加 `afplay` 時擷取點那一組 > 0、麥克風那一組接近底噪；兩種情況 ratio 都在 0.98–1.02（對照交換或重複時至少一種失敗）；(3) 隱藏的自我檢查 `-selfTestSource mixed:system,builtin` 跑一整場，`session.json` 的來源是「電腦聲音＋MacBook Pro 麥克風」、有字幕；(4) 選單截圖看得到勾選與種類 | App（`-diagnoseCapture`、`-selfTestSource`） | live smoke＋e2e | builder 跑 (1)(2)(4)，host 跑全部 | — | 真的裝置；(3) 真的服務（約 US$0.03） | 手動，指令附在報告 | no | 附 head SHA |
| C11 | BR 操作（戴 AirPods）：選「電腦聲音＋電腦麥克風」錄一段，耳機聽到的音質不變（`-diagnoseCapture` 印的輸出取樣率開始前後相同）、字幕有現場的話也有電腦播放的話；改選 AirPods 的麥克風也能錄；錄音中拿下 AirPods，接著用剩下的來源錄 | App（BR 用滑鼠操作） | manual | BR | — | 真的裝置與服務 | 使用教學的「試一次」 | no | host 記結果 |
| C13 | 從 App 的真正入口操作：隱藏的自我檢查用 `-selfTestSource mixed:system,builtin -selfTestSourceSteps "5:pause;8:sources=builtin;11:resume;15:sources=mixed:system,builtin"`，每一步印出的來源字串與狀態照預期；`session.json` 的來源列出兩種（「電腦聲音＋MacBook Pro 麥克風」「MacBook Pro 麥克風」，重複的只列一次）；日誌在 8 秒與 15 秒附近各一筆 `sourceChanged`；結束後印出的 `sourceKeys` 是最後的選擇；開始之後「用音檔當來源」不能選（截圖或印出選單狀態）；(2) 用同一個 `-selfTestDefaultsSuite`、不給 `-selfTestSource` 再跑一次，印出的 restored sourceKeys 與來源是上一次最後的選擇；(3) 加 `-simulateMicrophoneDenied YES`：從「電腦聲音」開始、5 秒時 `sources=mixed:system,builtin`，印出來源仍是「系統音訊」、橫幅是 brief 第 4 點的文字、日誌沒有 sourceChanged；同一個參數直接用 mixed 開始時不開始錄音、印出 brief 的橫幅；全程不改負責人自己的設定 | App（`-selfTestSourceSteps`，走選單同一個方法） | e2e＋live smoke | host | `sources=` 另寫一條路或不記 sourceChanged → 紅 | 真的裝置與服務（約 US$0.03） | 手動，指令附在報告 | no | 附 head SHA |
| C14 | 權限（C13 (3) 是從入口的驗證）：組合裡有任何麥克風時，開始與換組合之前都要確認麥克風權限；錄音中換組合被拒時不換、繼續用原本的來源、橫幅照 brief 第 4 點；只有電腦聲音時不問麥克風權限 | ThunderKit 公開 API（決定要不要問、被拒時怎麼做的純函式）＋讀 diff 確認 App 兩個入口都呼叫它 | unit | 盲審 | 換組合時不問權限 → 紅 | synthetic | | yes | 真的系統設定裡關掉權限沒有自動測試，記為未驗 |
| C15 | 縮小後的組合有記下來：`.mixed` 裡一個麥克風不見 → 日誌的 gap 原因是 `deviceLost`、帶新的 `src`，`session.json` 的來源加上縮小後的組合；接回來不自動加回；之後再重新開始（例如喚醒）用縮小後的組合；單一麥克風不見改用系統預設時也帶 `src` | ThunderKit（`LiveRecording`＋`RecordingSession`，假的收音來源） | unit | 盲審 | 只有 sourceChanged 才記 src → 紅 | synthetic | | yes | |
| C16 | 「系統預設的麥克風（開始時決定）」：錄音中系統預設從 A 換成 B、A 還在 → 不重新開始；A 不見 → deviceLost，用新的系統預設 | ThunderKit 公開 API（`CaptureWatch`） | unit | 盲審 | 跟著換 → 紅 | synthetic | | yes | 把現在的行為定下來 |
| C17 | 串流對照與格式檢查（純函式）：子裝置的輸入串流數與擷取點的串流數對得上 aggregate 的串流清單時產生正確的對照；數量不符時丟出錯誤、不開始；格式不是 32-bit 浮點或取樣率和回傳值不一致時不開始；麥克風 24 kHz、主裝置 48 kHz 時回傳 48 kHz | ThunderKit 公開 API | unit | 盲審 | 數量不符照樣開始 → 紅 | synthetic | | yes | |
| C12 | 單一來源的回歸：只選「系統音訊」或只選一個麥克風時，既有的換來源、裝置不見、睡眠喚醒、收不到聲音提醒的測試全部照樣通過；`make phone` 能編譯 | ThunderKit＋`make phone` | unit＋build | 盲審 | — | synthetic | 既有測試 | yes | |

## W3 輸入面板（brief：`docs/briefs/w3-input-mixer.md`）

Input domain：1–4 個來源；大小 0–200%；錄音中、暫停中拖動與切換靜音；全部靜音；錄音中換來源、裝置不見縮小組合。

| 列 | 驗收（入口看到的行為） | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| D1 | 混音：每個來源平均後乘上大小再相加、限幅；靜音的來源不進輸出；大小 2.0 時限幅在 ±1；gain 1.0 沒靜音時輸出和改之前逐位元相同（單一來源、混合來源、音檔來源都驗；音檔來源驗 `FilePlayer` 寫進 RingBuffer 的實際內容與最近音量） | ThunderKit（`CaptureMixer`、`FilePlayer`，合成資料） | unit | 盲審 | gain 沒乘上 → 紅；單一來源的輸出變了 → 紅 | synthetic | | yes | 既有 CaptureMixer 測試不改 |
| D2 | 控制值在錄音中改了，下一次 callback 就生效；從另一條執行緒改、callback 不上鎖不配置記憶體 | ThunderKit | unit | 盲審 | 要重新開始才生效 → 紅 | synthetic | | yes | 讀 diff 確認 callback 內沒有配置 |
| D3 | 每個來源的「最近音量」反映這一次的峰值（乘 gain 之前）；靜音時照樣量 | ThunderKit | unit | 盲審 | 靜音時音量變 0 → 紅 | synthetic | | yes | |
| D4 | 控制值跟著來源走：換來源（F3）、裝置不見縮小組合之後，還在的來源保留大小與靜音；新加入的來源用記住的大小（沒有記過是 100%）、沒靜音 | ThunderKit（`LiveRecording`，假的收音來源） | unit | 盲審 | 換來源後大小被重設 → 紅 | synthetic | | yes | |
| D5 | 設定與初始值：`sourceGains` 依來源鍵（含 `""` 與 `file`）記住大小；加入收音時用記住的值、沒有記過是 100%、靜音一律沒有（開始、換來源加入、拿掉又加回都驗）；系統預設的麥克風 fallback 到別的裝置時控制值仍是 `""` 那一組、名稱是實際的裝置；`inputPanelCollapsed` 預設 false | ThunderKit（純函式）＋AppSettings | unit | 盲審 | 記住靜音 → 紅 | synthetic | | yes | |
| D6 | 日誌：靜音／取消靜音各一筆 `mix` 紀錄（src、mute），即時逐字稿有「〔靜音：…〕」「〔取消靜音：…〕」；拖動大小不記；舊的讀取端跳過 `mix` 不出錯 | ThunderKit（`RecordingSession`、日誌讀取） | unit | 盲審 | 不記 mix → 紅 | synthetic | | yes | |
| D7 | 面板的文字與狀態（純函式）：每列名稱＋種類、百分比文字、靜音按鈕的說明、全部靜音時標題「全部靜音中」且收不到聲音的提醒不出現、標題的說明文字照 brief 第 6 點 | ThunderKit（ThunderUI） | unit | 盲審 | 全部靜音仍提醒 → 紅 | synthetic | | yes | |
| D8 | 從 App 的真正入口（host 跑，都用 `-selfTestDefaultsSuite`）：(1) 音檔來源 `"3:gain=file:50;6:mute=file;9:pause;10:gain=file:150;11:resume;13:unmute=file;15:reset=file;16:gain=file:70;17:collapse"`：每一步印出的 rows（面板用的同一份資料）照預期、暫停中改的值繼續後還在、reset 回到 100%、靜音那段整體音量接近 0、取消後恢復、日誌兩筆 `mix`、截圖看得到面板；(2) 同一個 suite 重開：印出還原的大小是 70%、collapsed=true；(3) `mixed:system,builtin`、`2:mute=system;2:mute=builtin;20:unmute=builtin`：2–20 秒之間印出的 `silence.quiet`（收不到聲音的秒數）持續增加並超過提醒的門檻、橫幅一直沒有收不到聲音的提醒、標題是「全部靜音中」；20 秒取消靜音後 `silence.quiet` 歸零重新計算。（全部靜音時 `heardSound` 與計數要重設、提醒的判斷收到「全部靜音」，見 brief 第 3 點；拿掉這個判斷時 quiet 超過門檻就會提醒 → 紅） | App（`-selfTestSourceSteps`，走面板同一個方法） | e2e＋live smoke | host | 另寫一條路 → 紅；全部靜音仍提醒 → 紅 | 音檔與真的裝置；真的服務（約 US$0.05） | 手動，指令附在報告 | no | 附 head SHA |
| D9 | 錄音中的 CPU：`make measure-recording`（看得到的視窗、取樣 process CPU）base（ca0e1b9）、面板展開、面板收起各一次；展開比 base 增加不超過 1 個百分點，收起不增加 | App（`make measure-recording`） | perf | host | — | 音檔 | 手動 | no | 附三個數字；`-reportPerf` 只當補充 |
| D10 | BR 操作：拖滑桿、雙擊回到 100%、按靜音、收起與展開，字幕與音量條照預期反應 | App（BR 用滑鼠） | manual | BR | — | 真的裝置 | 使用教學 | no | host 記結果 |

## W4a 畫面紀錄：換頁存圖與畫面面板（brief：`docs/briefs/w4-screen-record.md`）

Input domain：macOS 26+；一個視窗或螢幕；靜止或一直在變的畫面；電源狀態與溫度 nominal–critical；選擇器取消或失敗；擷取被系統停止；目標消失；寫圖時當掉；一場 0–3 小時。

| 列 | 驗收（入口看到的行為） | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| E1 | 存圖判斷：開始、繼續、換目標之後第一張 complete 一定存；之後差異超過門檻才存；未滿最短存圖間隔不存；滑動 60 秒內到上限不存；idle 的格子不處理 | ThunderKit（純函式，合成灰階圖） | unit | 盲審 | 拿掉上限 → 紅；第一張不存 → 紅 | synthetic | | yes | |
| E2 | 預設檔與自訂值對應到擷取設定（頻率、最短存圖間隔、長邊、品質、上限、門檻）照 brief 第 8 點的表；自訂值超出範圍時夾在範圍內 | ThunderKit | unit | 盲審 | 省電與標準對調 → 紅 | synthetic | | yes | |
| E3 | 狀態機與降級：擷取在跑 ⇔ requested 且錄音中且沒有阻擋；serious 與 critical 都暫停；交疊的情況（暫停錄音中降溫、使用者停止後降溫、目標消失後降溫）都不自動繼續；用電池降一級（自訂不動）、低耗電 → 省電、條件改變時從使用者選的預設檔重算；面板文字標出原因 | ThunderKit（純函式） | unit | 盲審 | 暫停中降溫就繼續 → 紅 | synthetic | | yes | |
| E4 | 選擇器的結果：第一次取消 → 關閉、沒有橫幅；換目標取消 → 原目標照常；換目標成功 → 重設基準、日誌 targetChanged；換目標失敗 → 原串流在就照常、不在就停止；錄音停止後才回來的選擇或擷取結果被丟掉；擷取被系統停止 → requested false、橫幅、日誌 why 正確 | ThunderKit（假的擷取與選擇器） | unit | 盲審 | 停止後回來的結果還被處理 → 紅 | synthetic | | yes | |
| E5 | 日誌與檔案：`screen`（on/off、at、why、target、preset）、`frame`（at、file、w、h）格式；檔名的序號與時間；即時逐字稿的〔畫面：…〕；舊的讀取端跳過不出錯 | ThunderKit（`RecordingSession`、日誌讀取） | unit | 盲審 | 檔名時間錯 → 紅 | synthetic | | yes | |
| E6 | 提交與停止：提交在鎖裡依序 rename→日誌→張數→逐字稿；停止時先停畫面紀錄（最多等 3 秒）再停錄音；故意卡住的寫圖（真的開著暫存檔、卡在寫入中）在逾時、而且場次資料夾已經搬走之後才完成 → 場次資料夾（搬走前後的位置都查）沒有新檔、沒有 `.tmp`、沒有日誌紀錄、張數不變、工作資料夾沒有被重新建立；暫存檔只出現在場次資料夾以外，之後被清掉；佇列滿時丟最新的並計數 | ThunderKit（假的寫圖，可控制卡住） | unit | 盲審 | 逾時後的寫入還提交 → 紅 | synthetic | | yes | |
| E7 | 復原：`.tmp` 刪掉；有檔沒紀錄的圖保留不算；有紀錄沒檔的不算；復原後畫面紀錄是關的；結束處理後 `frames/` 跟著搬、張數照日誌算 | ThunderKit（`SessionRecovery`、`SessionFinalizer`） | unit | 盲審 | 把沒紀錄的檔算進去 → 紅 | synthetic | | yes | |
| E8 | `live-status.json` 的 `files.frames` 與 `frameCount`（只算已提交）；agent 提示多的那一行逐字照 brief 第 7 點（A2 照新規格更新，獨立提交） | ThunderKit | unit | 盲審 | 改一個字 → 紅 | synthetic | | yes | |
| E9 | 面板文字（純函式）：狀態行（含降級與暫停的原因）、負擔行與說明、錯誤說明、沒在錄音時的說明、收起時的張數；`screenPanelCollapsed` 預設 false；擷取與存檔不在錄音路徑（讀 diff） | ThunderKit＋讀 diff | unit＋review | 盲審 | 降級沒標原因 → 紅 | synthetic | | yes | |
| E10 | 實機（`-selfTestScreen ownWindow`，接電源）：(1) 每 3 秒換一張、跑 60 秒：省電 4±1 張、標準 8±1 張、清晰 20±1 張；日誌 frame 數＝張數；(2) `-selfTestScreenStatic YES` 60 秒：正好 1 張；(3) `-selfTestScreenSteps "20:pause;30:resume;40:stop"`：暫停那 10 秒 0 張、日誌的 screen 紀錄照順序；(4) 印出 cpu.app 與 cpu.screen | App | live smoke | builder 跑、host 複核 | 張數超出範圍 → 紅 | 合成畫面 | 手動 | no | 附數字與 head SHA |
| E11 | 負擔（host，接電源，看得到的視窗）：同一個 2 分鐘靜止與 2 分鐘每 3 秒換一張的合成投影片；畫面紀錄關閉、省電、標準、清晰各一次，取樣 process CPU。**通過條件**：靜止時任何預設檔比關閉多不超過 2 個百分點；每 3 秒換一張時標準比關閉多不超過 5 個百分點；CPU 依省電 ≤ 標準 ≤ 清晰（容許 1 個百分點的雜訊）。另記張數與容量。不宣稱電池時間，只看 CPU 與容量 | App | perf | host | 超過門檻 → 紅 | 合成畫面 | 手動 | no | 結果寫進報告 |
| E12 | BR 操作：在真的簡報或網頁上錄一段：選擇器選視窗（取消一次、換一次視窗；記下選擇器這條路是否還要另外允許螢幕錄製）、看面板、換預設檔、拔電源看降級、複製給 agent 後 agent 讀得到 `frames/` | App（BR 用滑鼠） | manual | BR | — | 真的畫面（只在 BR 的 Mac） | 使用教學 | no | host 記結果 |

## W4b 畫面紀錄：錄影（brief：`docs/briefs/w4b-screen-video.md`）

Input domain：macOS 26+；fps 1–30、長邊 720–原尺寸、碼率 0.5–8 Mbps；錄影中改設定或換目標；暫停與繼續；電源、低耗電、溫度；磁碟少或查不到；當機；寫入失敗。

| 列 | 驗收（入口看到的行為） | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| V0 | 碼率控制的實驗（brief 第 0 點）：一直在動的合成畫面、10 fps、1920、各 30 秒：4 Mbps 的實際平均碼率 ≥ 1 Mbps 的 2.5 倍，兩者都在設定值的 50%–130%；記下選的編碼 | App（自我檢查） | live smoke | builder | 碼率設定沒生效 → 紅 | 合成畫面 | 手動 | no | 第一個提交之前 |
| V1 | 設定對應：編碼（第 0 點選的）、碼率放在正確的鍵、關鍵格 2 秒、`minimumFrameInterval`＝1/fps；尺寸：保持比例、偶數、不放大（含目標比 720 小）；超出範圍夾在範圍內；「約每小時 x GB」 | ThunderKit（純函式） | unit | 盲審 | 尺寸變奇數或放大 → 紅 | synthetic | | yes | |
| V2 | 寫入節流：佇列等待超過 2 格或不 ready → 丟掉並計數、不等待；一張格子都沒有的一段不建檔不記日誌 | ThunderKit（假的 writer） | unit | 盲審 | 不 ready 時等待 → 紅 | synthetic | | yes | |
| V3 | 分段規則：暫停、過熱、使用者停止、換目標、改設定、降級、磁碟、失敗、停止錄音都關掉這一段；條件恢復時用最新設定開新的一段、序號遞增；被擋住的期間 append 0 次；前一段收尾中要開新段時等它完成或 3 秒、等待期間的格子丟掉並計數、同時最多一段寫一段收尾；收尾中的舊段失敗不改變目前的擷取狀態；換目標（新的 SCStream）後新的一段沒有舊 stream 的格子，包括已經排在佇列裡的；用電池 錄影→標準、接回電源且還在跑時開新的一段、暫停中接回電源不開；換目標取消或失敗時照常寫原本那一段；每段的 `from`、`to`、設定值寫進日誌（暫停前後各一段，數字正確） | ThunderKit（假的擷取、writer、時鐘） | unit | 盲審 | 換目標不分段 → 紅；舊目標的格子進新段 → 紅 | synthetic | | yes | |
| V4 | 失敗與期限：開始、append、finish 失敗 → 放棄這一段、刪暫存、不記日誌、回到標準、橫幅文字照 brief；`status != .completed` 的完成不算成功；停止時期限到了 → 之後才完成的（成功或失敗）都不提交、取消與清理在背景、橫幅文字照 brief；**提交（rename 或記日誌）卡住**時停止仍在 3 秒內完成、closed 之後不記日誌；rename 失敗、記日誌失敗各自照 brief 第 5 點；writer 卡住時音訊沒有掉樣本 | ThunderKit（可控制卡住與失敗的假 writer） | unit | 盲審 | 逾時後還提交 → 紅 | synthetic | | yes | |
| V5 | 暫存、提交與復原：暫存在工作目錄的 `.screen-staging/<實例>/`；提交是 rename、序號撞到就往後找、不覆蓋；已提交＝日誌＋檔案；寫到一半當掉、rename 後記日誌前當掉、搬進 Library 之後復原，三種都照規則；啟動時只清 PID 已經不在的暫存資料夾；上一場逾時的清理晚到、下一場已經開始寫時，不會刪到下一場的暫存檔（每段路徑唯一） | ThunderKit（暫存資料夾） | unit | 盲審 | 清掉別的實例的暫存 → 紅 | synthetic | | yes | |
| V6 | 磁碟：開始前與每 30 秒（假時鐘、假容量）；剛好 2 GB 可以、少 1 byte 停止並提交、查不到也停止（兩種橫幅文字不同，照 brief）；回到標準；不自動回到錄影 | ThunderKit（純函式＋假的容量） | unit | 盲審 | 30 秒的檢查沒接上 → 紅 | synthetic | | yes | |
| V7 | 面板文字（固定輸入 → 逐字的輸出）：錄影中狀態行、收尾中、三種離開錄影的原因；設定的範圍與「約每小時」；畫面處理包含錄影 | ThunderKit | unit | 盲審 | 任一字串不同 → 紅 | synthetic | | yes | |
| V8 | 實機（`-selfTestScreen ownWindow -selfTestScreenPreset video`，接電源）：(1) `scroll`、10 fps、2 Mbps、60 秒 → 一段、AVFoundation 讀得出、長度 60±2 秒、尺寸照設定；(2) `static` 60 秒 → 一段、長度 60±2 秒、最後一秒解出來的畫面和原本的靜止畫面幾乎相同（平均像素差 < 3%）；(3) 長邊 720 與原尺寸各一次，解出來的尺寸照第 3 點；(4) `-selfTestScreenSteps "20:pause;30:resume"` → 兩段、日誌兩筆 video、from／to 和暫停對得上（誤差 0.5 秒內）；(5) `target=second` → 新的一段、內容只有第二個視窗；(6) 1 fps／0.5 Mbps 與 30 fps／8 Mbps 各 60 秒 `scroll`：讀得出、長度對；印出 bitrate.actual、cpu.app、cpu.screen，以及三個音訊完整性計數（不連續、RingBuffer 丟掉的樣本、沒錄到的音訊）都是 0 | App | live smoke | builder 跑、host 複核 | 長度或段數不對 → 紅 | 合成畫面 | 手動 | no | 附數字與 head SHA |
| V9 | 負擔（host，接電源，看得到的視窗）：同一個 120 秒、每 3 秒換一張的合成投影片；「錄影」10 fps／2 Mbps 與「標準」各一次，同一段時間取樣 process CPU。**通過條件**：錄影比標準多的 App CPU 不超過 8 個百分點；錄影那次正好一段、讀得出、120±2 秒、沒有存圖；標準那次沒有影片、有存圖；兩次的三個音訊完整性計數都是 0；記容量 | App | perf | host | 超過門檻或沒錄到 → 紅 | 合成畫面 | 手動 | no | 結果寫進報告 |
| V10 | agent：停止時最後一段的提交與狀態更新排在 `agentRecordingStopping` 之前（假的佇列驗證順序）；提交成功後即使逐字稿沒變，`files.screenVideo` 也從 null 變成 `"screen/"`；舊的 JSON 沒有這個鍵讀成 null；只有孤兒影片時仍是 null；搬進 Library 後路徑照常；agent 提示的那一行逐字照 brief 第 9 點（A2 整段比對，獨立 `test:` 提交） | ThunderKit＋App 的狀態更新佇列（假的） | unit | 盲審 | 只在逐字稿變了才更新 → 紅 | synthetic | | yes | |
