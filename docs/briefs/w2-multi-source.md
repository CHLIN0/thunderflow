# w2-multi-source：同時收好幾個來源（電腦聲音＋電腦麥克風＋藍牙耳機分開列）

- Change class: D 多檔功能（收音的即時路徑、來源選單、設定的儲存）
- Risk tags: 即時音訊執行緒（DESIGN.md 5.3 節的規則）、隱私（多收一路麥克風）→ Lane 維持 Strict
- Lane: Strict
- Input domain：一台 Mac（M 系列）；輸出是內建喇叭、耳機孔、藍牙耳機（AirPods 類）、USB；輸入是內建麥克風、藍牙耳機麥克風、USB 麥克風、iPhone（接續互通相機）、虛擬裝置；錄音中接上或拔掉任何一個；同時選 1–4 個來源
- Branch: `task/w2-multi-source`   Base: `int/wave1` 0ffec63（`br/live-context` ece4525 ＋ 合併 W1a 0d238f7 與 W1b 2ff5e7d，本機的整合分支）
- Builder: Claude Opus 5.5（medium）   Blind reviewer (planned): Codex（`review` profile）

## Goal

負責人（BR）的原話：「哪怕我帶著藍牙耳機也能在系統上是顯示有電腦內聲音、電腦麥克風、藍牙耳機類似這樣的方式可以分不同來源去收音，因為可能我帶耳機但是現場收音還是電腦比較好。」

做到：來源選單把「電腦聲音」與每一個麥克風分開列、標出種類（電腦／藍牙耳機／USB／iPhone），**可以複選**；選兩個以上時同時收、混成一路送辨識（轉錄費用不變）。戴藍牙耳機、選「電腦聲音＋電腦麥克風」時，耳機維持高音質（不被切到通話模式）。

**延後**（之後的波次）：分軌存檔（每個來源各一軌）、每個來源各自辨識並標出說話的是誰、喇叭時的回音消除與兩軌比對去重（報告網站「麥克風與回音」頁的第 2、3 步）。

## 現況（讀過的程式碼，base 0ffec63）

- `CaptureSource`（`ThunderAudio/CaptureSource.swift`）一次只有一個：`.microphone(deviceUID:)`、`.systemAudio`、`.file`。錄音中可以換（D35，`LiveRecording.switchSource(to:)`）。
- 系統音訊：Process Tap ＋私有 aggregate device，**主裝置是預設輸出裝置**（`SystemAudioDevice.composition`）。IOProc 收到 aggregate 的全部輸入聲道，`CaptureMixer.process` 把所有聲道平均成單聲道。
- 已知問題（DESIGN.md 第 12 節風險表最後一列）：輸出裝置自己也有輸入聲道時，它的麥克風會被混進系統音訊。**推論（沒有實測）**：輸出是 AirPods 時，錄系統音訊就會打開 AirPods 的麥克風，耳機被切到藍牙通話模式（音質下降、取樣率降到 16 或 24 kHz），而且 AirPods 收到的聲音被混進「系統音訊」。這正是 BR 的使用情境。
- 來源選單（`LiveView.swift` 的 `SourcePicker`）已經列出「系統音訊」「麥克風（系統預設）」與每一個輸入裝置的名稱，但是單選；戴 AirPods 時系統預設的輸入常常變成 AirPods。
- 設定存在 UserDefaults 的 `sourceKey`（`"system"` 或裝置 UID，`""` 是系統預設）。

## 設計（host 決定，builder 照做；有疑問回 host）

1. **先做實驗再定系統音訊的組成（第一個提交之前）**：用 `-diagnoseCapture`（現有）在這台 Mac 上比較兩種 aggregate：(a) 現在的「輸出裝置為主裝置＋擷取點」；(b) **只有擷取點、沒有子裝置**（`kAudioAggregateDeviceSubDeviceListKey` 空、不設主裝置；擷取點 drift compensation 開）。量的條件：內建喇叭輸出、有 App 播放與沒有播放各 12 秒，`ratio` 都要在 0.98–1.02，且 `discontinuity` 是 0。
   - (b) 通過：系統音訊（單選時也一樣）改用 (b)。這樣輸出裝置的麥克風永遠不會被打開，直接修掉上面的已知問題。
   - (b) 不通過：維持 (a)，但用 `kAudioDevicePropertyIOProcStreamUsage` 把輸出裝置自己的輸入串流標成不使用，`CaptureMixer` 也不混它們。
   - 兩種結果、數字與選了哪一個寫進 DESIGN.md 5.4 節。AirPods 上的實際效果由 BR 在操作測試時確認（矩陣 C11），builder 不必有 AirPods。
   - 出現 Core Audio 錯誤 268451843（還沒允許錄製系統音訊）時停下來回報 host，由 host 請 BR 按「允許」。
2. **新的來源型別**：`CaptureSource` 加一個 case `.mixed(systemAudio: Bool, microphoneUIDs: [String])`，只在**選了兩個以上**時使用。只選一個時照舊對應到 `.systemAudio` 或 `.microphone(deviceUID:)`，程式路徑和現在完全相同（除了第 1 點的組成）。
3. **一個 aggregate、一個 IOProc**：`.mixed` 建一個私有 aggregate device，裡面是選到的麥克風（子裝置）與擷取點（有選電腦聲音時）。
   - 主裝置（時脈）：第一個選到的麥克風，內建麥克風優先；其他子裝置與擷取點開 drift compensation。
   - 單一寫入者的規則不變：還是一個 IOProc 寫一個 RingBuffer（DESIGN.md D35 那一列擋掉的是「兩個來源各自寫同一個 RingBuffer」，這裡沒有這個問題）。
   - **混音**：開始時算好「哪些輸入串流屬於哪一個來源」的對照（不在 callback 裡算、不配置記憶體），`CaptureMixer` 先把同一個來源的聲道平均，再把各來源相加，超過 ±1 時限幅。不屬於任何選到的來源的串流（例如第 1 點 (a) 時輸出裝置的麥克風）不混。只有一個來源時結果要和現在一樣（現有的 `CaptureMixer` 測試照樣通過）。
   - 串流的順序要用實機確認（子裝置照清單順序、擷取點在後，是推論）：`-diagnoseCapture` 印出每個來源各自的最大音量，用來確認對照正確。
4. **來源選單**（`SourcePicker` 改成一個選單，內容由 ThunderUI 的純函式產生，有測試）：
   - 項目：「電腦聲音」（＝系統音訊）、每一個輸入裝置一列（名稱＋種類），分隔線，「跟著系統預設的麥克風」，分隔線，「用音檔當來源…（測試用）」（現有的規則不變）。
   - 種類由 `kAudioDevicePropertyTransportType` 判斷：內建 →「電腦」、藍牙／藍牙 LE →「藍牙」、USB →「USB」、接續互通相機 →「iPhone」、其他不標。顯示成「MacBook Pro 麥克風（電腦）」「AirPods Pro（藍牙）」。
   - 藍牙麥克風那一列的說明（滑鼠停留）：「用藍牙耳機的麥克風收音時，耳機會切到通話模式，聽到的音質會變差。現場收音建議用電腦的麥克風。」
   - 選法：「電腦聲音」與每一個裝置是可以勾選的項目，可以同時勾好幾個；「跟著系統預設的麥克風」是單獨的選擇，選它就取消其他勾選，勾其他任何一個就取消它。至少要留一個：取消最後一個勾選時不動作。
   - 選單的標題顯示目前選了什麼：一個時是它的名稱；兩個以上時是「電腦聲音＋MacBook Pro 麥克風」這種寫法（太長就截斷，滑鼠停留看完整）。
   - 錄音中、暫停中改勾選，走現有的換來源路徑（D35）：停掉舊的、用新的組合開始，日誌記一筆 `sourceChanged`、逐字稿寫「〔音訊來源：電腦聲音＋MacBook Pro 麥克風〕」。新組合開始不了時改回原本的，橫幅說明原因（和現在一樣）。
5. **設定的儲存**：新的 UserDefaults 鍵 `sourceKeys`（字串陣列，`"system"`、裝置 UID；`[""]` 是跟著系統預設）。讀取規則：有新鍵就用新鍵；沒有時把舊鍵 `sourceKey` 讀成只有一個的陣列。之後只寫新鍵。規則與「選項 → `CaptureSource`」的對照放在 ThunderKit 的公開純函式，有測試。記住的裝置現在不在時：其他還在的照用；全部都不在時用系統預設的輸入（和現在的 `MicrophoneChoice` 一樣說明改用了哪一個）。
6. **錄音中裝置有變化**（`CaptureWatch`）：
   - `.mixed` 裡任何一個麥克風不在了 → `deviceLost`，用還在的那些重新開始；一個都不剩而且沒有電腦聲音時，改用系統預設的輸入。
   - `.mixed` 含電腦聲音、而預設輸出換了（例如戴上 AirPods）→ `outputChanged`，重新建立。第 1 點選 (b) 時，判斷要和實驗結果一致（(b) 不依賴輸出裝置的話，輸出換了可以不必重建；由 builder 依實測決定並寫進 DESIGN.md）。
   - 被拿掉的裝置接回來時不自動加回（避免錄音中來源自己變來變去）；使用者可以自己再勾。
7. **喇叭的回音提醒**（只提醒，不處理）：開始或換來源時，如果同時有電腦聲音與任何麥克風，而且輸出是內建喇叭（內建裝置、data source 是喇叭而不是耳機孔）或外接喇叭類（HDMI／DisplayPort／AirPlay），顯示一次橫幅：「用喇叭播放時，麥克風也會收到喇叭的聲音，字幕可能重複。戴耳機就不會。」判斷是 ThunderUI 的純函式，有測試。
8. **場次資料**：`session.json` 的來源與日誌的 `src` 寫成「電腦聲音＋MacBook Pro 麥克風」這種字串，格式不變、`schemaVersion` 不變。費用估計不變（還是一路轉錄）。
9. **測試用的啟動參數**：`-selfTestSource` 與 `-diagnoseCapture` 接受 `mixed:system,builtin`（`builtin` 是第一個內建麥克風，也可以直接寫 UID），只從啟動參數讀。`-diagnoseCapture` 多印：每個來源各自的最大音量、開始前後輸出裝置的取樣率（藍牙耳機切到通話模式時會變）。
10. 文件：DESIGN.md 4.3 節（來源選單）、5.4 節（組成、混音、實驗結果）、5.9 節（來源字串）、第 12 節風險表的那一列（修掉就更新）；第 11 節新增 `F3`（複選＋混成一路的理由；不選的做法：分軌各自辨識（費用加倍，留到之後）、每個來源各自一個 IOProc 再用軟體混（兩個時脈要自己對齊））。

## Scope

- May change：`ThunderAudio/`（AudioCapture、CaptureSource、CaptureMixer、新檔）、`ThunderSession/CaptureWatch.swift`、`LiveRecording.swift`（只有來源相關）、`ThunderUI/`（新的選單與提醒的純函式，放新檔案）、`App/Sources/ThunderFlow/`（LiveView 的 SourcePicker、AppModel 的來源相關部分、AppSettings 的來源鍵、ThunderFlowApp 的自我檢查與 diagnose 參數）、對應的 `Tests/`、DESIGN.md、TESTS.md（用 `Scripts/list-tests.py` 重新產生）、`docs/test-matrix.md` 的 C 列只能填測試位置與結果。
- Must not touch：W1a／W1b 的功能（agent 入口、翻譯等級）、`ThunderEngines/`、`iOS/`、`PhoneAudioCapture.swift` 的行為（`CaptureSource` 加 case 後 iPhone 版要能編譯：`.mixed` 在 iPhone 上丟 `unsupported`）、翻譯與轉錄的設定、其他預設值。預設的來源維持「系統音訊」。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 C1–C12。
- 測試先行：先提交會失敗的測試（`test:`），再實作（`feat:`）。
- 跑測試（這台 Mac 的 Xcode 工具鏈編不過 Swift Testing 的 macro）：
  `/private/tmp/claude-501/-Users-br--t3-scratch-2026-11-25-https-github-com-ruan330-thunderflow-ec8f906d/b80a7cf9-7576-4950-90ca-880462debe32/scratchpad/swift-clt test --package-path Packages/ThunderKit [--filter X]`
  （內容：`DEVELOPER_DIR=/Library/Developer/CommandLineTools`、PATH 前面加 CLT、`-Xswiftc -F<CLT Frameworks>` 與兩個 rpath）。打包：`PATH=/Library/Developer/CommandLineTools/usr/bin:$PATH make app`。
- 這台 Mac 完整跑測試時，起點就有 2 個 CAF 相關的測試失敗（RecordingMerger 截斷的分段、SessionFinalizer 合併長度不符），機器忙時有幾個時間相關的測試會逾時、單獨重跑會過。回報時分開列。
- Live smoke required：yes。C10 由 builder 先跑一次、host 再跑；C11 由 BR 操作。builder 不要讀鑰匙圈（`-diagnoseCapture` 不需要 Key；要跑整場的自我檢查回 host）。

## Design gate

- [ ] host 自查 prd-check
- [ ] Codex（`review` profile）run 1

## Open questions / builder discretion

- 第 1 點實驗之後 (a)／(b) 的選擇（依數字）；第 6 點 (b) 時要不要對輸出換了重建。
- 型別與檔案的確切名稱；`CaptureWatch.Snapshot` 怎麼表示好幾個使用中的裝置。

## Done when

- [ ] C1–C10 本機通過；`make test` 除了起點就失敗的 2 個以外全綠；`make phone` 能編譯
- [ ] `Scripts/check-no-dependencies.sh` 通過；`Scripts/list-tests.py --check` 通過；secret scan（`gitleaks`，沒有就註明）乾淨
- [ ] 盲審 VERDICT: MERGE（上限 3 次）
- [ ] 本機分支提交完成、回報 head SHA 與第 1 點的實驗數字；**不 push**

## Must not

- 在即時音訊 callback 裡配置記憶體、上鎖、寫 log、等待（DESIGN.md 5.3 節）。
- 刪除、跳過或放寬任何既有測試；改 CI 設定求綠。
- 改變預設的來源、翻譯或轉錄的設定。
- 讀取鑰匙圈、把任何憑證寫進檔案或 log。
- push、merge、force-push。

## Notes / pointers

- `AudioCapture.swift` 第 185–206 行（組成）、290–330 行（系統音訊）、350–380 行（IOProc）；`CaptureMixer.swift`；`CaptureWatch.swift`；`AppModel.swift` 的 `sourceChanged(to:)`、`devicesChanged`、`captureSource(for:)`；`LiveView.swift` 的 `SourcePicker`。
- 報告網站「麥克風與回音」頁的建議順序（先分開收、依輸出裝置判斷；AirPods 時用 Mac 內建的麥克風）。
- 計畫：`docs/plans/2026-11-29-live-context.md`。
