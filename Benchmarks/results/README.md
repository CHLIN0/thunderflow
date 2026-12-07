# 實驗報告索引

找資料先看這一頁。每份報告一列：回答什麼問題、結論一句話、關鍵字（方便搜尋）。新增報告時同時加一列，舊結論被推翻時在這裡註明。

| 報告 | 日期 | 回答的問題 | 結論（一句） | 關鍵字 |
|---|---|---|---|---|
| [m0-report.md](m0-report.md) | 2026-11-20 | OpenAI 即時翻譯 API（`gpt-realtime-translate`）能不能直接用？ | 英文逐字稿好，但中文只有簡體、標點不可靠；建議改用文字模型逐句翻 | realtime translate、簡體、延遲、術語 |
| [m0b-report.md](m0b-report.md) | 2026-11-20 | 純轉錄連線（`gpt-live-transcribe`）加文字模型翻譯行不行？ | 採用這個方向；第 6 節的真實錄音推翻了第 1 節第 3 點 | live transcribe、gpt-6-luna、延遲、真實錄音 |
| [m2-sentence-report.md](m2-sentence-report.md) | 2026-11-22 | 逐段翻譯太零碎怎麼辦？ | 一句說完就整句重翻（D32），一樣快、通順得多 | 整句翻譯、D32、暫定譯文、改寫率 |
| [m2-provisional-report.md](m2-provisional-report.md) | 2026-11-22 | 暫定譯文要不要開、怎麼翻？ | 改成整句的暫定譯文（D33） | 暫定譯文、D33、灰字 |
| [m2-local-asr-report.md](m2-local-asr-report.md) | 2026-11-25 | 即時字幕能不能改用 Apple 本機辨識？ | 準確度接近 OpenAI 即時，但英文改寫 30–46%、確定得晚；即時字幕繼續用 OpenAI | SpeechAnalyzer、SpeechTranscriber、本機、免費模式、AMI |
| [f1-tier-baseline-report.md](f1-tier-baseline-report.md) | 2026-11-29 | 翻譯請求開 `priority` 有多快？（fork） | 白字中位數快約 0.2–0.3 秒；建議 fork 預設「只加速定稿」 | priority、service tier、白字延遲、F1 |
| [b1-asr-diarization-report.md](b1-asr-diarization-report.md) | 2026-12-06 | 匯入影片用哪個辨識最準？能不能分辨講者？（fork） | 真實語料上本機 Qwen3-ASR 最準（演講 2.97%、華語 4.87%）；講者分辨：英文四人會議本機 FluidAudio 最好（DER 18%，OpenAI 27%），7 人會議 NVIDIA Nemotron 3 最好（9.8%，FluidAudio 只抓到 4 人） | Qwen3-ASR、Whisper、Parakeet、Apple、gpt-transcribe、diarization、DER、FluidAudio、Nemotron、Sortformer、AMI、TED-LIUM、AISHELL-4、匯入影片、W5 |
| [b2-local-streaming-asr-report.md](b2-local-streaming-asr-report.md) | 2026-12-06 | 即時字幕能不能改用本機模型？講者能不能同時即時跑？（fork） | 跑得動，但沒有一個同時比得上 OpenAI 的準和快：Nemotron 3.5 最快（確定 P95 0.86 秒）但會議錯字 28.9%、幾乎不打句號；Voxtral 準確度相當（24.4%）但華語差、記憶體會長；Qwen3-ASR 最準但確定要 3–4 秒。辨識＋Nemotron 3 講者同時跑互不拖慢（合計 2.8 GiB） | streaming ASR、即時字幕、本機、Qwen3-ASR、Voxtral Realtime、Nemotron 3.5、LocalAgreement、diarization、記憶體、斷句、W5 |
| [b3-segmentation-report.md](b3-segmentation-report.md) | 2026-12-07 | 換成本機辨識後，斷句（何時送翻譯）要怎麼切？（fork） | Qwen 只看句號最好（AMI 句中切斷 28%，現行做法 41%）；Nemotron 幾乎不打句號，用時間戳停頓＋換講者（43%）；OpenAI 維持現行；批次用句號；翻譯盲評同方向（大多平手） | segmentation、斷句、Segmenter、VAD、Silero、時間戳、句號、Nemotron 3.5、Qwen3-ASR、配置檔、W5 |
| [b4-translation-models-report.md](b4-translation-models-report.md) | 2026-12-07 | 白字用 luna、terra、sol 各要多久、多少錢、品質差多少？prompt caching 能省多少？（fork） | luna 完成 0.83 秒、每小時 US$0.044；terra 慢約 0.5 秒、貴 10 倍、盲評 67 勝 51 負；白字的請求太短用不到快取，滾動精修明確標前段可省約 45% | translation、gpt-6-luna、gpt-6.1-terra、gpt-6.2-sol、latency、cost、每百萬 token、prompt caching、priority、滾動精修、W6 |

## 語料

- 合成語音：`Benchmarks/synthetic/`（`thunderbench synth` 產生音檔到 `Benchmarks/data/`，不進 git）。
- 公開真實語料：AMI（CC BY 4.0）、TED-LIUM 3、AISHELL-4。下載方式見各報告。
- 私人錄音：只放 `Benchmarks/private/`（不進 git），報告只寫統計數字。
- 錄下來的 API 事件：`Benchmarks/fixtures/`（給引擎測試重播）。
