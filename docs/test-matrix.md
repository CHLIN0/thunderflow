# 驗收矩陣（fork：br/live-context）

Host 擁有這份檔案，派工前寫好。builder 只能補「測試位置」與結果，不能刪、跳過或放寬任何一列。
每一列從真正的入口描述行為；builder 自己的測試只是輔助證據。標明每列是真的服務、mock 還是沒跑。

## W1a agent 入口（brief：`docs/briefs/w1a-agent-entry.md`）

Input domain：一台 Mac、Library 0–5,000 場、任何 Unicode 標題、本機或 iCloud 的 Library、Finder 搬移／改名、異常結束後重啟。

| 列 | 驗收（入口看到的行為） | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| A1 | 同一個 UUID 永遠得到同一個短碼 `TF-` ＋前 6 碼大寫十六進位 | ThunderKit 公開 API | unit | 盲審 | 改成取後 6 碼 → 紅 | synthetic | | yes | |
| A2 | 提示文字和 brief 第 4 點逐字一致；空欄位是「（無）」，`{nextLine}`＝行數＋1，`{elapsed}` 是 時:分:秒 | ThunderKit 公開 API | unit | 盲審 | 改一個字 → 紅 | synthetic | | yes | 用固定的場次資訊比對整段文字 |
| A3 | 開始錄音後 `Agent/by-id/<UUID>`、`by-id/TF-…`、`current` 都指向工作目錄裡這一場 | ThunderKit（hub 元件，暫存資料夾） | unit | 盲審 | 不建 current → 紅 | synthetic | | yes | |
| A4 | 搬進 Library、自動命名、使用者改名之後，by-id 指向新的資料夾；`current` 在停止後消失 | ThunderKit | unit | 盲審 | 改名不更新 → 紅 | synthetic | | yes | |
| A5 | 重新掃描：Finder 搬過的場次修正連結；資料夾不見或在垃圾桶的連結移除；hub 不存在時自動建立 | ThunderKit | unit | 盲審 | 不移除失效連結 → 紅 | synthetic | | yes | |
| A6 | `live-status.json` 的欄位與 brief 第 3 點一致；`state` 跟著開始／暫停／繼續／停止／完成變化；`files` 只列存在的檔案 | ThunderKit | unit | 盲審 | 暫停不寫 → 紅 | synthetic | | yes | |
| A7 | 錄音中連續新增很多行時，`live-status.json` 最多每 2 秒寫一次，最後一次一定反映最新行數；寫入不在 `RecordingSession.process` 裡 | ThunderKit（假時鐘） | unit | 盲審 | 拿掉節流 → 紅 | synthetic | | yes | 搭配讀 diff 確認不在錄音路徑 |
| A8 | 隱藏的自我檢查用合成音檔跑一整場：錄音中與結束後印出 by-id 指向、`current` 有無、`live-status.json` 的 state 與 files；結束後 by-id 指向 Library 的資料夾、state＝finished、files.transcript 有值 | App（`-selfTestFile -agentPath`） | live smoke | host | — | 真的服務（約 US$0.03） | 手動，指令附在 PR | no | 附 head SHA 與截圖 |
| A9 | 即時翻譯頁顯示短碼、詳細頁與即時頁的「複製給 agent」把提示放進剪貼簿；既有「複製逐字稿路徑」照舊 | App 畫面 | e2e（自我檢查截圖＋剪貼簿內容印出） | host | — | 合成音檔 | 手動 | no | |

## W1b 處理等級（brief：`docs/briefs/w1b-translation-tiers.md`）

Input domain：tier nil／priority；scope 全部／只定稿；hedge 0.5–10 秒；give-up 2–30 秒；整句模式與暫定譯文的四種組合。

| 列 | 驗收 | 入口 | 層級 | 誰跑 | 弄壞時會紅？ | 資料 | 測試位置 | CI | 備註 |
|---|---|---|---|---|---|---|---|---|---|
| B1 | scope＝全部時行為和現在完全相同（既有 `ServiceTierTests` 不改、照樣通過） | ThunderKit | unit | 盲審 | — | synthetic | `ServiceTierTests` | yes | |
| B2 | scope＝只定稿：逐段定稿、整句、定稿的重試與備援帶 priority；逐段暫定與整句暫定是 nil | `TranslationPlanner` | unit | 盲審 | 暫定也帶 → 紅 | synthetic | | yes | 四種模式組合都要涵蓋 |
| B3 | serviceTier 是 nil 時，任何 scope 下所有請求都是 nil | `TranslationPlanner` | unit | 盲審 | | synthetic | | yes | |
| B4 | 設定：新使用者預設「關閉」；舊鍵 `fastTranslation=true` 讀成「全部」；三種選項接到 Configuration 的 tier 與 scope | 轉換函式（ThunderKit） | unit | 盲審 | 舊鍵沒轉 → 紅 | synthetic | | yes | |
| B5 | `thunderbench live` 接受 `--tier-scope`、`--hedge-after`、`--give-up-after`，`--events` 格式不變（`provisional-sim.py real` 讀得進來） | CLI | e2e（不連網：參數解析＋用既有 fixture 跑分析腳本） | 盲審 | | fixture | | no | |
| B6 | 對真的服務：同一段 10 分鐘語料跑「全部」與「只定稿」，請求統計顯示只定稿時暫定請求都沒有 priority，白字延遲接近「全部」 | CLI（真的服務） | live smoke | host | — | 真的服務（每次約 US$0.2） | 手動 | no | 附 head SHA |
