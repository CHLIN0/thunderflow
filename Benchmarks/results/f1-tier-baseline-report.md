# F1 基準與 priority（fork，2026-11-29）

一次只改一個變數：所有翻譯請求開 `service_tier: priority`，其他設定和 App 的預設相同（`--sentences --sentence-provisional --provisional-first-words 2`，`gpt-live-transcribe` delay low、`gpt-6-luna`）。上游 4b8cb4e，未改程式碼。

## 材料

- 一場真實的英文講座（負責人自己的錄音，只放 `Benchmarks/private/`，這裡只寫統計），第 1–11 分鐘。
- AMI 會議語料庫（CC BY 4.0）ES2004a、EN2002a 的 Mix-Headset，第 1–11 分鐘（和 `m2-local-asr-report.md` 同一段）。
- 合成稿 keynote、meeting、lecture（約 90 秒，`thunderbench synth`）。

## 結果（秒）

| 材料 | 句數 | 白字中位數 基準 → priority | 白字 P95 | 第一個中文字中位數 | 第一個中文字 P95 |
|---|---|---|---|---|---|
| 講座 10 分鐘 | 103 / 102 | 1.10 → 0.81 | 2.43 → 1.61 | 0.86 → 0.82 | 2.69 → 2.51 |
| ES2004a 10 分鐘 | 150 / 147 | 0.94 → 0.77 | 1.93 → 1.65 | 1.05 → 0.79 | 3.00 → 2.88 |
| EN2002a 10 分鐘 | 168 / 163 | 1.05 → 0.78 | 2.23 → 1.57 | 1.01 → 0.78 | 3.14 → 2.22 |
| 合成稿 3 段（基準跑兩次） | 約 19 ×3 | 1.11–1.52 → 0.83–0.86 | 2.0–3.1 → 1.2–1.6 | 1.05–1.56 → 0.77–0.87 | — |

白字從英文定稿起算；第一個中文字從這一段第一個英文字起算。每 10 分鐘轉錄計費約 US$0.17。

## 讀法

- priority 讓白字中位數穩定快約 0.2–0.3 秒，P95 快 0.3–0.8 秒，三種材料方向一致，且大於合成稿兩次基準之間的差距。
- 第一個中文字的改善比較小（講座 0.04 秒、會議約 0.25 秒）。
- EN2002a 的基準有 4 段沒有中文定稿（254 段中 250 段有），priority 那次全部都有；原因還沒查（可能是放棄期限 8 秒內沒有結果）。
- 每種設定只跑一次（10 分鐘語料）；P95 的差距要再跑一次確認。
- 下一步（W1b）：只對定稿開 priority，看白字是否保留這次的改善、灰字回到基準，並統計各種請求的數量估算費用。

## 重現

```sh
B=Tools/thunderbench
# 片段：afconvert -f WAVE -d LEI16@24000 -c 1 <原始音檔> /tmp/full.wav，再切第 60–660 秒
OPENAI_API_KEY=... $B/.build/release/thunderbench live Benchmarks/private/clips/<材料>.wav \
  --sentences --sentence-provisional --provisional-first-words 2 [--service-tier priority] --quiet --events <輸出>/events.jsonl
```
