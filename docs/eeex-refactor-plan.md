# 永恒原力 EEex 化改造方案

> 目标：把"靠全局/观察者脚本轮询"的机制搬进 Lua，让 BCS 侧只剩薄入口。
> 本文是方案 + 进度台帐；分组的逐块审计见同目录 `observer-bird-audit.md`，踩坑细节见 `weidu-eeex-pitfalls.md`。
> 基线：**v5.1**（2026-12-16，EEex 硬依赖）。旧基线 v5.0（`6075a08`）与 v4.5 的数字保留在 §9 变更记录里做对照。
> **v5.1 收口（2026-12-16）**：本版先做到这里。剩余 38 段观察者脚本（阶段 2 / 6b / 7）与减负顺位 ②–⑤ 不在 5.1 范围内，留待后续版本。

## 1 为什么改

`lib/script.tpa` 把 `observer.baf` 拼好后 `EXTEND_BOTTOM` 进 `c4efOBV1..6` 六份脚本（六份内容完全一样）。每份原本装 ~316 个 IF 块，主要开销来自"每 tick 把所有条件重算一遍"，其中大量是幂等校正（"如果少发了就补发"）和状态机推进（"等级/侵蚀/声望到线了就转职"）。

改成 EEex 后，判定集中在一处 Lua，BCS 只保留触发入口，条件重算从"每块一组触发器"变成"一次函数调用"。

## 2 已定的约束（用户拍板）

1. **关键形态/等级由 CLAB 写 local**，Lua 读 local 决定行为；混合形态（部分脚本、部分 Lua）可接受。
2. **1 秒一次的轻量去重可接受**（用于幂等校正，不做重逻辑）。
3. Lua 必须同时跑 **Lua 5.2.4 与 LuaJIT 2.1**，两边输出逐字节一致（`tools/test_c4ef.lua` 177 条断言）。
4. **v5.0 起硬依赖 EEex**：`c4EternalForce.tp2` 有 `REQUIRE_PREDICATE FILE_EXISTS_IN_GAME ~M___EEex.lua~ @-20000`，
   `lib/_always.tph` 的 `c4ef_eeex` 由该判定给出。`c4ef_lua_sabre=0` 的回落分支已不可达（剑式菜单与 HLA 对账的脚本块已删），
   要回落只能用 4.5 版。

## 3 现有架构

| 文件 | 作用 |
|---|---|
| `lib/script.tpa` | 拼装观察者脚本；EEex 分支装 `lua/M_C4EF.lua` + 生成 `lua/C4EFStr.lua`（提示文本 strref 表） |
| `lib/sabre_checks.tph` | 生成宗派标识法术 `c4efId1..6`（各挂 402 `C4EFSYNC` + `C4EFJJ`）与巡检入口 `c4efSabF` |
| `lua/M_C4EF.lua` | 光剑同步（`C4EF_SyncSprite`）、剑式菜单对账（`C4EF_SyncStyleMenu`）、HLA 对账（`C4EF_SyncHLA`） |
| `baf/sabre_fixup.baf` | 单份全局脚本：每槽 1 秒一次，只负责叫 Lua 看一眼（3 块） |
| `lib/sabre_checks.tph` / `lib/skills_HLA.tph` | 9 个 HLA 的 `AP_C4EF*W` 拾取包装（177 登记 + 171 发放） |
| `baf/*.baf` | 其余观察者逻辑源文件 |
| `baf/kit_upgrade.baf`、`baf/alignment_change.baf` | 转职/堕落/救赎状态机（10 处 `AddKit`） |

## 4 进度台帐（按机制）

块数按源文件顶格 `IF` 计数 + `script.tpa` 里的循环次数得出，与 `c4efOBV1.bcs` 反编译段数一致（2026-12-09 为 **41 段/只**，6 只合计 246）。

| 机制 | 源文件 | 每份块数 | 状态 | 迁移方式 |
|---|---|---|---|---|
| 光剑给/收 | `sabre_check.baf`（160）→ `sabre_fixup.baf`（3） | **3**（原 160） | ✅ 已完成 | 402 + `AddLoadedListener` + 1 秒巡检入口 |
| 剑式菜单发放 | `styles_switch_skill.baf` 前 8 块 | **0**（原 8） | ✅ 已完成 | CLAB `ABILITY7`（3/6/9/12/15 级列）+ `c4efId*` 的 402 `C4EFJJ`；菜单是**一日一次**的先天能力，用完由每秒巡检按 `HaveSpellRES` 重发（见 §9 的 12-13 末条） |
| HLA 学习补发 | `skills_HLA_1/2.baf` | **0**（原 19） | ✅ 已完成 | `AP_C4EF*W` 拾取包装 + `C4EF_SyncHLA`（读档 / 换宗派 / **每秒 `c4efSabF` 巡检**）；601/603/701 是 `AP_` 标记（当场施放、不进法术书），只把误入书里的副本用 `172` 收掉 |
| 七型持续与还原 | `styles_form7_last/end/fallback.baf`（已删） | **0**（原 60） | ✅ 已完成 | Lua 单写者：入口 `402 → C4EFJS0`、堕落 `402 → C4EFJS1`、读档 + 每秒 `c4efSabF` 巡检 `C4EF_SyncForm7`；`Form7Start` 用 `Infinity_GetGameTicks`（运行时按 `Maximum Frame Rate` 取 30 × fps，见 §9 的 12-10 / 12-11 条目），时长 12–60 s + 120 s 硬上限 |
| 侵蚀状态↔图标 | `erosion_icon_1/2.baf` | **0**（原 31） | ✅ 已完成 | 技能挂 `402 → C4EFER*`（每次施法 ±n 一次），Lua 写 local + 施放 `c4efEI<档位>`（5 档）；每次变化再用 `SayErosion` 把「名字 + 增量 + 当前值」打到消息栏；读档清旧递增泵并 clamp |
| 转职推进 + 堕落/救赎 | `kit_upgrade.baf` + `alignment_change.baf` | 14 | 未搬 | 状态机（无升级/声望事件 → 需调度器） |
| 双剑 C/D 冲突提示 | `sabre_check_both.baf` | 8 | 未搬 | 并进 `C4EF_SABRES` 同源校正 |
| 护甲补发 | `armor_check.baf` | 5 | 未搬 | 幂等校正（无装备事件 → 需调度器） |
| 剑式 4/5/西斯2 开关 | `styles_abilities.baf` | 5 | 未搬 | `See()` 求值 + 调度器 |
| 西斯帽子补发 | `styles_switch_skill.baf` 末 2 块 | 2 | 未搬 | 幂等校正 |
| 观察者自身维护 | `_Exists_Timer` | 2 | 随鸟一起删 | — |
| 专攻选择弹窗 | `choose_prof.baf` | 1 | 未搬（有意保留） | 弹窗失败后每 6 秒重试，是自愈兜底 |
| 遇敌计时 | `see_enemy.baf` | 1 | 保留 | 单块廉价 |
| **合计** | | **41 / 份 × 6 份 = 246 块实例** | 已搬 275（原 316 的 87%） | |

## 5 三种迁移模式

| 模式 | 用途 | 现状 |
|---|---|---|
| **A. 事件驱动**：`opcode 402` 回调 | 状态刚变化（转职、学技能、换专攻、换剑式菜单、侵蚀度增减）时立刻同步 | 已用于光剑、剑式菜单、HLA、侵蚀度；`c4efId1..6`、`c4efPF[1-3]0`、`c4ef50[4-6]`、`c4efSabF`、`erosion_value` 里的 27 个技能都挂了 402 |
| **B. 加载时一次**：`EEex_Sprite_AddLoadedListener` | 换图/读档补正；对场上每个生物都会回调，不匹配必须静默返回 | 已用于光剑 → 剑式菜单 → HLA → 侵蚀度（清旧递增泵 + 图标重建） |
| **C. 周期决策** | 没有事件可挂的"状态机推进/装备/战斗" | **未定**：EEex 缺装备变化、角色升级、战斗开始结束三类事件；候选 `EEex_Opcode_AddListsResolvedListener`（频率与暂停行为未实测）或 `.menu` 每帧 tick |

## 6 分阶段计划

| 阶段 | 内容 | 块数变化 | 状态 |
|---|---|---|---|
| 1 | 光剑给/收 → Lua | −157（160→3） | ✅ |
| 2 | `sabre_check_both` + `armor_check` + 帽子：并入 `M_C4EF.lua` | −15 | 待做（需调度器或事件；5.1 不含） |
| 3 | `skills_HLA` → AP_ 包装 + 读档/换宗派对账 | −19 | ✅ |
| 4 | `styles` 前半（菜单发放）→ CLAB + 402 | −8 | ✅ |
| 5 | 七型：入场去重 60→9 | −45 | ✅ |
| 6a | 侵蚀图标 → 402 记账（Lua 单写者）+ 删 31 块轮询 | −31（31→0） | ✅ |
| 6b | `styles_abilities` + `kit_upgrade` + `alignment_change` | −19 | 待做（前提：先选定调度器；5.1 不含） |
| 6c | 七型状态机整体搬 Lua（9 启动 + 6 还原 + 1 兜底） | −16（57→41） | ✅ |
| 7 | 收尾：删 `create_observer`、`baldur.*.bcs` 生成块、`c4efOBV*`（`C4EF_DEBUG=false` 已于 2026-12-16 关闭） | −剩余 | 待做（5.1 不含） |

## 7 每阶段的完成判据

1. 从 `script.tpa` 的拼装清单里删掉对应源文件，观察者块数确实下降（安装后反编译 `c4efOBV1.bcs` 数段）。
2. 安装产物核对：`override` 里新 resref 齐全，DEBUG 无 `ERROR`/`Stopping`，`ni validate` 全 ok。
3. `tools/test_c4ef.lua` 桩测扩展通过，Lua 5.2.4 与 LuaJIT 输出一致。
4. 游戏内实测对应行为（发剑/转职/学技能/侵蚀图标/七型）。

## 8 待确认 / 未决

- **调度器选型（5.1 留待后续）**：候选收窄为 `EEex_Opcode_AddListsResolvedListener` 与 `EEex_AIBase_AddScriptingObjectUpdatedListener`，
  两者的触发频率（含暂停时是否停）都未实测；不实测就没法动剩余 38 段待迁块（41 段/只里有 3 段是 `sabre_fixup` 薄入口；侵蚀与七型已搬走）。
  `.menu` tick 已排除——它是 UI 渲染路径驱动的，只在菜单在栈上且活动界面匹配时求值，不能当后台调度器（见 `observer-bird-audit.md` §10.1）。
- **减负顺位（2026-12-16 评估）**：38 段里没有 `PartyHasItem`（物品类只有只查装备槽的 `HasItemEquiped*`）；
  每 tick 最重的是 3 次 `See(NearestEnemyOf())`，`AddKit` 重但低频；真正的背包扫描在 Lua 每秒巡检
  （`NeedRepair` / `StripStray` 每人每秒最多 34 次 `HasItem`，6 人约 204 次/秒；顺位 ① 已于 2026-12-16 实装，
  稳态 Jedi ≤2 次/人、非 Jedi 0 次/人，6 人 ~12 次/秒，见 §9）。完整评估与顺位见 `observer-bird-audit.md` §11。
- **侵蚀度已改成 Lua 单写者**：技能只挂一条 `402`（`timing=0`），值每次施法只变一次；老档里的永久 `177 → 309` 递增泵在读档时用 `321` 按 res 清掉，>29 的值 clamp 到 29。剩余风险只有「新技能忘了登记进 `erosion_value`」和「402 回调本身不可用」，两者都能在安装产物里查（`ni info` 看 402 的 resource）。
- **内容侧残留（用户暂缓）**：`58→112` 带物品移除的解除、`319` 宗派物品可用性限制、七型禁切换。
- **存档兼容**：换机制时顺手改变量名（`c4EF_CurKit`→`c4EF_CurrentKit` 就是这么做的），让旧存档里的持久效果失效。

## 9 变更记录

- 2026-11-30 建文档。阶段 1（光剑）完成并推送；其余按 §6 顺序推进。
- 2026-12-01 七型入场块去重（54→9）：等级循环从剑式循环里拆出来。块数 154 → 114。
- 2026-12-08 **v5.0**，EEex 硬依赖：
  - 剑式菜单发放 8 块 → CLAB `ABILITY7` + `c4efId*` 的 402 `C4EFJJ`（新增 `C4EF_SyncStyleMenu`）。
  - HLA 19 块 → `AP_C4EF*W` 拾取包装（修爆发升级后 604/605 被 `AddKit` 抹掉）+ `C4EF_SyncHLA`（读档/换宗派）。
  - 光剑同步重写：`KitOf` 改用 `EEex_Trigger_EvalConditionalStringAsAIBase` 探 kit（老档 `c4EF_CurrentKit` 缺失不再误判）；
    巡检计时器改 per-slot `c4EF_SabChk%PN%`，`ReallyForceSpellRES`→`ApplySpellRES`；提示文本改 `C4EFStr.lua`。
  - 观察者块数 114 → 87（HLA 19 + 剑式学习 8 迁走）。
- 2026-12-08 七型收尾（本文件更新时同批）：
  - 永久 177 去累积：进入七型 / 七型标记 / 还原 / 切换子法术 / 西斯堕落五处，追加新 177 前先 `321`（`parameter2=0` 任意 timing、
    `insert_point=0` 排第一）清掉同 resref 的旧 177；旧档残留会在下一次对应法术执行时被清掉。
  - 新增兜底块 `baf/styles_form7_fallback.baf`：戴着七型帽、计时器已过期、但 `c4EF_Jedi_Style ∉ 1..6` 时退回一型
    （六条还原块按上一个剑式匹配，变量是 0 时一条都命中不了 → 七型永久）。块数 87 → 88。
- 2026-12-09 侵蚀度 → Lua（块数 88 → 57）：
  - 根因：技能挂的是永久 `177 → 309 Increment`，op177 每 tick 重解码 EFF → 侵蚀值一路冲过 29；
    图标块只认精确 1..29（且 `erosion_icon_1` 第 2 块把「=0」写成了 `<0`），所以头像上永远看不到图标。
  - 改法：`erosion_value` 的 27 个技能各挂一条 `402 → C4EFER1..5 / C4EFERM`（`timing=0`，只触发一次），
    Lua `ErosionAdd` 写 `c4EF_Erosion_Stat`（0..30）并施放 `c4efEI%d` 换图标；七型入场 `+5` 同样改 402。
  - `c4efES0` 保留为「归零」法术，内容换成 `402 → C4EFER0`，`alignment_change.baf` 的 6 处调用点不用改。
  - 读档 `C4EF_SyncErosion`：用 `321` 清掉老档身上遗留的 7 个递增泵 EFF，>29 的值 clamp 到 29；
    西斯侧不记这个数（与旧脚本「见到非 0 就归零」一致）。
  - 删除 `baf/erosion_icon_1/2.baf` 与 `script.tpa` 里的 29×追加；`c4efES1..5 / ES-1` 的 EFF 不再生成。
  - `tools/test_c4ef.lua` 扩到 96 条断言（两运行时 0 failure）。尚未进游戏实测。
- 2026-12-09 剑式/光剑机制核对（**未改代码**）：见 `docs/saber-style-mechanics.md`。
  - 七型剑式是头盔槽的 `c4efJj1..7.itm`，与武器无关；光剑专属只有持剑专攻（prof 1/2/3）与 HLA 精通（11/12/13）。
  - 「普通剑视为光剑」的推荐路径已写出（`c4efFW*` + 402），唯一硬前提是 `248/272` 在 creature 上可用，**尚未实测**。
  - 顺带记录：`c4efJW/SW4*`（JediB/SithA 精通系列）仍挂基础 PF，真正精通 PF 在 `W3*`。
- 2026-12-09 七型状态机 → Lua（块数 57 → 41）：
  - 根因（秒没）：`c4EF_Jedi_Style_Form7` 的「复位成 0」是永久 `177→187`，要等 effect tick 才写；
    而帽子（`143`）与 `Jedi_Style` 是立刻生效的。旧档留下的 `Form7=1` 或脏标记在点七型的那一瞬还没归零，
    还原块就先命中 → 看起来「点完立刻退回原剑式」。手动切走也被七型帽的 `206` 挡住，所以触发源基本是旧档/跨版本。
  - 改法：删 9 个启动块 + 6 个还原块 + 1 个兜底，状态改由 Lua 单写者维护：
    入口 `c4efJj7-` 挂 `402 → C4EFJS0`（清旧 `177` 写入者、`Form7=1`、`Form7Start=Infinity_GetGameTicks()`），
    读档 `C4EF_SyncForm7(sp, true)`（清旧写入者 + 对账），运行中借 `c4efSabF` 的每秒 402 走 `C4EF_SyncForm7(sp)`；
    堕落 `c4efSj[12]-` 的 `177` 改 `402 → C4EFJS1`（归零）。
  - 时长 = `6 + 6*档位`（18–19 级 12 秒 … 34 级以上 60 秒）+ 120 秒硬上限；`Infinity_GetGameTicks` 走的是「30 × 帧率」的游戏时钟、暂停冻结（单位口径见下面两条修正，**以 2026-12-10 那条为准**）。
    没有起始时刻（老档/异常）一律按到期还原；上一型 `Jedi_Style ∉ 1..6` 时退回一型（沿用原 fallback 语义）。
  - 删除 `baf/styles_form7_last/end/fallback.baf`、`c4efJj7Y.spl` 与两个标记 EFF；`script.tpa` 的 16 次追加去掉。
  - 已装产物核对：`c4efOBV1.bcs` **41 段**、无任何 `c4efJj7`/`Form7` 引用；`c4efJj7-` = 321(Y)+321(Z)+402 JS0+402 ER5+143；
    `c4efJj71..76` 不再含 321(Y/Z) 与 177(Z)；`ni validate --strict` 9 支全 ok。
  - `tools/test_c4ef.lua` 新增七型一节（武装/12 秒与 60 秒到期/切走只清标记/入口与堕落 402/读档清写入者），两运行时 0 failure。**尚未进游戏实测。**
- 2026-12-09 七型计时单位修正：`FORM7_TPS` 从 30 改为 **1000**。（⚠️ **已被 2026-12-10 那条取代**：1000 只在 30 fps 下近似成立，60 fps 下会短一半。留在这里作为历史记录，别名别再照抄。）
  - 当时的判断：`Infinity_GetGameTicks()` 实测像**毫秒**（gsCombatStats 2026-12-05 游戏内校准：3 秒墙钟涨 2460–2940），
    EEex 文档写的 `m_gameTime × TIMER_UPDATES_PER_SECOND(30)` 与实际不符。按 30 算阈值小 33 倍，
    12 秒的七型约 0.36 秒就被判到期（又会表现成「秒回」）。
  - 同步：`tools/test_c4ef.lua` 的时钟桩改为按毫秒推进；断言数与两运行时结果不变（125 条 / 0 failure）。**仍需进游戏确认一次实际时长。**
- **2026-12-10 时钟单位定案（以本条为准）：`Infinity_GetGameTicks()` 的 ticks/秒 = 30 × 帧率。**
  - 真因：返回值的定义是 `2 × TIMER_UPDATES_PER_SECOND × m_gameTime`——`m_gameTime` 固定 15 Hz，
    `TIMER_UPDATES_PER_SECOND` 跟「Maximum Frame Rate」走 → **30 fps = 900、60 fps = 1800**。
    它不是固定毫秒；2026-12-05 量到的「毫秒级」只是 30 fps 的 900 落在噪声里（低帧率下按 1000 算已经多报 11%）。
  - 证据：gsCombatStats 用户把游戏刷新率改成 60 后，统计出的 DPR 只剩实际的一半（时长算长 1.8 倍）；
    该 mod 0.26.0 先把比例改成「读 `Maximum Frame Rate` → 30 × fps」（正确），但同时加的
    「SDL 毫秒实测校准」是错的：`Infinity_GetClockTicks()` 量的是**真实秒**，而游戏时钟在 60 fps 下
    比真实时间快一倍（`m_gameTime` 每秒涨 帧率/2），真实 ticks/s ≈ **帧率²**（30 → 900、60 → 3600）——
    校准把 1800 抬成 3600、日志写成「帧率≈120」，0.90.4 把校准整段删掉、比例只认配置值。
  - 对七型的含义：`FORM7_TPS = 1000` 在 30 fps 下偏长 11%（12 秒 ≈ 13.3 秒），
    在 60 fps 下只有 **0.55 倍**（12 秒 ≈ 6.7 秒，60 秒 ≈ 33 秒）——表现是「七型提前消失」，
    不是秒回，所以不会像 12-09 那次那么显眼。**用户当前是 60 fps，这条是实打实生效的偏差，待修。**
  - 正确写法（照 gsCombatStats 0.26.0 的定比例部分）：别写死常量。启动时读 `Maximum Frame Rate` 定
    `TICKS_PER_SEC = 30 × fps`，手写 `TICK_SCALE` 可覆盖；所有时长阈值（七型时长、120 秒硬上限、巡检间隔）
    从这一个常量派生。**不要拿 `Infinity_GetClockTicks()` 反推比例**（真实秒 ≠ 游戏秒，见上条）。
    换 30↔60 fps 后必须重测一次时长。
- 2026-12-11 七型计时按帧率取比例（落实 12-10 定案，代码已改）：
  - `M_C4EF.lua` 删掉写死的 `FORM7_TPS`，改 `Form7Tps()`：读 `Program Options / Maximum Frame Rate` → `30 × fps`，
    读不到按 30 fps（900）；`c4EF_Form7Start` 的注释从「毫秒」改成「ticks（30 × 帧率）」。
    比对仍是 `(now - start) >= 时长(秒) × ticks/秒`，所以 30 fps 与 60 fps 下都是 12–60 秒游戏时间。
  - `tools/test_c4ef.lua` 的时钟桩改成按 `30 × fps` 推进，并新增 60 fps 用例（11 秒不到期 / 12 秒到期还原二型）——
    若仍写死 1000，这条会在 11 秒前就还原、用例失败。断言 125 → **127 条**，两运行时 0 failure、输出一致。
  - 仍待进游戏确认：60 fps 下七型的实际持续时间与 120 秒硬上限。
- 2026-12-13 修「不发武器」：`KitOf` 的 `Kit()` 参数用了显示名 `JediA`，不是 KIT.IDS 符号。
  - 根因：`ADD_KIT ~c4JediA~` 在 KIT.IDS 里写的是 `c4JediA`，`Kit()` 只认这个符号；`Kit(Myself,JediA)`
    连 ni 编译都过不了（`[JediA] not found in KIT.IDS`）。触发器求值失败 → `KitOf` 恒返回 nil →
    `C4EF_SyncSprite` 把所有队伍成员当「不是光剑宗派」→ `StripStray` 收剑、且永远不发。
    该写法是 v5.0（`6075a08`）改用 EEex 触发器求值时引入的，v4.x 的 BCS 一直写的是 `c4JediA`。
  - 改法：`C4EF_KITS` 改成 `{ 显示名, IDS 符号 }` 两列（`c4JediA…`），`KitOf` 拼串用第二列、返回显示名，
    下游 `C4EF_SABRES` / `IsJediKit` / `StyleMenuFor` / `MsgSet` 的判断不受影响。
  - 连带影响（同一个 nil，v5.0 里所有按宗派分派的分支都是死的）：光剑给/补、剑式菜单对账、
    HLA 登记与补发（`C4EF_SyncHLA`，含 706 光环；所以「原力武装」这类高阶技能掉了不会补回）、
    侵蚀度增减（`ErosionAdd`）与读档 clamp（`C4EF_SyncErosion` 会把绝地的侵蚀值当非侵蚀宗派清 0）、
    七型武装与还原（`C4EFJS0` / `C4EF_SyncForm7`）——七型会变成戴上就永不还原。
    HLA 的安装产物本身没问题：`AP_C4EF<n>W` = 177（`C4EF<n>Y.EFF` 写 `c4EF_Learned_<n>`）+ 171 真能力，
    `c4ef<n>Z` 只补 171，变量名与 Lua 的 `c4EF_Learned_<n>` 一致。
  - `tools/test_c4ef.lua` 的桩改成按 KIT.IDS 符号查表、未知符号直接 `error`（原先 `kit == sp.kit` 会替真实环境兜住），
    并加一条「第二列是 IDS 符号」断言。断言 127 → **128 条**，两运行时 0 failure、输出一致；
    用旧版 `M_C4EF.lua` 跑这份桩会挂掉 70 余条，可当回归探针。
  - 仍待进游戏确认：装好后光剑能发、能补、换宗派能换。
- 2026-12-13 修「一次性升很多级后高阶技能丢失」（用户实测：原力武装 604 / 原力英勇 605 消失，
  读档才回来；并行触发过原力光明 601 / 原力启迪 603）：
  - `AddKit` 按 IESDP 会「移除上一宗派的全部能力」，而爆发升级会连着触发 B→C（601）、C→D（603）
    两次转职，抹得最狠。
  - 补发只挂在两处：读档、`c4efId*` 的 `402 → C4EFJJ`。`kit_upgrade.baf` 里是
    `ActionOverride(Player, AddKit(...))` 紧跟 `ReallyForceSpellRES("c4efIdN", Player)`——
    后者是鸟当场执行的，前者进玩家的动作队列，**402 可能比 AddKit 先跑到**（看到旧宗派就什么都不补），
    错过这次后每秒 `c4efSabF` 只跑 `SyncSprite` + `SyncForm7`，不含 HLA，于是要等下次读档。
  - 改法：`C4EFSYNC`（每秒 `c4efSabF` 的 402）里加 `C4EF_SyncHLA`，让 HLA 对账自愈。
  - `tools/test_c4ef.lua` 新增：每秒巡检补 604/605、都在时不动、错宗派不抢跑。
    断言 128 → **135 条**，两运行时 0 failure、输出一致。
  - 仍未进游戏实测。侵蚀度同批未变（用户尚未专门测试；链路已核对：27 个技能都带 `C4EFER*` 402）。
- **2026-12-13（同日，纠正上一条的两处判断）** 装好实测后：604/605 回来了，但特技栏多出
  「原力光明 / 原力启迪」，而且切换剑式用一次就没了。
  - **601/603/701 不是「被 AddKit 抹掉的法术」**：HLA 表里它们是 `AP_` 前缀 = 强化时
    **当场把法术施放在角色身上**（`AP_` 与 `GA_` 的区别见 IESDP 的 kit ability 表说明，
    `GA_` 才是发到书里）；效果是永久 187 写在 local 上，法术本身从不进法术书 —— 它们没有
    可用的主动效果，只是转职解锁标记。上一条用 `171` 补书，等于给特技栏塞了两个点了没反应的按钮。
    改法：删掉 601/603/701 的 `171` 补发；已经误入书里的副本用 `172`（一次性，`durationType=0`）
    收掉。标记 local 本来就在身上（永久效果，`AddKit` 清不掉），不需要重放。
  - **切换剑式菜单是「一日一次」的先天能力**：点开选择菜单就用完，按钮从特技栏消失，但法术仍在书里。
    v4.4 脚本块用的是 `!HaveSpellRES(...)`（已记忆**且可用**），v5.0 迁移时写成了
    `HaveKnownSpellRES`（只要书里有就算）→ 用完永远判成「还在」，于是切一次就再也不发。
  - 改法：`C4EF_SyncStyleMenu` 的补发判据改成 `HaveSpellRES`；`C4EFSYNC`（每秒 `c4efSabF`）
    再加一次剑式菜单对账，用完 1 秒内自动重发（`c4efJj<n>R` = 172 清 7 个 + 171 只发第 n 型）。
  - `tools/test_c4ef.lua`：「书里有但已用完 → 重发」「还能点就不动」「七型菜单可用不动」
    「每秒巡检补菜单」「误入书里的 601/603 用 172 收掉」「标记不再 171」。
    断言 135 → **140 条**，两运行时 0 failure、输出一致。
  - 已部署 `override\M_C4EF.lua` 与游戏目录 `c4EternalForce\lua\M_C4EF.lua`（`fc` 一致）。仍未进游戏实测。
- 2026-12-14 两处显示问题（用户实测：剑式菜单顺序乱；侵蚀度数字对但头像没图标）：
  - **菜单顺序**：`opcode 214`（Select Spell）按**法术名称文本**排序，不是按 2DA 行序。中文数字的
    码位是 一(4E00) 七(4E03) 三(4E09) 二(4E8C) 五(4E94) 六(516D) 四(56DB) → 实际显示 1,7,3,2,5,6,4。
    2DA 行序（`c4efJj1..7.2da`）和 name strref（108355…108379 递增）本来就是对的，改不动排序。
    改法：`styles.tra` 的 @2011..@2017 名称前加 ASCII 序号（`1 一型剑式`…），0x31–0x37 递增。
  - **侵蚀图标不显示**：① `c4efEI*` 里 29 条 `240`（摘图标）写成了 `timing=9` 永久效果，会作为永久效果
    留在身上、和 `142` 抢同一个 id；② `c4efIcon.bam` 是 13×13、中心 (0,13)，而本工作区能正常显示的
    头像图标（Hunyuan_Monk 的 `c4mkbd1d`）是 32×32、中心 (16,16)。
    改法：`240` 改 `timing=0`，克隆生成 `142` 时显式 `timing=9`；`c4efIcon.bam` 重做成 32×32、
    center=(16,16)（原 13×13 图案最近邻放大 2 倍居中）。已直接替换 override 里的 BAM 并把已装的
    `c4efEI0..29.spl` 的 `240` 就地改成 timing 0（870 条），不重装也能测；重装则走修好的 `protrait_icon.tpa`。
  - 仍未进游戏实测。
- 2026-12-14（同日，图标终于显示）**`142` 的 id 是按 `statdesc.2da` 行位查的**：
  - 本机 `statdesc.2da` 被别的 mod 在 204..214 插了一批行、后面又追加了 204..206，行位比 id 多 11；
    我们追加的行标签写 207..235、实际落在第 218..246 行，`142=207` 指到的不是我们那行 → 永远不显示
    （诊断时换原版 id 55 能显示，因为 55 的行位正好对得上）。
  - 改法：`cd_new_portrait_icon` 的 id 从「最后一行 id+1」改成 **当前行数**（id == 行号）；
    已装产物手工把标签改成 218..246 并同步 30 个 `c4efEI*.spl`；`protrait_icon` 末尾加自检
    `PRINT ~[c4efIcon] statdesc 第 N 行 -> id M~`（不等则 `WARN`）。
  - **顺序无关性**：id 是安装那一刻按实际行数算的，`statdesc` 行标签 / `240` / `142` 三处同源，
    前面装多少 mod、插多少行都会重算。唯一会坏的情况是「我们装完之后又有人往我们前面插行」
    （追加不受影响），所以建议永恒原力排在安装顺序最后；插过 mod 之后重装一次即可。
- 2026-12-14（同日，图标改 5 档 + 消息栏报数）用户问「一下子占 29 行是不是太脆弱、前面的 mod 多了会不会不够」：
  - **先纠正前提**：IESDP 没有「statdesc 最多 255 个 id」这一条；255 是 `STATES.BAM` 的 sequence 范围
    （EE 里 `0–190` 从 sequence `65–255` 取，再往上必须自己加 `statdesc` 行）。EEex 里三处存储都是 int
    （`CPortraitIcon{int icon; int frame; CVidCell bam}`、精灵的 `m_nPortraitIcons`/`m_pPortraitIcons`、
    效果 `param2`），看不出字节截断——但 >255 没实测，不替引擎担保。
  - **但 29 行确实过分**：`statdesc.2da` 是所有 mod 共享的表，本机装完别的东西已经到第 217 行，
    再加 29 行就到 246，后面的 mod 只剩个位数位子。而且 `142` 的 id 按**行号**取图，
    离表尾越近越容易被「往前面插行」的 mod 弄歪。
  - 改法：**图标只做 5 档**（1-5 / 6-10 / 11-15 / 16-20 / 21+，0 = 不显示），
    精确值改由 `SayErosion` 在每次变化时打到消息栏：「名字：侵蚀度上升 2（当前 7）」。
    `tools/make_c4ef_icon.py` 生成 5 帧 32×32 的计量表 BAM（亮起几条 = 第几档，颜色黄→橙→红→深红→紫红），
    `protrait_icon.tpa` 只追加 5 行，末尾自检的基准行改成 `COUNT_2DA_ROWS - 5`。
  - 播报走原版消息通道 `CMessageDisplayText`（`m_name`/`m_text` 是 **CString**，能放运行时拼的
    数字，名字还带角色配色），构造写法抄 `bg-eeex-buffbot` 的 `BfBotCor.lua`：
    `EEex_RunWithStackManager` 造 CString、`msg:Construct(sprite.m_sName, csText, nameColor, 0xBED7D7, -1, id, id)`、
    `m_overHead = 0` 后 `m_cMessageHandler:AddMessage`。整段包在 `pcall` 里，EEex 版本不带这些函数
    （或构造失败）就退回 `Infinity_DisplayString` 拼「名字：正文」。
    不用 `EEex_Sprite_DisplayTextRef`：那个走 `CMessageDisplayTextRef`，`m_text` 是 strref。
  - 值没变就不播报（0 再 -1、30 再 +5），否则会出现「侵蚀度上升 0」。
  - 顺手去掉 `c4efEI*` 里那条 `177 → c4efEIn.eff → 187`：Lua 施放前已经用
    `EEex_Sprite_SetLocalInt` 写了同一个 `c4EF_Erosion_Icon`，永久 177 只是每 tick 重放一次、
    还随每次施法累积（老档 177 会一直往效果表里堆）。现在 `c4efEI<n>` 只剩「5 条 240 + 1 条 142」。
  - 两处 WeiDU 语法坑（都是这次安装期才炸出来的，详见 `weidu-eeex-pitfalls.md`）：
    `COPY_EXISTING` 块里把 `PRINT`/`WARN` 写成了动作语句 → 后面的 `PATCH_IF` 报
    `Parse error (state 923) at PATCH_IF`，改 `PATCH_PRINT`/`PATCH_WARN`；patch 作用域里
    `~icon%t%~` 不替换变量（`cannot convert icon%t% … to an integer`），改成 `parameter2=icon1..icon5` 字面量。
  - 验证方式改进：在 `.qwen/tmp/pc/` 搭了个最小游戏目录（`chitin.key` + `lang/zh_CN/dialog.tlk` +
    `weidu.conf` + `override/statdesc.2da`），拿 `setup-test.exe` 真装这一段组件——产物是
    statdesc 5 行 `218..222` + `c4efEI0..5.spl`（`240` p2 = 218..222 timing 0，`142` p2 = 218..222 timing 9），
    自检行 `[c4efIcon] statdesc 第 218 行 -> id 218（…占 id 218..222）`，无 `WARN`。
  - `tools/test_c4ef.lua` 第 11 节重写：跨档换图标 / 同档只播报 / 边界不播报 / 第 5 档边界 /
    四连加按档换图标 / 没有消息通道时退回纯文本，断言 140 → **152**，两运行时 0 failure、输出一致。
- 2026-12-16 重操作评估（**未改代码**，详见 `observer-bird-audit.md` §11）：
  - 38 段里 0 处 `PartyHasItem`（它才扫全队背包+容器）；物品类只剩 `HasItemEquiped`（装备槽）与 `HasItemEquipedReal`（武器槽）。
  - 每 AI tick 最重的是 3 次 `See(NearestEnemyOf())`/鸟（`see_enemy` + `styles_abilities` 四/五型开启块）；`AddKit` 10 处重但只在转职瞬间；
    `sabre_check_both` 的 `PauseGame` + `DisplayStringHead` 在半套装备时会每 tick 重放（建议加节流）。
  - 真正密集的背包扫描在 Lua 每秒巡检：`NeedRepair` / `StripStray` 每人每秒最多 34 次 `HasItem`（6 人 ~204 次/秒，含字符串拼装求值）。
  - 减负顺位：① Lua 32 把全表扫 → 平时只查目标剑、全表扫只在 kit/专攻变化或 `NeedSync=1`；② `See(NearestEnemyOf())` 去重/并入 Lua 一次判定；
    ③ `sabre_check_both` 节流；④ `AddKit` 不动；⑤ 其余 O(1) 触发器随整体搬迁获益。
- 2026-12-16 减负顺位 ① 实装（`M_C4EF.lua`，每秒巡检不再扫全表）：
  - `NeedRepair` 稳态只查该有的目标剑（≤2 把 `HasItem`），删掉「循环 32 把找不该带的」；
    `StripStray`（非光剑宗派）仅当 `c4EF_SaberKit ≠ 0` 或 `c4EF_NeedSync = 1` 时扫一次全表，
    扫完（无论有没有剑）把 `SaberKit` / `SaberProf` / `NeedSync` 清 0，下一轮直接返回。
  - 安全性依据：`ForceSync` 发剑前本来就用 `C4EF_Strip` 剥掉全部 32 把、只发 `want`，所以
    「错宗派/错专攻的剑」只会出现在宗派或专攻变化（`SaberKit`/`SaberProf` 与现状不符）或 `NeedSync=1`
    的那一刻 —— 那正是 `ForceSync` 扫全表算 `badProf`/`badKit` 并提示的路径。
    转交边界：光剑转交队友后原主人会因目标缺失立刻补发，若不管就会多出一把。现在在 `ForceSync`
    发现目标剑缺失的那一下调 `StripFromOthers`：遍历 `EEex_Sprite_GetInPortrait(0..5)`，把失踪的剑从
    「不该带它的队友」身上用 112+123 收掉（按对方的 `KitOf` + `c4EF_Weapon_Proficiency` 算 targets；
    非光剑宗派 / 别的宗派或专攻都算不该带），再给原主人补剑 → 不会一份变两份，且仍不参与每秒巡检。
    同宗派同专攻的队友本来就该带同一 resref 的剑，不动（与原 `HasItem` 布尔判定一致）。
    新增测试：`StripStray` 扫完把旧状态清零，避免「旧 SaberKit 留着 → 每秒又扫」的回归。
  - 效果：已同步绝地每人每秒 2 次 `HasItem`（原 34），非光剑宗派 0 次（原 32）；6 人约 12 次/秒（原 ~204）。
  - `tools/test_c4ef.lua` 新增第 13 节 8 个场景（稳态 Jedi 2 次 / 稳态非 Jedi 0 次 / 旧 SaberKit 扫一次即清 /
    收 stray / NeedSync 扫一次即清 / 换宗派全表 / 整条巡检两人合计 2 次 / 转交给非光剑宗派队友时回收且不误收同宗派队友）；
    6b/6c 的状态变量改成与现状不符（换专攻后 `SaberProf` 还是旧值、6c 用 `NeedSync=1`）。
    断言 152 → **177**，两运行时 0 failure、输出一致。
- 2026-12-16 **v5.1 收版**：`c4EternalForce.tp2` 的 `VERSION ~v5.1~`、`c4EternalForceVer=510`（版本标记 `c4EternalForce_version_510.mrk`、被动 local 同步），`package_mod.bat` 的 `mod_version=v5.1`；README 头部版本改为 5.1 并在更新历史加 5.1 条目（汇总 v5.0 之后的光剑/Lua 同步、侵蚀度 5 档+消息栏播报、七型状态机与帧率换算、HLA/剑式菜单补发与排序、每次巡检背包查询降本）。
  - `M_C4EF.lua` 的 `C4EF_DEBUG` 置 `false`（发布默认关闭，`[C4EF]` 面包屑不再进控制台/消息栏）。
  - **范围收口**：v5.1 先做到这里 —— 观察者脚本停在 41 段/只（6 只 246；38 段待迁 + 3 段薄入口），阶段 2 / 6b / 7 与 `observer-bird-audit.md` §11 减负顺位 ②–⑤ 留待后续版本；`tools/test_c4ef.lua` 当前 177 条断言、两运行时 0 failure、输出一致。
