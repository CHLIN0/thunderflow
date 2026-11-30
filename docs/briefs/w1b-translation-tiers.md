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

所有請求開 priority：合成稿三段的白字中位數 1.11–1.52 → 0.83–0.86 秒、P95 2.0–3.1 → 1.2–1.6 秒，第一個中文字 1.05–1.56 → 0.77–0.87 秒。上游估計 10 分鐘約 125 句、約 430 個請求，定稿只佔一部分。只對定稿開 priority 會失去灰字的加速，這個取捨要用實測決定，所以做成選項，不改預設。

## 設計（host 決定）

1. `TranslationPlanner.Configuration` 新增 `serviceTierScope`，型別是一個 enum：`.all`（預設，和現在完全相同）與 `.finalsOnly`。`.finalsOnly` 時：
   - 用 `serviceTier` 的：每段的定稿請求（`makeRequest(isFinal: true)`，含重試與備援）、整句的請求（`makeSentenceRequest`）。
   - 不用（送 nil）的：逐段的暫定譯文（`makeRequest(isFinal: false)`）、整句的暫定譯文（`makeDraftRequest`）。
   - `serviceTier` 是 nil 時，scope 沒有作用。
   - 既有的 `ServiceTierTests` 不可以修改，必須照樣通過。
2. App 設定：把「加速翻譯」的開關換成三選一的選單：關閉（預設）／只加速定稿／全部。存成新的 UserDefaults 鍵；舊鍵 `fastTranslation` 是 true 的使用者，第一次讀時視為「全部」。說明文字寫出差別：「全部：白字和灰字都快一點，翻譯費用約 2 倍；只加速定稿：白字快一點，灰字不變，額外費用較少」。下一場起生效（和現在一樣）。
3. `thunderbench live` 新增參數（文件寫進 `main.swift` 的用法）：
   - `--tier-scope all|finals`（預設 all），搭配既有的 `--service-tier priority`。
   - `--hedge-after <秒>`、`--give-up-after <秒>`：對應 Configuration 的同名欄位，沒給時用預設。
   - 結束時多印一行請求統計：定稿、整句、暫定（逐段）、整句暫定各送出幾個，其中幾個帶 priority、幾個是備援（hedge），幾個被取消。只做統計，不改引擎行為。數法 builder 決定（例如讀引擎已經有的事件，或在 thunderbench 這一側包一層 `TextModel` 計數）；不可以為了計數改 App 的行為。
   - `--events` 的輸出格式不變（`provisional-sim.py` 等分析腳本要繼續能讀）。
4. 文件：DESIGN.md 5.6.2 節與設定頁的說明（4.7 節）補上三種選項；第 11 節新增決策 `F2`（只加速定稿的理由與實測數字，不選的做法：維持只有開關、預設全開）。

## Scope

- May change：`Packages/ThunderKit/Sources/ThunderEngines/TranslationPlanner.swift`、`App/Sources/ThunderFlow/AppSettings.swift`、`SettingsView.swift`、`AppModel.swift`（只有把設定接到 Configuration 那一行附近）、`Tools/thunderbench/Sources/thunderbench/`、對應的 `Tests/`、DESIGN.md、`docs/test-matrix.md` 的 W1b 列只能加測試位置與結果。
- Must not touch：`ThunderUI/AgentPaths.swift` 與 W1a 範圍的檔案、`ThunderAudio/`、`iOS/`、翻譯的提示文字、其他 Configuration 的預設值。

## 與另一條線共用的檔案（W1a 與 W1b 同時進行）

- `App/Sources/ThunderFlow/AppSettings.swift`、`AppModel.swift`：W1b 只改「加速翻譯」相關的幾行（設定的屬性、讀取、接到 `configuration.translation`）；W1a 的 hub 位置與 `-agentPath` 放在 App 裡**新的檔案**，`AppModel.swift` 只加呼叫點，不重排既有程式碼。
- DESIGN.md 第 11 節：W1a 只在表格最後加 `F1` 一列，W1b 只加 `F2` 一列；其他章節各改各的段落。合併時的衝突由 host 處理。
- `docs/test-matrix.md`：只填自己那幾列的「測試位置」。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 B1–B6。
- 測試先行：先提交會失敗的測試（`test:`），再實作（`feat:`）。
- New tests expected：`TranslationPlanner` 的單元測試（`.finalsOnly` 下每一種請求的 tier；`.all` 不變；serviceTier nil 時都是 nil；重試與備援沿用定稿的 tier）。設定的舊鍵轉換：如果設定的讀法在 `App/` 裡沒辦法用 ThunderKit 的測試涵蓋，把轉換規則做成 ThunderKit 裡的小函式再測。
- Live smoke required：yes（B6：host 用 `thunderbench live` 對真的服務跑）。builder 不要讀鑰匙圈。

## Design gate

- [ ] host 自查 prd-check；Codex 審 brief，VERDICT: READY（紀錄寫在這裡）

## Open questions / builder discretion

- enum 的名稱與放的位置；請求統計的實作方式與輸出的文字。

## Done when

- [ ] B1–B5 本機通過（`make test` 全綠；`swift build -c release` 在 `Tools/thunderbench` 通過）；B6 由 host 跑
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
