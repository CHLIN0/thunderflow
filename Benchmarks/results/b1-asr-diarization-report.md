# B1 實驗報告：匯入影片用的語音辨識與講者分辨（fork，2026-12-06）

> **要回答的問題**：匯入現成的影片時，用哪個辨識最準、最快？能不能分辨誰在說話？（負責人 2026-12-06：要用真實語料比，不用合成語音。）
> **比較對象**：Apple SpeechTranscriber、Whisper large-v3／turbo、Qwen3-ASR 1.7B／0.6B、Parakeet TDT 0.6B v3、OpenAI gpt-transcribe、OpenAI gpt-4o-transcribe-diarize；講者分辨：FluidAudio、OpenAI 講者版。
> **材料**：全部是公開的真人錄音配人工逐字稿：AMI（英文四人會議）、TED-LIUM 3（英文演講）、AISHELL-4（華語會議）。
> **執行**：Codex gpt-6.2-sol 實跑，host（Claude Opus 5.5）核對 `results.json`。實驗腳本與每次實跑的指令在負責人電腦的 `Benchmarks/private/asr-bench-2026-12-06/`（不進 git），還沒有移植到 `Tools/thunderbench`。
> **相關**：[M2 報告](m2-local-asr-report.md)（Apple 對 OpenAI 即時，只比了兩個）；計畫 `docs/plans/2026-11-29-live-context.md` 的「W5 提案」。

2026-12-06，Apple M4 Pro，48 GB 統一記憶體，macOS 26.2（25C56）。

## 結論

- **Parakeet TDT 0.6B v3 在演講測試最快。** 每處理 10 分鐘音訊需 7.85 秒，英文錯字率（WER，即每百個參考字的替換、漏字和多字數）為 4.69%。Qwen3-ASR 1.7B（8-bit）的演講 WER 最低，為 2.97%，每 10 分鐘需 29.04 秒。較小的 Qwen3-ASR 0.6B 為 3.21%，耗時 13.83 秒。
- **多人會議適合另外選引擎。** 七個通用轉錄設定中，Qwen3-ASR 1.7B（8-bit）的 AMI WER 最低，為 21.51%。OpenAI gpt-transcribe 在 AMI 為 32.68%，在 TED 為 6.63%。OpenAI 講者版在兩段 AMI 的轉錄 WER 為 18.95%，每 10 分鐘需 167.58 秒。
- **講者標籤需要保留修正空間。** 把重疊發言納入後，本機 FluidAudio 的講者分辨錯誤率（DER，即漏標、誤標及講者錯配時間除以人工標註的講者發言時間）為 17.98%，OpenAI 講者版為 26.80%。兩場人工標註各有 4 位講者，FluidAudio 輸出 4、4 個標籤，OpenAI 輸出 12、14 個標籤。
- **中文切片以 Qwen3-ASR 1.7B（8-bit）最準。** 統一轉簡體後，字元錯誤率（CER）為 4.87%，耗時 26.63 秒。這個結果來自同一場華語會議中的 10 分鐘。

## 條件與資料

- **英文會議 AMI**。ES2004a、EN2002a 各取原錄音第 60–660 秒，共 20 分鐘。使用官方 v1.6.2 人工逐字稿。兩場各有 4 位講者，正規化後參考稿分別有 1,146、2,183 個字。多人同時開口時，人工稿按字的開始時間交錯排序。跨系統可用同一套規則比較，絕對 WER 會受到同時發言的字序影響。[AMI Corpus](https://groups.inf.ed.ac.uk/ami/download/)
- **英文演講 TED-LIUM release 3 legacy test**。三場原始 SPH 音檔配人工 STM 字幕，共 29.78 分鐘。各取第一句到最後一句標註範圍，剪除人工稿明確標示忽略、且與計分區間無交會的區域，保留其餘停頓。三場計分音檔長 459.13、345.21、982.36 秒。[資料集與人工測試稿](https://huggingface.co/datasets/kfajdsl/tedlium) · [TED-LIUM release 3 論文](https://arxiv.org/abs/1805.04699)
- **華語會議 AISHELL-4**。取官方測試集 S_R004S03C01 的第 1 個麥克風通道與第 240–840 秒。以每分鐘為候選起點，先取有最多講者各發言至少 10 秒的視窗，再以講者發言總時長決定。本段共 3 位活躍講者，按人工 TextGrid 區間中點納入文字，再按開始時間排序。中文結果也會受重疊發言和切邊影響。[AISHELL-4 官方測試集](https://huggingface.co/datasets/AISHELL/AISHELL-4/tree/main/test)
- **音訊與計分**。均用 16 kHz、16-bit、單聲道音訊。本機用 WAV，雲端用由同一音訊無損轉出的 FLAC。英文一律使用 thunderbench 的 normalize() 後做字詞 Levenshtein 編輯距離，中文使用 OpenCC t2s，再保留字母與數字做字元編輯距離。替換／刪除／插入依編輯路徑計數。
- **速度**。先做短片暖機，每段以新程序實跑一遍，記從啟動到輸出寫完的經過時間。本機包含載入模型，雲端包含上傳、等候和回傳。第一次下載、建置與轉檔在計時外。各本機 ASR 依序執行，部分暖機及早期樣本期間有背景下載或建置。每 10 分鐘秒數以該組總耗時除以總音訊長度再乘 600。RSS 是程序在 RAM 中的最大常駐量，Apple 系統服務與 GPU 共用記憶體可能另計，雲端的 RSS 只涵蓋本機客戶端。
- **辨識設定**。Apple 用既有 thunderbench，英文 en-US、中文 zh-TW，取 final 事件依起點排序。Whisper 用既有 mlx-whisper 0.4.3／MLX 0.31.1，停用前段文字作為提示。Qwen 用 mlx-audio 0.6.9，30 秒分塊。Parakeet 用 parakeet-mlx 0.8.0，120 秒分塊與 15 秒重疊。英文和華語以各工具可用的語言提示固定。未提供自訂詞彙、人工逐字稿提示或講者範例。

## 結果表

### 英文 WER 與速度

每組 WER 以參考字數加權。S/D/I 為替換／刪除／插入，秒數為每 10 分鐘音訊。

| 系統 | AMI WER | AMI 秒 | AMI S/D/I | TED WER | TED 秒 | TED S/D/I |
|---|---:|---:|---:|---:|---:|---:|
| Apple SpeechTranscriber | 25.71% | 8.75 | 192/628/36 | 5.89% | 11.68 | 99/206/24 |
| Whisper large-v3-turbo | 29.05% | 13.87 | 156/776/35 | 5.35% | 15.17 | 76/199/24 |
| Whisper large-v3 | 29.02% | 34.94 | 171/761/34 | 5.21% | 41.73 | 71/197/23 |
| Qwen3-ASR 1.7B（8-bit） | 21.51% | 25.22 | 167/509/40 | 2.97% | 29.04 | 74/67/25 |
| Qwen3-ASR 0.6B（8-bit） | 23.49% | 12.02 | 172/573/37 | 3.21% | 13.83 | 79/77/23 |
| Parakeet TDT 0.6B v3 | 29.23% | 8.20 | 159/788/26 | 4.69% | 7.85 | 98/129/35 |
| OpenAI gpt-transcribe | 32.68% | 10.87 | 125/931/32 | 6.63% | 10.46 | 73/276/21 |
| OpenAI gpt-4o-transcribe-diarize | 18.95% | 167.58 | 268/245/118 | — | — | — |

逐段欄位為 WER／實際秒數。最大 RSS 為該系統各英文樣本的最高值。

| 系統 | ES2004a | EN2002a | Eric Mead | Gary Flake | James Cameron | 最大 RSS GiB |
|---|---:|---:|---:|---:|---:|---:|
| Apple SpeechTranscriber | 21.47%／7.18 | 27.94%／10.32 | 5.03%／9.58 | 3.18%／8.59 | 7.34%／16.63 | 0.06 |
| Whisper large-v3-turbo | 22.08%／13.23 | 32.71%／14.50 | 3.64%／12.28 | 2.90%／9.23 | 7.13%／23.66 | 1.81 |
| Whisper large-v3 | 25.48%／28.40 | 30.87%／41.49 | 3.51%／34.43 | 2.27%／25.18 | 7.17%／64.64 | 3.46 |
| Qwen3-ASR 1.7B（8-bit） | 17.19%／20.35 | 23.77%／30.09 | 3.11%／24.79 | 2.54%／17.35 | 3.06%／44.34 | 2.90 |
| Qwen3-ASR 0.6B（8-bit） | 17.80%／10.51 | 26.48%／13.52 | 3.05%／11.57 | 2.63%／8.65 | 3.50%／20.95 | 1.54 |
| Parakeet TDT 0.6B v3 | 27.05%／7.56 | 30.37%／8.85 | 4.17%／6.24 | 4.08%／4.56 | 5.18%／12.57 | 0.80 |
| OpenAI gpt-transcribe | 20.33%／10.42 | 39.17%／11.32 | 4.11%／9.21 | 2.27%／7.60 | 9.52%／14.33 | 0.07 |
| OpenAI gpt-4o-transcribe-diarize | 16.49%／145.81 | 20.25%／189.35 | — | — | — | 0.05 |

### 華語 CER

| 系統 | CER | 秒／10 分鐘 | 替換／刪除／插入 | 人工／辨識字元 |
|---|---:|---:|---:|---:|
| Qwen3-ASR 1.7B（8-bit） | 4.87% | 26.63 | 35/61/30 | 2586/2555 |
| Qwen3-ASR 0.6B（8-bit） | 5.49% | 13.74 | 50/65/27 | 2586/2548 |
| Apple SpeechTranscriber | 7.62% | 7.61 | 73/95/29 | 2586/2520 |
| Whisper large-v3 | 11.21% | 46.44 | 62/209/19 | 2586/2396 |
| Whisper large-v3-turbo | 11.21% | 16.63 | 59/213/18 | 2586/2391 |
| OpenAI gpt-transcribe | 11.91% | 10.43 | 52/236/20 | 2586/2370 |

### 講者分辨 DER

使用每段 AMI 人工分句所指向的首、末有效字時間建立講者發言區間，裁切至音檔範圍，合併同一講者彼此交疊的區間。以 pyannote.metrics 4.3.0 尋找全段最佳的一對一講者配對。每個人工邊界排除 ±125 毫秒（collar 0.25 秒），主要分數計入重疊發言，另列排除重疊的分數。

| 系統 | AMI 片段 | DER 含重疊 | DER 排除重疊 | 漏標／誤標／錯配 講者秒 | 輸出標籤 | 實際秒 |
|---|---|---:|---:|---:|---:|---:|
| FluidAudio offline | ES2004a | 19.43% | 12.88% | 55.80/10.28/11.57 | 4 | 2.96 |
| FluidAudio offline | EN2002a | 16.99% | 6.89% | 62.44/6.51/30.80 | 4 | 2.20 |
| OpenAI gpt-4o-transcribe-diarize | ES2004a | 29.85% | 21.22% | 98.47/8.42/12.40 | 12 | 145.81 |
| OpenAI gpt-4o-transcribe-diarize | EN2002a | 24.73% | 6.63% | 133.26/3.79/8.09 | 14 | 189.35 |

OpenAI 已將 gpt-4o-transcribe-diarize 標示為已棄用，公告停用日期為 2027-02-26。[OpenAI 檔案轉錄文件](https://developers.openai.com/api/docs/guides/speech-to-text)

### 重複輸出

每段計算同一正規化片段出現至少 4 次的不同文字型態數，另計連續出現至少 4 次的串數。OpenAI gpt-transcribe 的 JSON 只有整篇文字，因此以標點和換行為切分代理。模型片段長度不同，常見應答也可能真的重複。

| 系統 | AMI 重複型態／連續串 | TED 重複型態／連續串 | AISHELL-4 重複型態／連續串 |
|---|---:|---:|---:|
| Apple SpeechTranscriber | 2/0 | 0/0 | 0/0 |
| Whisper large-v3-turbo | 2/0 | 0/0 | 1/0 |
| Whisper large-v3 | 2/0 | 0/0 | 1/0 |
| Qwen3-ASR 1.7B（8-bit） | 0/0 | 0/0 | 0/0 |
| Qwen3-ASR 0.6B（8-bit） | 0/0 | 0/0 | 0/0 |
| Parakeet TDT 0.6B v3 | 3/0 | 0/0 | — |
| OpenAI gpt-transcribe | 3/0 | 0/0 | 0/0 |
| OpenAI gpt-4o-transcribe-diarize | 6/0 | — | — |

## 跳過的系統與原因

- **pyannote speaker-diarization-community-1**。公開權重頁要求授權。匿名讀取 `config.yaml` 實測回 HTTP 401，本次改用 FluidAudio 的本機管線。[模型存取頁](https://huggingface.co/pyannote/speaker-diarization-community-1)
- **Parakeet 的華語測試**。NVIDIA 的 Parakeet TDT 0.6B v3 語言清單以歐洲語言為主，華語列跳過。[NVIDIA 模型卡](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)

## 花費

- **OpenAI 合計約 US$0.6704**，依成功回應的 `usage` 和模型頁費率估算，包含暖機。明細在 `logs/cloud-usage.jsonl`。
- gpt-transcribe 共 7 次、計費 3,601 秒，每分鐘 US$0.0045，估 US$0.2701。[gpt-transcribe 費率](https://developers.openai.com/api/docs/models/gpt-transcribe)
- gpt-4o-transcribe-diarize 共 3 次、輸入 23,095 token、輸出 34,261 token，每百萬 token 分別按 US$2.50、US$10 估 US$0.4003。[講者版費率](https://developers.openai.com/api/docs/models/gpt-4o-transcribe-diarize)

## 加測：NVIDIA Nemotron 3 Diarization（同日）

負責人提到 NVIDIA 新出的 8 人講者模型，同一天用同樣的計分方式加測（Codex gpt-6.2-sol 實跑，host 核對 `results-diar2.json`）。新增一段 AISHELL-4 的 7 人片段（L_R004S02C01 第 840–1440 秒；掃描官方測試集 574 個 10 分鐘視窗，活躍講者最多是 7 位，找不到 8 人的片段）。Nemotron 用 NVIDIA NeMo Speech 的固定版本原始碼在 CPU 上跑（PyPI 的 NeMo 3.0.0 載入時回報 `self_attention_model='rope' is not supported`）。

每格：DER 含重疊／排除重疊（%） · 輸出講者數 · 秒／10 分鐘。

| 系統 | ES2004a（4 人） | EN2002a（4 人） | AISHELL-4（3 人） | AISHELL-4（7 人） |
|---|---:|---:|---:|---:|
| FluidAudio 離線 | 19.43／12.88 · 4 · 2.96 | 16.99／6.89 · 4 · 2.20 | 3.26／3.26 · 2 · 2.06 | 17.71／16.43 · 4 · 2.34 |
| Nemotron 3 離線 | 31.00／29.32 · 4 · 12.84 | 22.80／15.63 · 4 · 13.10 | 1.83／1.83 · 3 · 12.10 | 9.77／8.95 · 7 · 11.79 |
| Nemotron 3 串流 | 30.70／28.83 · 4 · 166.07 | 23.12／15.73 · 4 · 165.50 | 2.39／2.39 · 3 · 157.77 | 10.56／9.64 · 7 · 155.61 |
| Sortformer 4spk v2 離線 | 29.37／27.08 · 4 · 16.83 | 20.04／11.29 · 4 · 18.08 | 2.32／2.32 · 3 · 17.83 | 33.75／31.75 · 4 · 21.82 |
| OpenAI 講者版 | 29.85／21.22 · 12 · 145.81 | 24.73／6.63 · 14 · 189.35 | — | — |

- **人多時 Nemotron 明顯較好**：7 人片段只有它抓對 7 個人（DER 9.77%）；FluidAudio 和舊版 Sortformer 都只標出 4 個人。
- **英文四人會議 FluidAudio 較好**（加權 17.98%，Nemotron 離線 26.12%）。Nemotron 在 AMI 的錯誤幾乎都是漏標（257.67 秒裡 253.17 秒）。
- **速度**：FluidAudio 每 10 分鐘 2–3 秒，Nemotron 離線約 12–13 秒（CPU），串流整檔處理約 156–166 秒。
- **限制**：多人的情境只有一段 7 人華語會議；沒有 8 人以上的片段；Nemotron 沒試 GPU（MPS）。
