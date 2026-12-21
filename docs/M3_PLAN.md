# SPIN ARENA M3 計畫：把接觸計算改寫成 C++

- 日期：2026-12-20
- 前一階段：`docs/M2_SUMMARY.md`
- 已確認的設計：
  - M3 先把物理計算改寫成 C++（GDExtension），提升效能，之後再加陀螺種類、競技場或更多陀螺。
  - 編譯工具用 MinGW-w64（WinLibs GCC 16.2.0）、SCons 4.11.1，以及 godot-cpp 的 `godot-4.3-stable` 版本。

## 1. 目標

把每個物理步中最花時間的 GDScript 計算改寫成 C++，而且對戰結果維持不變。完成後，無畫面時每個物理步的時間要明顯低於即時上限 1.04 ms（960 Hz），以後加入新內容時有餘裕。

## 2. 現況（M3.0 量測）

### 2.1 編譯環境

- godot-cpp `godot-4.3-stable`：在 `F:\dev\godot-cpp-4.3`，用 MinGW 編譯成功。
- 擴充骨架：`native/` 是原始碼，輸出是 `m03b/bin/spin_native.windows.template_debug.x86_64.dll`，大小 0.61 MB。
  - C++ 執行階段程式庫是靜態連結，只用到 Windows 內建的 UCRT，不需要另外附 MinGW 的 DLL。
- `compatibility_minimum = "4.3"`：同一個 DLL 在 Godot 4.3、4.4.1 和 4.8 都能載入，並能建立 `SpinNative`。

### 2.2 時間分布

量測方式：Godot 4.4.1，無畫面模式，自動對戰，用 `Time.get_ticks_usec()` 分段計時。計時本身會增加約 10～20% 的時間。

| 項目 | 種子 4（14,864 步） | 種子 7（5,265 步） |
|---|---|---|
| 整場實際時間（不計時的版本） | 8.2 s（每步 0.55 ms） | 3.4 s（每步 0.64 ms） |
| `_integrate_forces` 合計 | 5.0 s | 1.9 s |
| 競技場接觸 `_solve_edge` | 2.9 s（58%） | 0.93 s（49%） |
| 陀螺之間的接觸 `TopContact._solve` | 1.35 s（27%） | 0.71 s（37%） |
| 其中 `_step_omega` | 1.1 s，621,184 次（每步 42 次） | 0.44 s，247,700 次 |
| 其中 `_part_deepest` | 0.34 s，40,503 次 | 0.07 s，10,935 次 |
| 其中 `TopContact._closest` | 0.44 s，6,706 次（每次 65 µs） | 0.24 s，5,225 次 |

結論：

- GDScript 約佔每步時間的 60%，其餘是 Jolt 本身和引擎的固定成本。
- 時間主要花在兩個接觸求解器裡的小型向量運算。`_step_omega` 在衝量迭代中每步被呼叫約 42 次，每次約 1.8 µs，大部分是 GDScript 的呼叫和物件成本。
- 只改寫最底層的小函式（例如 `_step_omega`）效果有限：每次從 GDScript 呼叫 C++ 也要約 1 µs。要有明顯效果，必須把整個求解器（迴圈加上它呼叫的函式）一起移到 C++。

## 3. 原則

- **結果不變：** C++ 版本要重現 GDScript 版本的計算順序和數值型別，目標是逐位元相同。
  - GDScript 的 `float` 是 64 位元，但 `Vector3`、`Basis` 是 32 位元。C++ 要用同樣的型別，並在同樣的位置轉換。
  - 編譯時關閉 `a * b + c` 的合併運算（`-ffp-contract=off`）和 fast-math。
- **GDScript 保留為參考實作：** 加一個開關（例如 `native_contact`）選擇用哪一個版本。測試案例可以兩個版本都跑並比較。沒有載入 DLL 時，自動使用 GDScript 版本。
- **物理不改：** 只改寫，不修正、不調整。改寫時如果發現 GDScript 版本有錯誤，另外記錄，在 M3 之後處理。
- **DLL 放進版本控制：** 其他人不用安裝編譯工具也能執行遊戲。編譯的中間檔不放進版本控制。

## 4. 工作項目

| 項目 | 內容 | 驗收 |
|---|---|---|
| M3.0 | 編譯環境、擴充骨架、時間分布量測（已完成，見第 2 節） | DLL 在 3 個 Godot 版本都能載入 |
| M3.1 | 競技場的形狀計算：`ArenaProfile.surface`、`cylinder_gap_bound`、各零件的最深點搜尋 `_part_deepest` | 每次呼叫的結果和 GDScript 逐位元相同（用隨機輸入比對大量呼叫） |
| M3.2 | 整個競技場接觸 `_solve_edge`：撞擊時刻預測、衝量迭代、`_step_omega`、位置修正 | 測試套件兩個引擎都和基準相同；40 個種子和 72 場掃描的結果和 GDScript 版本相同 |
| M3.3 | 陀螺之間的接觸 `TopContact._solve` 和 `_closest` | 同 M3.2 |
| M3.4 | 效能量測與報告：無畫面和有畫面的每步時間、最長的格 | 記錄改善的幅度；寫 `docs/M3_RESULTS.md` |

每一項完成後各自 commit。

## 5. 驗證

- **逐呼叫比對（M3.1）：** 一個測試腳本用固定種子產生大量輸入，同時呼叫 GDScript 版本和 C++ 版本，比較每個輸出的位元。
- **整體比對（M3.2、M3.3）：**
  - 兩個引擎的測試套件和基準比較（1,122 項）。
  - 72 場發射掃描和 40 個種子各跑一次 GDScript 版本、一次 C++ 版本，比較每一場的結果行。
- **如果無法做到逐位元相同：** 例如 `sin`、`cos`、`sqrt` 的程式庫和引擎不同。這時改用「測試套件全部在容許範圍內，而且 40 個種子的勝負都相同」為標準，並在報告中列出差異和原因，不重新儲存基準。

## 6. 風險

| 風險 | 對策 |
|---|---|
| 32 位元和 64 位元的轉換位置不同，結果在最後幾個位元不同，而對戰是混沌系統，差異會放大 | 逐呼叫比對先找出差異；照 GDScript 的型別逐行改寫 |
| 數學函式和引擎使用的實作不同 | 盡量使用 godot-cpp 的 `Math` 和 `Basis`、`Quaternion` 的實作（和引擎原始碼相同） |
| 在 C++ 中讀寫 `PhysicsDirectBodyState3D` 的成本 | 在 GDScript 中讀一次狀態，傳入 C++，結果傳回後再寫入 |
| 改寫後 GDScript 和 C++ 兩份程式要一起維護 | 以後修改物理時兩份一起改，並用逐呼叫比對檢查 |
| 只有 Windows 的 DLL | M3 只支援 Windows。其他平台在需要時再編譯 |

## 7. M3.1 結果：競技場的形狀計算

### 7.1 改寫的範圍

`native/src/arena_contact.cpp` 逐行對應以下 GDScript：

- `ArenaProfile`：`_init`、`surface`、`cylinder_gap_bound`；
- `DiagnosticTop`：`_support`、`_arena_deepest`、`_edge_surface`、`_edge_deepest`。

`SpinNative` 提供 `set_arena`、`set_edge`、`arena_surface`、`arena_gap_bound`、`arena_deepest`、`edge_deepest`，目前只給比對腳本用。M3.2 才接進物理步。

### 7.2 型別對應

| GDScript | C++ |
|---|---|
| `float` 變數、`sqrt`、`absf`、`maxf` | `double`、`std::sqrt`、`std::fabs`、`std::fmax` |
| `Vector2`、`Vector3` 的運算、`length()`、`dot()`、`cross()`、`normalized()` | godot-cpp 的同名函式，用 `float` 計算 |
| 讀取向量分量（`p.x`） | 轉成 `double` |
| `Vector3 * float`、`Vector3(a, b, c)`、`Vector2(a, b)` | 先把 `double` 轉成 `float` |
| `pow(x, 2.0)` | `x * x`（見 7.3） |

### 7.3 找到的差異：`pow`

第一次比對 14 萬次有 2 次不同，都在碗形競技場的 `cylinder_gap_bound`，差在 `double` 的最後一位。

- 原因：x = 0.3388468244075775 時，引擎的 `pow(x, 2.0)` 是正確捨入的結果，等於 `x * x`。這個 DLL 連結的 Windows UCRT `pow` 卻少了最後一位。
- 確認：3 個 Godot 版本各用 200 萬個隨機輸入（0.001～1）檢查，引擎的 `pow(x, 2.0)` 每次都等於 `x * x`。
- 作法：程式中 `pow` 的指數都是 2，C++ 改用 `x * x`。

### 7.4 比對結果

比對腳本：`m03b/scripts/tests/native_compare.gd`。

- 涵蓋兩種競技場（平底，和碗形 0.4 m）的 `surface`、`cylinder_gap_bound`，以及三種零件（尖端、本體、配重）的最深點；另外涵蓋直線邊緣的最深點。
- 輸入：點分布在地面、圓角和牆附近（包括陷入的位置）；軸向從直立到傾斜 100°。

| 引擎 | 種子 1、2、3 各 35 萬次 | 結果 |
|---|---|---|
| Godot 4.3 | 1,050,000 次 | 0 個不同 |
| Godot 4.4.1 | 1,050,000 次 | 0 個不同 |
| Godot 4.8 | 1,050,000 次 | 0 個不同 |

每次呼叫的時間（Godot 4.4.1，C++ 的時間包含從 GDScript 呼叫的成本）：

| 函式 | GDScript | C++ |
|---|---|---|
| `surface` | 2.2 µs | 1.9 µs |
| `cylinder_gap_bound` | 0.7 µs | 0.5 µs |
| 最深點（平底） | 40 µs | 3.5 µs |
| 最深點（碗形） | 95 µs | 5.2 µs |
| 最深點（直線邊緣） | 40 µs | 3.8 µs |

簡單的函式幾乎全是呼叫成本，最深點搜尋快了 10～18 倍。這也表示 M3.2 要把整個 `_solve_edge` 移到 C++，迴圈裡才不會一再付出呼叫成本。
## 8. M3.2 競技場接觸移植與驗證

`native/src/edge_solver.cpp` 接續 M3.1 的形狀查詢，計算近場篩選、最早撞擊時刻、自由轉動與步進角速度、法向與摩擦衝量、位置修正及接觸紀錄。DiagnosticTop 負責讀寫物理狀態。未改動陀螺間的 TopContact、參數與基準檔。

預設載入支援 solve_edge 的 SpinNative 0.3。缺少擴充或僅有 M3.1 時自動使用 GDScript。Godot 的 `--` 後可加 `native_contact=off` 強制參考版，或 `native_contact=on` 要求原生版（若回退會報錯）。

### 8.1 實測環境與限制

Linux x86_64，Godot 4.8 stable，godot-cpp godot-4.3-stable，GCC 編譯測試用 .so，關閉浮點收縮及 fast-math。以下為 Linux 實測。Windows DLL 由 LLVM-MinGW 20261215 UCRT x64 交叉編譯，使用相同 godot-cpp 標籤與浮點選項，靜態連結 C++ 執行庫。已核對 PE 匯出 spin_native_init 和相依項，尚未在 Windows 載入或跑對戰。DLL SHA-256 為 `e808433aa90b462503f3fcf8520e0c1baaf867bbbb571f8c24b20998cb25fc13`。

### 8.2 結果

| 引擎 | GDScript | C++ | 各版對基準超差 |
| --- | --- | --- | --- |
| Jolt（jolt_override.cfg，頻率 ×2） | 103/103 通過 | 103/103 通過 | 0/1122 |
| GodotPhysics3D | 97/103 通過 | 97/103 通過 | 4/1122 |

- GodotPhysics3D 未通過案例兩版皆為 A1-01、A3-06、A3-07、A4-06、A4-07、B3-P2。另有 B2-03 倒地時間 28.314583 → 28.429167 s、穩定時間 28.227083 → 28.341667 s，B3-01 能量回升比 1.303e-4 → 4.676e-7、穿透 0.1155 → 0.2004 mm 超差。以相同 fixed-fps 15 關閉原生重跑這兩案，摘要逐字一致。兩案未啟用解析接觸。原因未確定，保留原基準。
- 完整套件 GodotPhysics3D 參考版用正常時鐘、原生版 fixed-fps 15，Jolt 兩版 fixed-fps 60。兩版摘要不同的案例為 GodotPhysics3D B1-A01、A02、B01、B02、C01、C02、C03（皆屬 B1）以及 Jolt B1-C01。這些案例使用引擎碰撞形狀，數值在基準容差內。使用解析接觸的案例摘要相同。
- GodotPhysics3D，fixed-fps 60，每場獨立行程，種子 1–40 與 M2.1 全部 72 組發射，兩版共 112 對 battle 及 check 行逐字一致，全部 finite=true。M3.1 形狀複測 7000 次無差異。
- 仍待確認 Windows 實機結果及上述基準差異。從根目錄執行 `python native/verify_m32.py godot`（可代入 Godot 4.4+ console 執行檔路徑），在暫存副本以 fixed-fps 60 比對兩個引擎、40 個種子及 72 組發射。任何摘要差異或超差都會列出並傳回非零狀態。

## 9. M3.3 陀螺間接觸（2026-12-21）

SpinNative 0.4 的 `native/src/top_contact.cpp` 移植 TopContact 的最近點搜尋與雙體接觸求解。尖端、軸桿、本體和配重依原順序配對。圓盤投影到第 60 次仍未收斂時，改由雙向圓周取樣及黃金分割搜尋。保留原本的預測接觸、回彈門檻、8 次衝量迭代、摩擦限制及各半的位置修正。競技場和雙體求解共用 `contact_motion.h` 的角速度運算。

GDScript 負責讀寫兩顆陀螺的物理狀態。預設檢查 solve_pair，舊擴充會回退至參考版。使用 `native_contact=off` 關閉兩種原生接觸，或用 `native_contact=on` 要求兩者可用，回退時會報錯。未變更基準、物理參數或對戰規則。

### 9.1 Godot 4.8 stable / Linux x86_64

兩版都採 headless、fixed-fps 60。Jolt 使用專案 jolt_override.cfg，物理頻率乘 2。

| 驗證 | 結果 |
| --- | --- |
| 最近點 | 固定種子 3301，16,000 組，0 差異，包含近乎平行、重合中心 |
| GodotPhysics3D 對戰 | 種子 1–40 和 72 組發射共 112 場，battle 和 check 行逐字一致，全部 finite=true |
| GodotPhysics3D 套件 | 兩版均 97/103 通過，test_summary.csv 位元相同。B2-03 和 B3-01 仍有第 8.2 節的 4/1122 項超差，未增加 |
| Jolt 套件 | 兩版均 103/103 通過，0/1122 項超差 |
| 回退 | 使用 M3.2 擴充預設執行種子 1，結果與參考版一致 |

Jolt 的 B1-C01 使用引擎碰撞形狀，未呼叫雙體求解器。倒地時間從 0.213958 到 0.209792 秒，穩定時間從 0.212917 到 0.208750 秒。差異在容差內，原因未確定。其餘 102 案摘要一致。

### 9.2 重跑與限制

使用 Windows x64 Godot 4.4 以上的 console 執行檔，先匯入 m03b。以下指令從儲存庫根目錄執行。

```sh
godot --headless --path m03b --script res://scripts/tests/top_compare.gd
python native/verify_m32.py godot
```

沿用 M3.2 的嚴格比對腳本，會列出所有基準超差或摘要差異並傳回非零。Linux 使用 GCC 測試用動態庫。Windows x64 DLL 以 LLVM-MinGW 20261215 UCRT 和 godot-cpp godot-4.3-stable 交叉編譯，停用浮點收縮及 fast-math。已檢查 PE 匯出 spin_native_init 和相依項，尚未在 Windows 實機載入測試。SHA-256 為 `258d23b75657a3936d03d89dcfeb472440370540f32a6ea1e973e7468f36f3f3`。

## M3.4 效能量測

[效能量測報告](M3_RESULTS.md) 收錄 960 Hz 配對測試、影格超時率與重跑步驟。Windows 實機驗證仍待完成。
