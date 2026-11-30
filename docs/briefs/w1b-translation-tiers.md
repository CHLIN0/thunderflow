# w1b-translation-tiers：加速翻譯可以只用在定稿；實驗工具能調備援時間並數請求

- Change class: B 小型內部（引擎設定多一個選項、設定頁一個選單、實驗工具的參數）
- Risk tags: money（改變哪些請求用較貴的處理等級）→ Lane 升為 Strict
- Lane: Strict
- Input domain：處理等級 `nil`／`"priority"`；範圍「全部」或「只定稿」；`--hedge-after` 0.5–10 秒、`--give-up-after` 2–30 秒；整句模式開或關、暫定譯文開或關
- Branch: `task/w1b-translation-tiers`   Base: `br/live-context`
- Builder: Claude Opus 5.5（medium）   Blind reviewer (planned): Codex（`review` profile）

## Goal

可以只讓「定稿」（白字）的翻譯請求用 OpenAI 的 priority，暫定譯文（灰字）用一般等級，用少很多的額外費用換到大部分的白字加速；並且能用 `thunderbench` 一次只改一個變數做比較。

## 背景（host 的實測，2026-11-29）

所有請求開 priority（未改程式碼，`Benchmarks/results/f1-tier-baseline-report.md`）：10 分鐘的講座與兩場 AMI 會議，白字中位數 0.94–1.10 → 0.77–0.81 秒、P95 1.93–2.43 → 1.57–1.65 秒；第一個中文字的改善較小。只對定稿開 priority 可能保留大部分白字的改善、少付暫定請求的額外費用，也可能不會：這是要量的實驗，所以做成選項，不改預設。

## 設計（host 決定）

1. `TranslationPlanner.Configuration` 新增 `serviceTierScope`，型別是一個 enum（放在 `TranslationPlanner.swift`）：`.all`（預設，和現在完全相同）與 `.finalsOnly`。`.finalsOnly` 時：
   - 用 `serviceTier` 的：每段的定稿請求（`makeRequest(isFinal: true)`，含重試與備援）、整句的請求（`makeSentenceRequest`，含重試）。
   - 不用（送 nil）的：逐段的暫定譯文（`makeRequest(isFinal: false)`）、整句的暫定譯文（`makeDraftRequest`）。
   - `serviceTier` 是 nil 時，scope 沒有作用。
   - 既有的 `ServiceTierTests` 不可以修改，必須照樣通過。
2. **請求統計**（給實驗用，不改行為）：`TranslationPlanner` 自己記下每個送出的請求屬於哪一種（逐段定稿／整句／逐段暫定／整句暫定）、為什麼送（第一次／重試／備援 hedge／簡體字重試）、帶了什麼 tier，以及被取消的數量；用一個公開的、可以 `Equatable` 比較的統計值（例如 `TranslationPlanner.Statistics`）讀出。`TranscribeTranslateEngine` 提供讀這個統計值的方法（結束後讀一次即可）。單元測試要用腳本化的輸入造出至少一次備援、一次重試、一次取消，驗證數字。
3. **App 設定**：把「加速翻譯」的開關換成三選一的選單，標題「加速翻譯」，三個選項的文字：「關閉」（預設）、「只加速定稿」、「全部」。選單下的說明：「全部：白字和灰字都快一點，翻譯費用約 2 倍。只加速定稿：白字快一點，灰字不變，額外費用較少。下一場起生效。」
   - 存成新的 UserDefaults 鍵 `translationSpeed`（值 `off`／`finals`／`all`）。讀取規則：有新鍵就用新鍵；沒有新鍵時，舊鍵 `fastTranslation` 是 true 讀成 `all`，否則 `off`。使用者選過之後只寫新鍵。
   - 這套規則與「選項 → (tier, scope)」的對照，做成 ThunderKit 裡的小型公開型別，放在**新檔案** `Packages/ThunderKit/Sources/ThunderEngines/TranslationSpeed.swift`（W1b 擁有；W1a 不碰 ThunderEngines），`AppSettings` 只負責讀寫 UserDefaults 並呼叫它。
   - 啟動參數 `-translationSpeed off|finals|all` 可以在自我檢查時覆蓋（UserDefaults 的 argument domain 本來就會這樣，不必另寫；只要讀的是同一個鍵）。自我檢查開始錄音時印一行 `selfTest: translation tier=<值或 none> scope=<all|finalsOnly>`，取自這一場實際交給引擎的 Configuration。
   - 預估費用：`EstimatedCost` 的 `fastTranslation` 參數在「只加速定稿」與「全部」都傳 true（上限估計，偏高），不改 `EstimatedCost.swift`。DESIGN.md 4.3 節註明這個限制；實際用量的費用是之後的波次。
4. **`thunderbench live`** 新增參數（寫進 `main.swift` 的用法）：
   - `--tier-scope all|finals`（預設 all），搭配既有的 `--service-tier priority`。
   - `--hedge-after <秒>`、`--give-up-after <秒>`：對應 Configuration 的同名欄位，沒給時用預設。
   - 數值檢查：不是有限的數字、`--hedge-after` 不在 0.5–10、`--give-up-after` 不在 2–30、或 hedge ≥ give-up 時，印出「參數錯誤：<說明>」並以非 0 結束，不送任何請求。`--tier-scope` 不是 all／finals 時同樣處理。
   - 新增旗標 `--dry-run`：照所有參數組好 Configuration，印出一行 `設定：tier=<值或 none> scope=<all|finals> hedgeAfter=<秒> giveUpAfter=<秒> sentences=<是否> sentenceProvisional=<是否>`，不讀 API Key、不連網，結束。正式執行時開頭也印同一行。
   - 結束時多印請求統計（第 2 點的內容），格式：`翻譯請求：逐段定稿 N（priority N、備援 N、重試 N）、整句 N（…）、逐段暫定 N（…）、整句暫定 N（…）、取消 N`。
   - `--events` 的輸出格式與欄位不變（`provisional-sim.py` 等分析腳本要繼續能讀）。
5. 文件：DESIGN.md 5.6.2 節、4.7 節（設定頁）與 4.3 節（預估費用的限制）；第 11 節新增決策 `F2`（只加速定稿是實驗選項的理由與實測數字；不選的做法：維持只有開關、預設全開）。

## Scope

- May change：`Packages/ThunderKit/Sources/ThunderEngines/TranslationPlanner.swift`、新檔 `ThunderEngines/TranslationSpeed.swift`、`TranscribeTranslateEngine.swift`（只加讀統計的方法）、`App/Sources/ThunderFlow/AppSettings.swift`、`SettingsView.swift`、`AppModel.swift`（只有加速翻譯接到 Configuration 與預估費用那幾行）、`ThunderFlowApp.swift`（只加自我檢查的那一行輸出）、`Tools/thunderbench/Sources/thunderbench/`、對應的 `Tests/`、DESIGN.md、`docs/test-matrix.md` 的 W1b 列只能加測試位置與結果。
- Must not touch：W1a 範圍的檔案（`ThunderUI/`、`ThunderSession/`、App 裡 agent 入口的新檔案）、`ThunderAudio/`、`iOS/`、`EstimatedCost.swift`、翻譯的提示文字、其他 Configuration 的預設值。

## 與另一條線共用的檔案（W1a 與 W1b 同時進行）

- `App/Sources/ThunderFlow/AppSettings.swift`、`AppModel.swift`：W1b 只改「加速翻譯」相關的幾行（設定的屬性、讀取、接到 `configuration.translation` 與預估費用）；W1a 的 hub 位置與 `-agentPath` 放在 App 裡**新的檔案**，`AppModel.swift` 只加呼叫點，不重排既有程式碼。
- `App/Sources/ThunderFlow/ThunderFlowApp.swift`（自我檢查）：W1b 只在「開始錄音」那一行之後加一行 tier／scope 的輸出；W1a 擴充其他部分。
- DESIGN.md 第 11 節：W1a 只在表格最後加 `F1` 一列，W1b 只加 `F2` 一列；其他章節各改各的段落。合併時的衝突由 host 處理。
- `docs/test-matrix.md`：只填自己那幾列的「測試位置」。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 B1–B7。
- 測試先行：先提交會失敗的測試（`test:`），再實作（`feat:`）。
- New tests expected：`TranslationPlanner` 的單元測試（`.finalsOnly` 下每一種請求的 tier；`.all` 不變；serviceTier nil 時都是 nil；重試與備援沿用定稿的 tier；統計的數字）；`TranslationSpeed` 的單元測試（新鍵、舊鍵、兩者都有時新鍵優先、對照）。
- Live smoke required：yes（B6、B7 由 host 跑）。builder 不要讀鑰匙圈。

## Design gate

- [x] host 自查 prd-check（補上與 W1a 共用的檔案）
- [x] Codex（gpt-6.1-sol high）run 1：REVISE，2 個 P1（B5 測不出參數沒接上、B6 沒有判定標準）與 5 個 P2/P3（統計的來源、預估費用、設定的端到端驗收、helper 放哪裡、數值檢查）；全部改進設計第 2–4 點與 B1–B7。run 2（verify）：8 項全部 FIXED，沒有新的 P1，VERDICT: READY（2026-11-29）

## Open questions / builder discretion

- enum 與統計型別的確切名稱；統計在 planner 內部怎麼記。

## Done when

- [ ] B1–B5 本機通過（`make test` 全綠；`swift build -c release` 在 `Tools/thunderbench` 通過）；B6、B7 由 host 跑
- [ ] `Scripts/check-no-dependencies.sh` 通過；secret scan（`gitleaks`，沒有就註明）乾淨
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA；**不 push**

## Must not

- 刪除、跳過或放寬任何既有測試（特別是 `ServiceTierTests`）；改 CI 設定求綠。
- 改變任何預設值或翻譯提示的文字。
- 讀取鑰匙圈、把任何憑證寫進檔案或 log。
- push、merge、force-push。

## Notes / pointers

- `TranslationPlanner.swift` 第 25–60 行（Configuration）、760–810 行（三種請求）；`OpenAITextModel.swift` 第 46 行；HANDOVER.md P11。
- 計畫：`docs/plans/2026-11-29-live-context.md`。

## 審查紀錄（host）

- Builder：Claude Opus 5.5 medium（T3 child），head 2ff5e7d。
- 盲審 Codex gpt-6.1-sol high：round 1 MERGE，沒有 finding。審查者的突變被安全層擋下；host 在另一個副本做了 B2（拿掉 scope 判斷）與 B5（舊鍵優先）的突變，相關測試都變紅。
- B6：builder 與審查者都跑過 dry-run（7 組合法、16 組不合法）。B7（host）：三段 10 分鐘語料，只定稿時暫定請求 priority=0、定稿類全部 priority；新的 events.jsonl 欄位和基準相同、`provisional-sim.py real` 讀得進來；App `-translationSpeed finals` 自我檢查印出 tier=priority scope=finalsOnly。實驗結果見 `Benchmarks/results/f1-tier-baseline-report.md`。
