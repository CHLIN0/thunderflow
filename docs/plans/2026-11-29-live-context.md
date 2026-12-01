# Fork 計畫：live context（br/live-context）

- 負責人：BR（CHLIN0）。Host：Claude（Opus 5.5）。
- 基準：上游 `ruan330/thunderflow` 的 `m2/assemble` 4b8cb4e（2026-11-25），fork 分支 `br/live-context`（2026-11-29 建立並推到 CHLIN0）。
- 架構方向與理由：Host 交付的報告網站（2026-11-28，11 頁；事件日誌為主幹、場次 ID、知識整理、畫面紀錄、麥克風與回音、翻譯）。
- 本檔是決策當下的 why；現況以程式碼為準。

## 原則

1. 小步：一波只做一件可以單獨驗收的事，預設值維持上游現狀，新行為用開關打開。
2. 翻譯的改動一次只改一個變數，用固定語料比較（合成稿＋AMI ES2004a／EN2002a＋一場真實講座，各 10 分鐘，私人錄音只放 `Benchmarks/private/`）。
3. 上游規則照舊：測試先行（`test:` 提交在 `feat:` 之前）、不改測試求綠、憑證只放 Keychain、檔案就是資料。fork 可以加第三方套件，但要真的值得（BR 2026-11-29），本波不需要。
4. fork 自己的設計決策記在 DESIGN.md 第 11 節，編號用 `F1`、`F2`……，不和上游的 `D` 編號衝突。

## 波次

| 波 | 內容 | 狀態 |
|---|---|---|
| S0 | fork 分支 `br/live-context`＝上游 4b8cb4e | 完成（2026-11-29） |
| W1a | 場次短碼、給 agent 的固定入口（by-id、current）、`live-status.json`、「複製給 agent 的提示」 | `task/w1a-agent-entry` 0d238f7：盲審 3 輪（CHANGES→CHANGES→MERGE），A1–A11 通過；待 BR 決定合併與推送 |
| W1b | 翻譯實驗開關：定稿與暫定譯文分開的處理等級、`thunderbench` 的對應參數與請求數統計 | `task/w1b-translation-tiers` 2ff5e7d：盲審 1 輪 MERGE，B1–B7 通過；待 BR 決定合併與推送 |
| 整合 | 本機分支 `int/wave1` 0ffec63＝`br/live-context` ece4525 ＋ W1a ＋ W1b（DESIGN.md 第 11 節 F1／F2 並存、TESTS.md 重新產生）：給 BR 實際操作、也是 W2 的起點。`br/live-context` 本身沒動 | 完成（2026-11-29）；ThunderKit 全部測試：起點就失敗的 2 個 CAF 測試以外，時間相關的逾時單獨重跑都過 |
| W2 | 多來源收音：電腦聲音與每個麥克風分開列、標出種類、可以複選，混成一路送辨識；系統音訊不再打開輸出裝置（AirPods）的麥克風 | BR 2026-11-29 提出（戴藍牙耳機時用電腦麥克風收現場），brief `docs/briefs/w2-multi-source.md`、矩陣 C1–C12；design gate 中 |
| W3 | 輸入面板：字幕下面每個來源一列（音量條、大小 0–200%、靜音），立刻生效、不重新開始收音；靜音記進日誌 | BR 2026-11-30 提出；brief `docs/briefs/w3-input-mixer.md`、矩陣 D1–D9；design gate 兩輪＋host 補完；BR 2026-11-30 說「開始」，builder Claude Opus 5.5 medium（`task/w3-input-mixer`，base ca0e1b9）；盲審 Codex gpt-6.2-astra 兩輪＋host 核對，head 9963805；D8 (1)(2) 通過，D8 (3) 等 BR 允許麥克風／系統音訊，D9 量測中 |
| W4a | 畫面紀錄：換頁才存圖、右邊的畫面面板、預設檔＋自訂 fps／解析度／品質、負擔顯示、自動降級；agent 讀得到 `frames/` | BR 2026-11-30 提出；brief `docs/briefs/w4-screen-record.md`、矩陣 E1–E12；design gate 兩輪＋host 補完；BR 2026-11-30 說「開始」並要求加快、多用 GPT：builder Codex gpt-6.2-sol high（`task/w4a-screen-stills`，base ca0e1b9），和 W3 同時做：先做不碰版面的部分，W3 完成後 rebase 再接面板；head 1b7a6f6（base W3 9963805）。**卡住**：decision-safety 擋下 builder 對 5 個既有檔的修改（事件 065650ccdabd882f10bf10fc，理由「可能覆蓋未提交變更」，事後確認 5 檔是乾淨的，可能是誤判）；照規則由 BR 決定，修改整理成 review patch（scratchpad `w4a-blocked-065650cc.patch`），沒套用前整包編不過。盲審 Claude Opus 5.5 在 /tmp 的副本套 patch 審：round 1 CHANGES（每場只存得下第一張、測試與 App 編譯不過），修正 head da200c4，round 2 進行中；E10 要螢幕錄製權限（被拒、沒重試），待 BR |
| W4b | 畫面紀錄的錄影模式：HEVC／H.264、fps、解析度、碼率 | brief `docs/briefs/w4b-screen-video.md`、矩陣 V0–V10；design gate 兩輪＋host 補完；2026-11-30 開工（builder Codex gpt-6.2-sol high，`task/w4b-screen-video`，base W4a da200c4；head 893e1b7：V0 通過、HEVC 1 Mbps 實測 1.006、4 Mbps 實測 4.032；測試已提交、實作未做）。**又被擋**：builder 修自己新測試的混合指令被 decision-safety 擋下（1d5f4c7ed1e32be8840ef175，0.84，「覆寫未提交變更」），修改寫成 patch 待 BR（2026-11-30 更正：原本的 `w4b-test-compile-review.patch` 不完整，副本實編還有 `ScreenVideoTests.swift` 漏一個 `\.` 與 `ScreenVideoSettingsTests.swift` 在 `#expect` 裡呼叫 mutating 方法兩處編不過；改用 `scratchpad/w4b-tests-compile.patch`，副本先套 W4a 的 patch 再套它：編得過，18 個測試全紅、原因都是空殼回空值。BR 看不懂 patch 檔，白話審查頁是報告站的 `approve.html`）：五個被擋的檔一律不動，W4b 需要的改動寫成第二份 patch（`w4b-five-files.patch`，疊在 W4a 的 patch 上），在 /tmp 的副本套兩份 patch 編譯測試；螢幕錄製權限沒給時，V0 改用不擷取螢幕、直接把合成畫面餵給 AVAssetWriter 的編碼實驗（V0 量的就是編碼器） |
| 之後 | 延遲儀表、知識整理員＋實際用量的費用、MCP stdio、畫面紀錄、分軌錄音與回音處理 | 依報告網站的路線圖，每波開始前等 BR 說「開始」 |

W1a 與 W1b 改的檔案不重疊，可以同時做，各自一個 builder、各自一個 task 分支，完成後合進 `br/live-context`。

## 實測紀錄

- 2026-11-29 BR 同意用電腦裡其他英文錄音測試（「你都拿去測吧」）。AWS AI League webinar 與 aws official session 13:39 那場是英文；12:12 那場是中文（本機 whisper 判斷），不適合英翻中，沒有用。
- 2026-11-29 合成稿（約 90 秒 ×3）：所有翻譯請求開 priority，白字中位數 1.11–1.52 → 0.83–0.86 秒，P95 2.0–3.1 → 1.2–1.6 秒。短稿的 P95 雜訊大，之後用 10 分鐘的語料。
- 真實語料（講座＋AMI ES2004a／EN2002a，各 10 分鐘）：priority 讓白字中位數 0.94–1.10 → 0.77–0.81 秒、P95 1.93–2.43 → 1.57–1.65 秒。見 `Benchmarks/results/f1-tier-baseline-report.md`。

## 未決（要 BR 決定）

- W1a、W1b 合進 `br/live-context` 並推到 CHLIN0（合併時 DESIGN.md 第 11 節 F1／F2 兩列並存、重新產生 TESTS.md；試合併已驗證）。
- 加速翻譯的預設值：實測建議 fork 預設「只加速定稿」（`Benchmarks/results/f1-tier-baseline-report.md`）。
- 這台 Mac 跑測試要用 CLT 工具鏈加 `-F`／rpath（`make test` 直接跑會編不過 Swift Testing 的 macro），之後的 brief 要寫進去。

- Library 預設位置：上游 D37 是 iCloud；報告建議 fork 預設本機。本波不動。
- 要不要把場次 ID／複製提示整理成 PR 給上游：等 W1a 用過之後再決定。

## Follow-up（owner host，未建 builder 波）

- P2：網路缺口刷屏。等待重連時 `TranscriptionLink.keep` 每丟一小段音訊就回報一筆 `.network` 缺口，`LiveTranscript` 每筆寫一行，斷線一分鐘約 300 行「〔不到 1 秒沒有字幕：網路中斷〕」（D8 (3) 的兩場實測，08:47:29 起每秒約 5 行）。W1a 起就有。修法方向：連續的網路缺口在即時逐字稿合併成一行（或只在缺口結束時寫一行總長）；正式逐字稿 `TranscriptBlock` 也要確認有沒有同樣問題。
- P1（BR 實測，2026-11-30 14:01 拉斯維加斯時間）：BR 回報「完全取不到聲音、看不到逐字稿」。那一場來源只有「電腦聲音」（預設值 sourceKeys=[system]），21.6 秒的音檔全是 0；逐字稿只有標頭；場次停在 finalizing。隔天以同一個 wt-w3 build 實測：AirPods 當輸出時系統音訊擷取正常（播放中 peak 0.0014，ratio 0.999），MacBook 麥克風也正常。推論（待 BR 確認）：BR 在現場聽講者，現場的聲音只有麥克風收得到，而「電腦聲音」沒人播放時依 `SilenceWarning` 設計不提醒，所以整場無聲也沒有任何提示。修法方向：只收電腦聲音、一直靜音時給一個不擋路的提示「電腦現在沒有播放聲音；要收現場，請勾 MacBook 麥克風」，並重新考慮預設來源。
- P3：狀態列「翻譯即時」擠的時候縮成「翻…」。
- P3：來源各自的收不到聲音提醒。
- P3：W4a 復原測試 5 秒時限偶發逾時。
- P3：W3 CPU 在空閒機器上重量。

## 操作上的教訓（2026-11-30）

- Patch 檔交給 BR 核准時要附白話審查頁（每個檔改了什麼、為什麼、影響），BR 讀不了原始 patch（2026-11-30）；交出去之前要在副本實際套上並編譯，不能只跑 `git apply --check`。
- Codex builder 用「一個 shell 指令裡用 python 改檔＋git 提交」的寫法，兩次被 decision-safety 判成「可能覆蓋未提交變更」擋下；被擋的動作只能由 BR 執行或核准，整波就停住。之後的 brief 要寫：改檔一律用 apply_patch（或編輯工具），一次一個檔；git 指令單獨執行；不要在同一個指令裡改檔又提交。
- `Scripts/measure-recording.sh` 會重新打包所在 worktree 的 App：不要在負責人正在用的那一份 worktree 裡跑（會換掉負責人開著的 App，可能要重新允許權限）。
- 每次重新打包，macOS 都會重新問麥克風、錄製系統音訊、螢幕錄製的權限：需要真裝置的實測集中在最後一個 build，等負責人在場。
