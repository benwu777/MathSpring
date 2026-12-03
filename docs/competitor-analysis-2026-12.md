# 競品比較與加強建議

整理日期：2026-12-02。競品資訊來自 App Store 頁面與第三方評測（見文末來源），價格與免費額度會變動，引用前請再確認。MathSpring 的狀態以 `develop` @ 9dd991f 為準。

## 結論

MathSpring 的內容量與付費模式有競爭力；弱項是「卡關時沒有提示」和「商店頁沒把賣點講出來」。

## 比較表

| | MathSpring | Think!Think! | Beast Academy | Brilliant | 台灣奧數／題庫類 App |
|---|---|---|---|---|---|
| 年齡 | 小一～高三 | 6～8 歲為主 | 小一～小五 | 成人、青少年 | 多半只到國小 |
| 內容 | 6,537 題，附圖形與完整詳解 | 120+ 種小遊戲 | 1,000+ 課、2 萬+ 題 | 互動課程 | 題庫或考卷 |
| 付費 | **一次買斷** | 訂閱 $3.99／$9.99 | 訂閱 | 訂閱，約 $25～30／月 | 多為訂閱，很多已多年沒更新 |
| 免費版 | 全部題目可作答，每天 3 題看詳解 | 每天只能玩少量 | 無 | 每天 1 課 | 不一 |
| 離線、不收集資料 | 是 | 否 | 否 | 否 | 不一 |
| 難度自動調整 | 只統計弱項概念 | 有 | — | 有 | 無 |
| 卡關時的提示 | 無，只有答案與完整詳解 | — | 有 | 有（AI 助教） | 少數有 AI 解題 |

**MathSpring 獨有的賣點**：一次買斷不用訂閱、一個 App 涵蓋小一到高三、完全離線且零資料收集、四種語言。家長對「又一個訂閱」普遍反感，這是最有力的差異。

## 建議加強

### 上架前（只改文案與截圖，不動程式）

- [ ] **繁中關鍵字補滿。** 目前只用 30／100 字，缺少「奧數、資優、國小、國中、高中、思考、解題、會考」等家長會搜的詞。
- [ ] **截圖加上方標語，但不要提價格或付費方式。** Apple 允許在真實畫面上方加文案，但 Guideline 2.3.7 不准截圖、名稱、副標題出現價格相關字眼，論壇有開發者因「免費」「折扣」這類字被退件。所以「一次購買」「不用訂閱」只能寫在描述，截圖改用功能賣點，例如「小一到高三，6,500+ 題」「完全離線、不收集資料」「每題都有完整詳解」。
- [ ] **描述第一段先講差異化。** 改成先講「一次買斷、免訂閱、涵蓋小一到高三」，再講功能。
- [ ] **英文副標題縮到 30 字元以內。** 目前 `Offline math practice and thinking challenges` 為 45 字元，App Store Connect 填不進去；可改為 `Offline Math Thinking Practice`（30 字元）。

### 1.1 版

- [ ] **提示層。** 在「答案」與「完整詳解」之間加「提示」（第一步或關鍵想法）。免費版可開放提示，完整詳解維持付費價值。
- [ ] **弱項直接變練習。** 已有 `ConceptMastery` 統計弱概念，加一顆「針對弱項練習」自動出題，是補「難度自動調整」最便宜的方式。
- [ ] **每日提醒。** 設計已在 `docs/daily-reminder-handoff.md`，尚未實作；搭配既有的連續天數與每日任務才撐得住留存。
- [ ] **家長週報。** 讓家長看到本週題數與弱概念；家長是付費者，這比給孩子的獎章更能促成購買。

### 長期，不急

- **互動式題目**（拖拉、點選）：Brilliant、Think!Think! 的核心，但成本高且與「大量好題＋詳解」定位不同，不建議硬追。
- **iCloud 同步**：設計已在 `docs/icloud-sync-handoff.md`，等使用者反映多裝置需求再做。

## 附註

- `lib/src/app_strings.dart` 的 `demoNote`、`previewQuestion`、`vectorDrawingTitle`、`bitmapAssetsLabel` 是示範字串，程式中沒有被引用，使用者看不到，不影響審核；之後可清掉。

## 來源

- [Think!Think! — App Store](https://apps.apple.com/us/app/id1082259392?l=en-us)
- [Think!Think! — Common Sense Media](https://www.commonsensemedia.org/app-reviews/thinkthink)
- [Beast Academy Online 訂閱](https://beastacademy.com/online/enroll)
- [Beast Academy Review — Smarter Learning Guide](https://smarterlearningguide.com/beast-academy-review)
- [Brilliant — App Store](https://apps.apple.com/us/app/-/id913335252)
- [Brilliant review 2026 — Headway](https://makeheadway.com/blog/brilliant-review/)
- [小學數學樂園 — App Store](https://apps.apple.com/tw/app/id1549814360)
- [中小學題庫 — App Store](https://apps.apple.com/tw/app/id6746760091)
