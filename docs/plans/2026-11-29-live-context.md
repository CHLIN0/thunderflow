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
| W5 | 匯入影片：把現成的影片或音檔做成一場普通的場次（聲音＋換頁畫面＋逐字稿＋翻譯＋精修＋摘要），預設用 Mac 內建的本機辨識 | BR 2026-12-06 提出（含「一小時一塊美金太貴，探討本機或更便宜的方案」）；提案與實測見下方「W5 提案」，等 BR 回覆決定事項並說「開始」 |
| W6 | 模型供應商與配置檔：多家 API Key（OpenAI、Anthropic、xAI）、翻譯／精修／摘要可選不同家的模型並標示每百萬 token 價格與實測延遲、Anthropic 走 prompt caching；配置檔可編輯、另存、匯出 | BR 2026-12-07 提出；見下方「W6 提案」，等 BR 說「開始」 |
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

## W5 提案：匯入影片（2026-12-06，待 BR 決定）

BR 原話（語音輸入）：「把原本的這個即時錄制變成也可以吃現成的這個影片的」「一個小時一塊美金這個成本也是有點高」「探討怎麼樣可以使用本地的模型，或者是更便宜的方案」「千問（語音輸入作「君本來」，host 推論）他們的語音模型，甚至可以看影片的模型」「或者其實用傳統的 Whisper 就可以做到」。

**為什麼預設用 Mac 內建辨識**：現成的影片不需要即時，所以「字出現後又改寫」「確定得比較晚」這兩個 M2 擋下本機模式的理由都不存在；M2 用人工逐字稿量過錯字率和 OpenAI 只差 0.5–1 個百分點；免費、聲音不離開電腦、不需要第三方套件。

**本機實測（2026-12-06，M4 Pro，`Benchmarks/private/clips` 兩段各 10 分鐘，不送出任何資料）**：
- Apple `SpeechTranscriber`（`thunderbench local --speed 0`）：英文講座 7.2 秒、中英夾雜的 AWS 中文場 3.9 秒（en-US）／4.4 秒（zh-TW）。一小時約 25–45 秒。`--speed 10` 和不等待的結果逐字相同。
- 那段「aws-session」大部分是中文：en-US 只聽出 455 個字、留下 6 段 8 秒以上的空白；zh-TW 涵蓋 594／600 秒，英文術語夾在中文裡。匯入時要讓使用者選語言（Apple 不會自動判斷語言）。
- Whisper large-v3-turbo（`mlx_whisper`，已在這台 Mac 上）：19 秒／10 分鐘（關掉 condition_on_previous_text 後 14 秒）。預設設定兩段都陷入重複迴圈（一句重複 360 次、66 次）；關掉後英文正常，中文場（被強制成英文）仍有一句重複 18 次。
- 英文講座上 Apple 與 Whisper 的字數幾乎一樣（1,505／1,493），逐字比對約 30% 不同，多為拼法、口頭禪（you know）、時態；沒有人工參考稿，不能判斷誰對。

**價格（2026-12-06 查，多數來自第三方彙整，動工前以官方頁再核）**，一小時的聲音：OpenAI 即時 1.02、OpenAI 檔案 `gpt-transcribe` 0.27、Deepgram Nova-3 約 0.26、AssemblyAI 0.15–0.21、千問 `qwen3-asr-flash`（國際）0.126、Groq Whisper turbo 0.04、Gemini 3.1 Flash-Lite 聽聲音約 0.07／連畫面約 0.13（依每秒 25 token、每格 70 token 估算，未實測）、Apple 與本機 Whisper 0。翻譯沿用文字模型，約 0.08／小時（M0、D32 的估算）。

**做法（草案）**：選檔＋選語言 → AVFoundation 讀出聲音（不需要 ffmpeg）→ 每隔幾秒看一格、換頁才存，格式與 W4a 的 `frames/` 相同 → 本機辨識 → 沿用整句翻譯（批次、平行）→ 沿用結束處理（transcript.md、精修、摘要）→ Library 裡一場普通的場次，agent 入口照用。之後可加：投影片文字用 Vision OCR（本機）當關鍵詞給辨識與翻譯。分波：W5a 核心（讀檔、本機辨識、批次翻譯、寫出場次，ThunderKit 測試）；W5b 介面（匯入按鈕、拖放、進度、畫面抽取）；W5c 選配的雲端辨識（OpenAI 檔案轉錄）。Lane Strict（多檔功能＋隱私）。

**BR 2026-12-06 第二輪回覆（改變方向）**：
- 品質：BR 認為 Whisper、Qwen ASR 應該比 Mac 內建好，而且要用「現實的語料」比，不用合成語音。M2 用的是 AMI 真實會議（人工逐字稿），但只比了 Apple 和 OpenAI 即時；今天的兩段沒有參考稿。→ 派 Codex gpt-6.2-sol 做 B1 實驗：AMI 兩場＋TED-LIUM 3 講座，比 Apple、Whisper large-v3(-turbo)、Qwen3-ASR 1.7B（開源、本機）、Parakeet v3、OpenAI gpt-transcribe，並量分辨講者（AMI 參考的講者分段算 DER）。OpenAI 花費上限 1.5 美元，私人錄音不上雲。結果在 scratchpad `asr-bench/`。
- 分辨講者是必要功能：agent 把多人的話當成同一人說，推理會偏。
- 看影片：BR 選「交給 agent 理解」（給它換頁畫面、逐字稿、時間對照，必要時讓它自己去讀原檔），先不做多模態模型直接吃影片。
- 保存：BR 不要全部放雲端，要探討 best practice（Library 現在預設 iCloud，D37）。

**B1 結果（2026-12-06，Codex gpt-6.2-sol 執行、host 核對 results.json；報告與腳本存在 git 忽略的 `Benchmarks/private/asr-bench-2026-12-06/`）**：真實語料、人工逐字稿，錯字率（英文演講 TED-LIUM 3 三場 30 分鐘／英文會議 AMI 兩場 20 分鐘／華語會議 AISHELL-4 10 分鐘）：Qwen3-ASR 1.7B 8-bit 2.97%／21.51%／4.87%（每 10 分鐘 25–29 秒）；0.6B 3.21%／23.49%／5.49%（12–14 秒）；Parakeet v3 4.69%／29.23%／—；Whisper large-v3 5.21%／29.02%／11.21%；turbo 5.35%／29.05%／11.21%；Apple 5.89%／25.71%／7.62%（8–12 秒）；OpenAI gpt-transcribe 6.63%／32.68%／11.91%；gpt-4o-transcribe-diarize 會議 18.95%（168 秒，2027-02-26 停用）。分辨講者 DER（含重疊、collar 0.25）：FluidAudio 17.98%（人數 4、4，2–3 秒），OpenAI 講者版 26.80%（人數 12、14）。pyannote 權重要授權，沒測。OpenAI 花費約 0.67 美元。→ host 改建議：匯入用 Qwen3-ASR（本機），講者用 FluidAudio，兩者包成 App 呼叫的本機小工具（比照 workshop-archive），沒裝時退回 Apple。保存建議改「本機正本＋加密備份＋選擇性同步文字」，影響 iPhone 版的過去錄音（D38）。報告頁第二版：Artifact EA8x25zDjhxq9W1DHHCoRd。

**BR 2026-12-06 第三輪**：記得 NVIDIA 新的 8 人講者模型（Nemotron 3 Diarization）→ Codex 加測完成（host 核對 results-diar2.json）：7 人華語片段 Nemotron 3 離線 DER 9.77%、抓對 7 人，FluidAudio 17.71%、只抓 4 人；AMI 四人英文 FluidAudio 17.98% 最好，Nemotron 離線 26.12%（幾乎都是漏標）；Nemotron CPU 每 10 分鐘 12–13 秒。官方測試集找不到 8 人片段。host 建議匯入預設 Nemotron 3、FluidAudio 為輕量替代，待 BR 決定。實測寫進 repo：`Benchmarks/results/b1-asr-diarization-report.md`，新增索引 `Benchmarks/results/README.md`，CLAUDE.md 指向索引（ba84c9a）。BR 看不到 Artifact，報告改用 Preview。保存：BR 指出第二版的前提不準、過度針對單一情境。重新整理：ThunderFlow 是「把聽到、看到的變成 agent 可用的脈絡」，使用者與儲存環境各異（BR 自己的 `~/harness/shared/storage-principles.md`：Mac 只放 working set、錄音放 Google Drive 主存檔＋副本、iCloud 是同步層）。App 不定放法，只守三個原則：資料分角色（原始／衍生並記模型版本／索引／可重建）、不假設檔案在手邊（雲端未下載時不出錯）、管送出去不管放哪裡（每場敏感等級）。上游已有可改 Library 位置、檔案就是資料，不用重做。待 BR 確認三個前提：使用者範圍、每週量、雲端 agent 預設能讀哪些場次。

**BR 2026-12-06 第四輪**（看了流程對照圖之後）：
- BR 問即時字幕能不能也改用 Qwen3-ASR 1.7B，講者用 Nemotron 3 Diarization，並要求：
  - 先看模型大小。
  - UI 顯示記憶體用量，載入哪些模型可以自己勾，講者做成選項。
  - 擔心兩個模型同時跑的記憶體、耗電、效率與品質。
- BR 問切句有沒有更好的方案，認為切句和辨識模型有關。
- BR 提出「滾動精修」：內容確定一段，就用更好的模型重翻，讓摘要與外部 agent 參考，做成選項。

host 回覆：
- **已知的模型大小與記憶體（B1 的 `/usr/bin/time -l`，處理 10 分鐘檔案）。**
  - Qwen3-ASR 1.7B 8-bit：硬碟 2.3 GB，常駐 3.0 GB，峰值 4.9 GB。
  - Qwen3-ASR 0.6B：硬碟 0.96 GB，常駐 1.5 GB，峰值 3.2 GB。
  - Nemotron 3 Diarization 的 `.nemo` 檔 193 MB，記憶體沒量。
  - FluidAudio 峰值 0.8 GB。
- **即時用 Qwen 的限制。** Qwen3-ASR 不是串流模型，mlx-audio 的 `stream_transcribe` 吃整個檔，要即時得每秒重跑一段（LocalAgreement）。
- **另一個候選。** 這台 Mac 已有天生串流的 Voxtral Mini 4B Realtime 4-bit（2.4 GB）。
- **派 B2 本機實驗。**
  - 執行：Codex gpt-6.2-sol high，不上雲、只用公開語料、新下載 ≤3 GB。
  - 輸出：`asr-bench/b2/`。
  - 量測項目：
    - Qwen 1.7B／0.6B 用 LocalAgreement、Voxtral Realtime、Nemotron 串流辨識（若合適）。
    - 延遲、改寫率、WER、記憶體、CPU、`top` 的耗電欄。
    - 最佳者與 Nemotron 3 串流同時跑的影響。
    - 新切句規則下的段長分布。
- **建議不用等 B2 先定的三件事。**
  - (a) 講者分三種開法（關／錄完再補／即時），預設「錄完再補」：錄音中零負擔，OpenAI 即時字幕的場次也適用。
  - (b) 滾動精修做成選項，模型可選。
    - 費用：terra 約 0.12、sol 約 0.24 美元／小時起。
    - 摘要讀的是英文原文（DESIGN 5.8），精修中文對摘要幫助有限。真正有幫助的是英文的錯字、術語修正，要保留原始辨識結果。
  - (c) 設定裡列出本機模型（硬碟、記憶體、下載狀態），錄音中的狀態列顯示記憶體、CPU、耗電。
- **切句。** 原本的方法是因應 OpenAI 即時服務沒有時間戳與講者的合理設計。換成本機模型後，可改用：
  - 講者換人；
  - 模型標點；
  - 時間戳量到的停頓。
- **頁面。** scratchpad `w5site/live-local.html`（Preview）。
- **磁碟提醒。** 可用約 50 GB，低於 BR 的 150 GB 底線。

**BR 2026-12-06 第五輪**

BR 的要求：
- 設定照功能分，每項一個下拉選單，用正式名詞，旁邊用「?」補說明。
- 錄音中的狀態列把三種模型（串流辨識、離線辨識、講者）用不同顏色標出各佔多少記憶體。
- 把斷句的幾種方案拉出來比較，讓使用者可以選。
- 做官方推薦的「配置檔」，例如 Realtime 配原本那套斷句，換模型就換一套配置，避免使用者看了頭痛。
- 滾動精修的模型由使用者選，旁邊標預估的時間、品質與速度。
- BR 問：現在是不是講幾個字就丟翻譯？

host 回覆：
- 不是。現在是：
  - 灰字＝這一句到目前為止的暫定譯文；
  - 白字＝判斷一句說完後整句重翻（D32、D33）。
  - 滾動精修是第三層。
- 名詞提案：
  - 串流語音辨識（Streaming ASR）
  - 離線語音辨識（Offline ASR）
  - 語者分段標記（Speaker Diarization）
  - 斷句策略
  - 即時翻譯、滾動精修
- 斷句五種做法的比較：
  - A 句號＋停頓（現行）
  - B 只看句號
  - C 時間戳停頓＋換講者＋句號
  - D VAD
  - E 固定時間（已否決）
- 建議：斷句跟著配置檔走。本機模型用 C＋A 的保護規則，要另外調參數、實測。
- 滾動精修的品質與時間只有部分實測：terra 逐句只略好、慢 0.38 秒。建議加一個翻譯盲評小實驗，花費 <1 美元，待 BR 同意。
- 頁面：scratchpad `w5site/settings.html`。

B2 草稿（10/16 完成，host 未核對）：
- Qwen3-ASR 1.7B 滾動：AMI WER 22.3%，確定 1.9–2.1 秒，2.8 GB。
- Voxtral：24.4%，0.9 秒，5 GB 且會增長。
- Nemotron 3.5 串流辨識 0.6B：28.9%，0.55 秒，1.7 GB，會議裡幾乎不打句號。
- Nemotron 辨識＋Nemotron 3 講者同時跑，兩邊都沒有變差：合計 2.8 GB，講者約 0.7 核心，94% 的字標對講者。
- 斷句規則直接套，一段中位數 3–4 個字，太碎。

**B2 完成（2026-12-06 晚，host 以 results-b2.json 核對錯字率）**

報告在 `Benchmarks/results/b2-local-streaming-asr-report.md`，索引已加列；原始資料在 `Benchmarks/private/asr-bench-2026-12-06/b2/`。

| 模型 | AMI WER | TED WER | 華語 CER | 確定 P95 |
|---|---|---|---|---|
| Qwen3-ASR 1.7B | 22.3% | 2.4% | 5.1% | 3.0–3.9 秒 |
| Voxtral | 24.4% | 2.7% | 25.1% | 1.1 秒 |
| Nemotron 3.5 | 28.9% | 4.5% | 9.8% | 0.86 秒 |
| OpenAI（M2） | 24.3% | — | — | 0.66 秒 |

- Nemotron 3.5 與 Nemotron 3 講者同時跑，互不拖慢。
- GPU 用量與耗電沒有量到；`top` 的 POWER 等於 CPU%。

host 的新建議：配置檔「雲端即時（預設）／本機即時（Nemotron 3.5，斷句待調）／匯入影片」，加上「錄完用 Qwen 1.7B 重做逐字稿＋補講者」（雲端場次也適用），待 BR 決定。

**BR 2026-12-06 第六輪**

BR 的意見：
- 「離線語音辨識」用詞奇怪，應叫 Batch ASR。原話是「Bench 的 ASR」，host 推論是 Batch。
- Qwen 字要 3 秒才出來也可以接受，只要清楚標示。
- Nemotron 3.5 看起來不錯。
- 問 Nemotron 3.5 和 3 的分工。
- 斷句的說明看不懂，要求拿網路上的影片、演講找真實情境來試。

host 回覆：
- 名詞改成「串流語音辨識（Streaming ASR）」與「批次語音辨識（Batch ASR）」。
- 串流的下拉選單加入 Qwen3-ASR 1.7B，標示「最準，字幕約 3 秒才確定」。
- Nemotron 3.5 ASR 只把語音轉成文字（RNN-T，40 種語言含 zh-TW，有標點），不標講者。Nemotron 3 Diarization 只標「什麼時候換誰講」，不出文字。兩者用時間對起來，B2 已實測一起跑。
- 派 B3（Codex gpt-6.2-sol high）：
  - 情境：網路公開影片 6 種（單人演講、多人座談、雙人快速對話、技術教學、台灣華語夾英文、現場遠距收音），加 AMI（有人工句子標註）。
  - 比較的斷句策略：A 現行、B 只看標點、C 時間戳＋換講者＋保護、D VAD＋保護。
  - 搭配的辨識模型：Nemotron 3.5、Qwen 滾動，以及 OpenAI 即時配 A。
  - 量測項目：段長、句中切斷率、混到換講者的比率、斷句延遲，以及翻譯品質盲評（luna 翻、terra 評）。
  - 付費 API 上限 3 美元，只送公開內容。
- B3 回來後，用一句話的時間軸圖重寫斷句說明。

**B3 完成（2026-12-07，host 核對 results-b3.json）**

- 情境：7 種，都是公開的網路影片加 AMI，來源與授權記在 `sources.md`。TED 的使用條款限制 AI 評測，已排除。
- 句中切斷率：

| 斷句做法 | AMI（人工標註） | 7 個情境 |
|---|---|---|
| Nemotron A | 52% | 53–84% |
| Nemotron C | 43% | 41–77% |
| Qwen A | 41% | 38–81% |
| Qwen B | 28% | 10–49% |

建議：

| 配置檔 | 斷句做法 |
|---|---|
| OpenAI 即時 | A（原本那套） |
| Nemotron 3.5 本機即時 | C：0.6 秒時間戳停頓、換講者、2 秒閒置收尾，加 A 的長短保護 |
| Qwen 本機即時 | B：只看句號，不設長度上限（華語加上限後，切斷率從 10% 升到 28%） |
| 批次 | B |

- host 的推論：Nemotron 對話幾乎不打句號，會讓 D32 的整句重翻很難觸發，翻譯盲評會驗證。
- 付費部分沒跑：host 給錯了 Keychain 項目名稱。`CLAUDE.md` 寫的 `thunderflow-openai-dev` 在這台 Mac 不存在，B1 用的是 App 自己的 `io.github.ruan330.thunderflow`／`openai-api-key`。已補派 B3b（上限 3 美元）。
- `CLAUDE.md` 的 Keychain 說明待更正，或建立該開發項目。這要 BR 決定。
- 頁面：scratchpad `w5site/seg.html`。
- 資料：`Benchmarks/private/asr-bench-2026-12-06/b3/`，不含音檔與模型。

**B3b（2026-12-07）**
- 改用 App 的 Keychain 項目後，OpenAI 回 HTTP 401（Key 失效或被換掉），花費 0，沒有送出任何資料。翻譯盲評與 OpenAI 對照仍缺，等 BR 更新 Key。
- B3 報告已寫進 `Benchmarks/results/b3-segmentation-report.md`，索引也加了一列。
- 設定頁改名為「批次語音辨識（Batch ASR）」。串流選項加入 Qwen（標示約 3 秒）；配置檔分成「本機即時・最快（Nemotron＋C）」與「本機即時・最準（Qwen＋B）」。

**B4 完成（2026-12-07，host 以 results-b4.json 核對）**

報告 `Benchmarks/results/b4-translation-models-report.md`，B3 報告補上盲評結果，索引已更新。花費 US$1.87。

| 白字模型 | 完成 P50／P95 | 每小時費用 |
|---|---|---|
| luna | 0.83／1.99 秒 | US$0.044 |
| terra | 1.36／2.33 秒 | US$0.44 |
| sol | 1.22／2.03 秒 | US$0.89 |

- 盲評 luna vs terra 是 51／57／67；terra 在座談、演講、華語較好，但裁判有位置偏差。
- prompt caching：白字的請求太短，不足 1,024 token，用不到快取。滾動精修要明確標出不變的前段，總費用省約 45%；不標反而多花 17%。
- B3 盲評：四個配置檔的建議不變，大多平手。
- host 建議：白字預設 luna，terra 當「品質優先」選項；W6a 的選單照這些數字標示；滾動精修實作明確快取。

**要 BR 決定（第二版）**：(1) 匯入辨識用 Qwen3-ASR 1.7B，0.6B 當快速選項；(2) 先做成本機小工具；(3) FluidAudio 分辨講者；(4) 保存改本機正本；(5) 和 P1–P3 同時做。以下是第一版的決定事項，留作紀錄。

**第一版的決定事項**：(1) 預設辨識（建議 Mac 內建；已被 B1 推翻）；(2) 要不要另加第三方本機模型（Whisper／Parakeet；fork 允許但要值得，建議先不加）；(3) Gemini／千問「看整部影片」只當之後的實驗、不當主幹（要上傳整部影片、時間戳未驗證）；(4) 原始影片不複製進場次，只記位置＋抽出的聲音與畫面（建議）或整部複製；(5) 和 P1–P3 小修的先後。

## W6 提案：模型供應商與配置檔（2026-12-07，待 BR 說「開始」）

**BR 原話（語音輸入）**
- 配置檔「也要可以讓 user 自己去調整之後另存」，不要寫死。
- 「Luna、Terra 我應該都會有可能用，這取決於我使用的當下可以接受多少延遲」，要讓使用者知道延遲和成本。
- 成本除了每小時，也要用「每一百萬 token 多少錢」這種標準寫法。
- 「前面的內容是不會改的，可以用 cache 的方式去降低 token 的消耗嗎？」
- Claude 的 API 也有額度可以用，兩者都試。API Key 不只 OpenAI，Grok 之類也可以支援，「先做一點點就好」。
- API Key 不用區分開發用與 App 用，BR 設定的就是可用的。舊的那組過期了，會重新設定。

**分波**

- **W6a 供應商與翻譯模型**
  - 設定頁新增「API Key」區：OpenAI、Anthropic、xAI 各一欄，存在 Keychain，附「測試連線」。
  - 即時翻譯、滾動精修、摘要各自一個下拉選單，可以選不同家的模型。每個選項標示：
    - 每百萬 token 的輸入／輸出價格；
    - 每小時的估算；
    - 實測延遲（沒有實測就寫「未測」）。
  - Anthropic 的翻譯走 Messages API，固定不變的前綴（系統提示、場次資訊、術語表、已定稿的前文）標成可快取。
  - xAI 只做 Key、測試連線、模型可選，不另外最佳化。
  - Lane：Strict，因為涉及憑證與多檔功能。
- **W6b 配置檔**
  - 官方配置檔唯讀，可以「另存為」自訂配置檔，也能改名、刪除。
  - 改了任一項就標示「已修改」，可以另存。
  - 配置檔存成 JSON 檔，符合「檔案就是資料」，可以匯出、匯入。
  - 本機模型的選項等 W5 的本機小工具做好後才會出現。
- **B4 實驗（不用等「開始」，等 BR 換好 Key 就跑）**
  - 比較 gpt-6-luna、gpt-6.1-terra（Anthropic 的 Key 設好後加 Claude Haiku 5.5、Sonnet 5.5）：白字延遲、成本、翻譯品質盲評。
  - 量 prompt caching 的命中率與實際省下的 token：OpenAI 自動快取有最短長度的門檻，每句的請求可能太短，要實測；滾動精修帶長前文，預期效果最大。
  - 同時補跑 B3b 的翻譯盲評。

**已知價格**（DESIGN 第 10 節，每百萬 token 輸入／輸出）：`gpt-6-luna` 0.10／0.50、`gpt-6.1-terra` 1／5、`gpt-6.2-sol` 2／10 美元。Claude 與 xAI 的價格在 B4 前以官方頁查證。

**Key 的現況（2026-12-07）**
- App 的 Keychain 項目 `io.github.ruan330.thunderflow`／`openai-api-key` 呼叫 OpenAI 回 401，BR 說是過期了。
- 正在跑的 App（`wt-w3` build，PID 68598）設定頁可以直接換 OpenAI Key，已叫到前景。
- Anthropic、xAI 的 Key 要等 W6a 做完、重新打包啟動後才能在 App 裡設定。
- 2026-12-07 BR 換好 OpenAI Key，host 以 /v1/models 驗證（HTTP 200）。
- 派 B4：Codex gpt-6.2-sol high，上限 5 美元，只送公開內容。內容是 luna／terra／sol 的延遲、成本、品質，prompt caching 實測，並補完 B3 的翻譯盲評與 OpenAI 對照。
- BR 說 Key「不用區分」。`CLAUDE.md`、`Scripts/measure-recording.sh`、`Scripts/phone-selftest.sh` 仍讀開發用項目 `thunderflow-openai-dev`，這個項目在這台 Mac 不存在。建議併入 W6a：改成讀 App 的項目或在設定裡選，由 builder 改。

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
