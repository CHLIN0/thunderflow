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

1. **先做實驗再定系統音訊的組成（第一個提交之前）**：用 `-diagnoseCapture`（現有）在這台 Mac 上比較三種 aggregate：(a) 現在的「輸出裝置為主裝置＋擷取點」；(b) **只有擷取點、沒有子裝置**（`kAudioAggregateDeviceSubDeviceListKey` 空、不設主裝置；擷取點 drift compensation 開）；(c) (a) 加上用 `kAudioDevicePropertyIOProcStreamUsage` 把輸出裝置自己的輸入串流標成不使用（設定後讀回來確認，設定或讀回失敗就當成 (c) 不可用）。量的條件：內建喇叭輸出、有 App 播放與沒有播放各 12 秒，`ratio` 都要在 0.98–1.02，且 `discontinuity` 是 0。
   - 優先順序 (b) → (c) → (a)：選第一個通過的。(b) 從結構上就不會打開輸出裝置的麥克風；(c) 只保證 callback 拿不到那些串流，**藍牙麥克風實際有沒有被打開是推論，要實機確認**；(a) 是現狀，已知問題不變。
   - 實機確認方法（給 C11）：`-diagnoseCapture` 印出輸出裝置開始前後的取樣率，以及輸出裝置是不是有任何程式在用（`kAudioDevicePropertyDeviceIsRunningSomewhere`：這是整個裝置的狀態，不代表麥克風那一端在跑，只當參考）。判斷有沒有被切到通話模式看取樣率：戴 AirPods 時開始前後取樣率變了，就是被切到了。
   - **(b) 與 (c) 都不通過時停下來回 host**，不要直接用 (a) 往下做：這一波的目標之一（戴耳機時音質不變）在 (a) 做不到，要由 host 和 BR 決定。
   - Mac 上 (b) 或 (c) 通過、但 C11 戴 AirPods 時取樣率仍然變了：這是合併前要 BR 決定的事（照樣合併並記 follow-up，或先撤下這部分），不自動當成 follow-up。
   - 三種結果、數字與選了哪一個寫進 DESIGN.md 5.4 節。builder 不必有 AirPods。
   - 出現 Core Audio 錯誤 268451843（還沒允許錄製系統音訊）時停下來回報 host，由 host 請 BR 按「允許」。
2. **新的來源型別**：`CaptureSource` 加一個 case `.mixed(systemAudio: Bool, microphoneUIDs: [String])`，只在**選了兩個以上**時使用。只選一個時照舊對應到 `.systemAudio` 或 `.microphone(deviceUID:)`，程式路徑和現在完全相同（除了第 1 點的組成）。
3. **一個 aggregate、一個 IOProc**：`.mixed` 建一個私有 aggregate device，裡面是選到的麥克風（子裝置）與擷取點（有選電腦聲音時）。
   - 主裝置（時脈）：第一個選到的麥克風，內建麥克風優先；其他子裝置與擷取點開 drift compensation。
   - 單一寫入者的規則不變：還是一個 IOProc 寫一個 RingBuffer（DESIGN.md D35 那一列擋掉的是「兩個來源各自寫同一個 RingBuffer」，這裡沒有這個問題）。
   - **混音**：開始時算好「哪些輸入串流屬於哪一個來源」的對照（不在 callback 裡算、不配置記憶體），`CaptureMixer` 先把同一個來源的聲道平均，再把各來源相加，超過 ±1 時限幅。不屬於任何選到的來源的串流（例如第 1 點 (a)／(c) 時輸出裝置的麥克風）不混。只有一個來源時結果要和現在一樣（現有的 `CaptureMixer` 測試照樣通過）。每個來源的最大音量用 atomic 記下來（給 diagnose 與之後用）。
   - **對照的來源**：從 Core Audio 查出來，不靠假設的順序：aggregate 建好後查實際的子裝置清單（`kAudioAggregateDevicePropertyActiveSubDeviceList`）、每個子裝置的輸入串流數、擷取點的串流數，和 aggregate 的輸入串流清單對起來；對不起來（數量不符）就不開始，丟出有說明的錯誤。「子裝置照清單順序、擷取點在後」是推論，要用下面的實機方法確認。對照的計算是純函式，有測試。
   - **實機確認對照**（C10）：用兩種能分辨的刺激，一次只讓一個來源有聲音：(1) 沒有 App 播放：擷取點那一組的最大音量必須正好是 0（數位靜音），麥克風那一組 > 0（底噪）；(2) 系統音量調到 0、用 `afplay` 播一個音檔：擷取點那一組 > 0（推論：擷取點拿到的是調音量之前的聲音，要實測），麥克風那一組接近 (1) 的底噪。對照交換、重複或漏掉時，這兩種至少一種會失敗。推論不成立（例如 (2) 擷取點也是 0）時，改用其他能分辨的方法並寫進報告。
   - **取樣率**：`start()` 回傳 aggregate 實際送出的取樣率（aggregate 的 nominal sample rate＝主裝置的；開始前讀輸入串流的格式確認是 32-bit 浮點、取樣率和回傳的一致，不一致就不開始）。不能沿用系統音訊那條路用擷取點取樣率的寫法。檢查格式的部分是純函式，有測試（含麥克風 24 kHz、主裝置 48 kHz 的情況）。
   - 選幾個都可以，不設上限；測到 4 個為止。
4. **來源選單**（`SourcePicker` 改成一個選單，內容由 ThunderUI 的純函式產生，有測試）：
   - 項目：「電腦聲音」（＝系統音訊）、每一個輸入裝置一列（名稱＋種類），分隔線，「系統預設的麥克風（開始時決定）」，分隔線，「用音檔當來源…（測試用）」（現有的規則不變）。
   - 「系統預設的麥克風（開始時決定）」的行為和現在的「麥克風（系統預設）」相同：開始收音（或重新開始收音）時用當時的系統預設；錄音中系統預設換了、但原本的裝置還在時**不跟著換**（現在的 `CaptureWatch` 就是這樣，加一個測試把它定下來）。滑鼠停留的說明：「開始錄音時用 macOS 設定的輸入裝置。戴藍牙耳機時，系統預設常常會變成耳機的麥克風。」
   - 種類由 `kAudioDevicePropertyTransportType` 判斷：內建 →「電腦」、藍牙／藍牙 LE →「藍牙」、USB →「USB」、接續互通相機 →「iPhone」、其他不標。顯示成「MacBook Pro 麥克風（電腦）」「AirPods Pro（藍牙）」。
   - 藍牙麥克風那一列的說明（滑鼠停留）：「用藍牙耳機的麥克風收音時，耳機會切到通話模式，聽到的音質會變差。現場收音建議用電腦的麥克風。」
   - 選法：「電腦聲音」與每一個裝置是可以勾選的項目，可以同時勾好幾個；「系統預設的麥克風（開始時決定）」是單獨的選擇，選它就取消其他勾選，勾其他任何一個就取消它。至少要留一個：取消最後一個勾選時不動作。
   - 選單的標題顯示目前選了什麼：一個時是它的名稱；兩個以上時是「電腦聲音＋MacBook Pro 麥克風」這種寫法（太長就截斷，滑鼠停留看完整）。
   - 錄音中、暫停中改勾選，走現有的換來源路徑（D35）：停掉舊的、用新的組合開始，日誌記一筆 `sourceChanged`、逐字稿寫「〔音訊來源：電腦聲音＋MacBook Pro 麥克風〕」。新組合開始不了時改回原本的，橫幅說明原因（和現在一樣）。
   - **權限**：開始錄音、以及錄音中改成含麥克風的組合之前，只要組合裡有任何麥克風，就先確認麥克風權限（現在只有 `.microphone` 會確認，`AppModel.swift` 約 459 行）。開始時沒有權限：和現在一樣不開始，同一段橫幅。錄音中改組合時沒有權限：不換，繼續用原本的來源，橫幅「沒有麥克風的權限，所以沒有加入麥克風，繼續用「<原本的來源>」錄同一場。請到「系統設定 → 隱私權與安全性 → 麥克風」打開 ThunderFlow。」組合裡有電腦聲音而系統音訊還沒授權時，開始收音會直接失敗（錯誤 268451843，DESIGN.md 5.4 節），沿用現在 `systemAudioNotStarted` 的處理與文字。
   - **收不到聲音的提醒**：`.mixed` 用麥克風的規則（看混好的音量）。某一個來源單獨沒聲音、其他有聲音時不提醒（**延後**：每個來源各自的提醒）。
   - **App 裡所有判斷來源種類的地方**（例如 `devicesChanged` 只在 `source == .systemAudio` 時才問預設輸出、`silenceSource`、`isAnotherProcessPlaying` 的條件）改用「組合裡有沒有電腦聲音／麥克風」的 helper，不留下只認 `.systemAudio`、`.microphone` 的條件。
5. **設定的儲存**：新的 UserDefaults 鍵 `sourceKeys`（字串陣列，`"system"`、裝置 UID；`[""]` 是跟著系統預設）。讀取規則：有新鍵就用新鍵；沒有時把舊鍵 `sourceKey` 讀成只有一個的陣列。之後只寫新鍵。規則與「選項 → `CaptureSource`」的對照放在 ThunderKit 的公開純函式，有測試。記住的裝置現在不在時：其他還在的照用；全部都不在時用系統預設的輸入（和現在的 `MicrophoneChoice` 一樣說明改用了哪一個）。
6. **錄音中裝置有變化**（`CaptureWatch`）：
   - `.mixed` 裡任何一個麥克風不在了 → `deviceLost`，用還在的那些重新開始；一個都不剩而且沒有電腦聲音時，改用系統預設的輸入。
   - `.mixed` 含電腦聲音、而預設輸出換了（例如戴上 AirPods）→ `outputChanged`，重新建立。第 1 點選 (b) 時，判斷要和實驗結果一致（(b) 不依賴輸出裝置的話，輸出換了可以不必重建；由 builder 依實測決定並寫進 DESIGN.md）。
   - 被拿掉的裝置接回來時不自動加回（避免錄音中來源自己變來變去）；使用者可以自己再勾。之後再重新開始（例如睡眠喚醒）用的是縮小後的組合。
   - **縮小後的組合要記下來**：現在 `RecordingSession.recordInterruption` 只有 `sourceChanged` 才記 `src`（`RecordingSession.swift` 約 254 行）。改成：重新開始之後實際用的來源字串和之前不同時（不論原因），就把新的來源字串傳進去，日誌的 gap 帶 `src`、`session.json` 的來源加上它，原因（`deviceLost` 等）不變。這也修掉現在單一麥克風不見、改用系統預設時沒記下改用了哪個的問題。`src` 出現在其他原因的 gap 上是只增不改，`schemaVersion` 不變；DESIGN.md 第 947 行附近的日誌說明一起更新。
7. **喇叭的回音提醒**（只提醒，不處理）：開始或換來源時，如果同時有電腦聲音與任何麥克風，而且輸出是內建喇叭（內建裝置、data source 是喇叭而不是耳機孔）、HDMI、DisplayPort、AirPlay 或判斷不出來的種類，顯示一次橫幅：「用喇叭播放時，麥克風也會收到播放的聲音，字幕可能重複。建議戴耳機。」耳機孔、藍牙、USB 不提醒（藍牙與 USB 也可能是喇叭，分不出來，當成耳機；使用教學裡說明）。判斷是 ThunderUI 的純函式，有測試。
8. **場次資料**：`session.json` 的來源與日誌的 `src` 寫成「電腦聲音＋MacBook Pro 麥克風」這種字串，格式不變、`schemaVersion` 不變。費用估計不變（還是一路轉錄）。
9. **測試用的啟動參數**（只從啟動參數讀）：
   - `-selfTestSource` 與 `-diagnoseCapture` 接受 `mixed:system,builtin`（`builtin` 是第一個內建麥克風，也可以直接寫 UID）。`-diagnoseCapture` 多印：每個來源各自的最大音量、子裝置與串流的對照、開始前後輸出裝置的取樣率與它的輸入是不是在跑（第 1 點）、第 1 點用的是哪一種組成（`-diagnoseComposition a|b|c` 可以指定，給實驗用）。
   - `-selfTestSourceSteps "<秒>:<動作>;…"`：自我檢查錄音中依時間做動作，動作是 `pause`、`resume`、`sources=<同上的寫法>`。`sources=` 必須呼叫和選單**同一個** AppModel 方法（選單勾選走的那一個），不可以另寫一條路。每個動作之後印一行 `selfTest: step <動作> → source=<實際的來源字串> state=<狀態>`；結束時印出 `session.json` 的來源。
   - 自我檢查結束後也印出設定裡 `sourceKeys` 的值（確認選單的選擇有存起來）。
   - `-selfTestDefaultsSuite <名稱>`：自我檢查讀寫設定時改用這個 UserDefaults suite，**不碰負責人自己的設定**（自我檢查的實例和負責人用的 App 是同一個 bundle id）。用同一個 suite、不給 `-selfTestSource` 再開一次時，開始錄音前印出 `selfTest: restored sourceKeys=<值> source=<對應的來源字串>`，確認重開之後選擇還在。
   - `-simulateMicrophoneDenied YES`（只在自我檢查時有效）：App 問麥克風權限時當成被拒，走和真的被拒同一段程式，用來驗證開始與換組合時的處理。
10. 文件：DESIGN.md 4.3 節（來源選單）、5.4 節（組成、混音、實驗結果）、5.9 節（來源字串、gap 的 `src`）、第 12 節風險表的那一列（修掉就更新）；第 11 節新增 `F3`（複選＋混成一路的理由；不選的做法：分軌各自辨識（費用加倍，留到之後）、每個來源各自一個 IOProc 再用軟體混（兩個時脈要自己對齊））。
11. **使用教學（host 寫，不是 builder）**：host 在 builder 交付、C10 通過之後寫一份短的繁體中文教學，放在 fork 的 `docs/guide/quick-start.md`，同時放進報告網站給 BR 看。內容：打開哪一個 App、第一次的權限（麥克風、錄製系統音訊）、戴 AirPods 時建議的勾法（電腦聲音＋電腦麥克風）、錄音中改來源、「複製給 agent」、加速翻譯的三個選項、C11 要試的幾件事與看到什麼算正常。交給 BR 操作測試之前要完成。

## Scope

- May change：`ThunderAudio/`（AudioCapture、CaptureSource、CaptureMixer、新檔）、`ThunderSession/CaptureWatch.swift`、`LiveRecording.swift`（只有來源相關）、`RecordingSession.swift`（只有 `recordInterruption` 的 `src` 規則，第 6 點）、`ThunderUI/`（新的選單與提醒的純函式，放新檔案）、`App/Sources/ThunderFlow/`（LiveView 的 SourcePicker、AppModel 的來源相關部分、AppSettings 的來源鍵、ThunderFlowApp 的自我檢查與 diagnose 參數）、對應的 `Tests/`、DESIGN.md、TESTS.md（用 `Scripts/list-tests.py` 重新產生）、`docs/test-matrix.md` 的 C 列只能填測試位置與結果。
- Must not touch：W1a／W1b 的功能（agent 入口、翻譯等級）、`ThunderEngines/`、`iOS/`、`PhoneAudioCapture.swift` 的行為（`CaptureSource` 加 case 後 iPhone 版要能編譯：`.mixed` 在 iPhone 上丟 `unsupported`）、翻譯與轉錄的設定、其他預設值。預設的來源維持「系統音訊」。

## Tests

- Matrix rows：`docs/test-matrix.md` 的 C1–C17。
- 測試先行：先提交會失敗的測試（`test:`），再實作（`feat:`）。
- 跑測試（這台 Mac 的 Xcode 工具鏈編不過 Swift Testing 的 macro）：
  `/private/tmp/claude-501/-Users-br--t3-scratch-2026-11-25-https-github-com-ruan330-thunderflow-ec8f906d/b80a7cf9-7576-4950-90ca-880462debe32/scratchpad/swift-clt test --package-path Packages/ThunderKit [--filter X]`
  （內容：`DEVELOPER_DIR=/Library/Developer/CommandLineTools`、PATH 前面加 CLT、`-Xswiftc -F<CLT Frameworks>` 與兩個 rpath）。打包：`PATH=/Library/Developer/CommandLineTools/usr/bin:$PATH make app`。
- 這台 Mac 完整跑測試時，起點就有 2 個 CAF 相關的測試失敗（RecordingMerger 截斷的分段、SessionFinalizer 合併長度不符），機器忙時有幾個時間相關的測試會逾時、單獨重跑會過。回報時分開列。
- Live smoke required：yes。C10 由 builder 先跑一次、host 再跑；C11 由 BR 操作。builder 不要讀鑰匙圈（`-diagnoseCapture` 不需要 Key；要跑整場的自我檢查回 host）。

## Design gate

- [x] host 自查 prd-check
- [x] Codex（gpt-6.1-sol high）run 1：REVISE，7 個 P1：混合來源的權限與收不到聲音的提醒沒寫；裝置不見後縮小的組合記不下來（`recordInterruption` 只有 sourceChanged 才記 src）；「跟著系統預設」名不符實；退路 (c) 沒有被實驗；串流對照的實機檢查分不出交換；矩陣缺從真正入口的操作；使用教學沒有交付物。3 個 P2：取樣率、來源數上限、回音提醒的文字。全部改進第 1、3、4、6、7、9、11 點與 C1、C2、C8、C10、C13–C17
- [x] run 2（verify）：P1-1、2、3、5、7 與 3 個 P2 FIXED；P1-4、P1-6 PARTIAL（(b)(c) 都不通過時沒有回 host 的條件；重開後設定還在、App 層的權限拒絕沒有從入口驗）；沒有新的 P1；2 個 follow-up（C13 的來源數、DeviceIsRunningSomewhere 是整個裝置的狀態）。VERDICT REVISE。
- [x] 上限 2 次已用完，host 依 run 2 的具體說明補上（第 1 點回 host 的條件與合併前要 BR 決定的情況、第 9 點 `-selfTestDefaultsSuite` 與 `-simulateMicrophoneDenied`、C13 (2)(3)、C13 的來源數、DeviceIsRunningSomewhere 的說明），不再跑第 3 次；這兩項在盲審 round 1 時由審查者一併核對

## Open questions / builder discretion

- 第 1 點實驗之後 (a)／(b) 的選擇（依數字）；第 6 點 (b) 時要不要對輸出換了重建。
- 型別與檔案的確切名稱；`CaptureWatch.Snapshot` 怎麼表示好幾個使用中的裝置。

## Done when

- [ ] C1–C10、C12、C14–C17 本機通過（C10 的 (1)(2)(4) 由 builder 跑；C13 由 host 跑）；`make test` 除了起點就失敗的 2 個以外全綠；`make phone` 能編譯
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

## 審查與驗收紀錄（host）

- Builder：Claude Opus 5.5 medium（T3 child）。組成實驗 (a)(b)(c) 都通過（ratio 0.999–1.001、不連續 0），選 (b) 只有擷取點。內建喇叭沒有輸入串流，(c) 在這台 Mac 上沒有真的關掉任何東西。
- 盲審 Codex gpt-6.1-sol high round 1（a075a98）：MERGE，沒有 P0/P1；突變兩個（混音除以來源數、重新開始時丟掉縮小後的組合）都變紅。P2（開始失敗後重試撞到只能設定一次的檢查）`fixed_in_pr` c93e9f7。
- Host 決定（builder 待決 3）：權限被拒時把 `sourceKeys` 與選單改回實際在用的來源，ca0e1b9；狀態列來源文字改成從尾巴截斷、至少 150 pt，ca0e1b9。builder 的 red-then-green：CaptureMixerReconfigureTests、MicrophonePermissionRevertTests。
- Host 實機（head ca0e1b9 的 build）：C10 (3) mixed 一整場有字幕、`session.json` 來源「電腦聲音＋MacBook Pro Microphone、MacBook Pro Microphone」；C13 (1) 每一步照預期、日誌兩筆 sourceChanged（src 正確）、`sourceKeys` 存進 `-selfTestDefaultsSuite`，負責人自己的設定沒有 `sourceKeys`；(2) 重開還原；(3) 拒絕時來源維持系統音訊、日誌沒有 sourceChanged、`sourceKeys`＝["system"]；直接用 mixed 開始時不開始並顯示橫幅。單一系統音訊（組成 (b)）一整場有字幕。狀態列截圖看得到「電腦聲音＋MacBook Pro…」。
- 待 BR：C11（AirPods）。follow-up（P3，owner host）：狀態列擠的時候「翻譯即時」縮成「翻…」；每個來源各自的收不到聲音提醒。
