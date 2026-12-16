# 观察者鸟审计：用了 EEex 之后，还剩哪些地方真的需要它

> 记录日期：2026-12-08
> 依据：`BG2EE_2.7` 里 v5.0 工作区当前安装产物（`c4efOBV1.bcs` 反编译后 **114 段**），
> 逐块按关键词归组；EEex API 取自 `eeex-v1.3.1`（与 2.7 环境安装的 EEex 逐字节一致）。

---

## 1. 一句话结论

**功能上没有任何一处必须用鸟。** 剩下的 114 段本质上是「借一个实体，每 AI tick 替某个队员评估触发器」的**调度器**；
EEex 对它的三件功能都有替代品，但 EEex **缺三类事件**（装备变化 / 角色升级 / 战斗开始结束），
所以「去掉鸟」能走多远，取决于愿不愿意给这三类轮询换一个载体。

---

## 2. 鸟现在到底在提供什么

`create_observer`（`lib/_functions.tpa:733`）做三件事：

1. 每个队伍槽造一只 `c4efOBV<n>.cre`（`bird.cre` 改的），用 `CreateCreatureImpassable(...,[1.1],0)` 生成；
2. 往 `baldur.*.bcs` 追加一条「槽里有活人就生成鸟」的块（`EXTEND_BOTTOM_REGEXP`）；
3. 往鸟的 BCS 追加两段 `_Exists_Timer` 维护，再追加整份规则脚本。

鸟提供的能力：

| 能力 | 说明 |
|---|---|
| 每 AI tick 的执行机会 | BCS 每 tick 从上到下扫一遍 |
| 一个「视口」 | `Player%PN%` + `TriggerOverride`，能替任意队员求值 |
| 按槽拆份 | 6 只鸟 = 6 个槽，天然一人一份 |

第一项是真正的瓶颈（也是卡顿和 `baldur.bcs` 冲突的来源）；第二、三项 EEex Lua 里已经是常规写法
（`Kit(Myself,…)`、`HasItem(...,Myself)`、`EEex_Sprite_GetCharacterIndex`）。

---

## 3. 剩余 114 段的归组

> 下表是 **第一批之前** 的状态（114 段）。第一批搬完后是 **87 段**，加上 2026-12-08 的七型兜底块当前 **88 段**，见 §9。

| 组 | 段数 | 靠鸟做什么 | 触发性质 |
|---|---|---|---|
| 侵蚀图标 `c4efEI*`/`c4efES0` | 31 | 把 `c4EF_Erosion_Stat` 映射成头像图标法术 | 纯派生显示 |
| HLA 对账 `c4ef{602..606,702..707}{Y,Z}` | 19 | 「已学标记 ↔ 已知法术」对账 | 状态对账 |
| 七型 `c4efJj7Y`×9 + `c4efJj7{1..6}`×6 | ~~15~~ **0** | 2026-12-09 已搬 `M_C4EF.lua`（`C4EFJS0`/`C4EFJS1`/`C4EF_SyncForm7`，借 `c4efSabF` 的每秒 402 巡检） | 进入事件 + 读档/每秒 |
| 宗派升级 / 堕落救赎 | 14 | 等级、声望、侵蚀阈值 → `AddKit` | 等级/声望/侵蚀变化 |
| 双持冲突 | 8 | 装备状态 + 头顶提示 + `PauseGame` | 装备变化 |
| 剑式学习 `c4efJj{1..7}R`/`c4efJj0R` | 8 | 等级阈值发切换技能 | 等级变化 |
| 剑式 4/5/西斯2 开关 | 5 | `See(NearestEnemyOf())` 开、脱战关 | 战斗状态 |
| 护甲 `c4ef[JS]A*R` | 5 | 没穿本宗护甲就补发 | 装备变化 |
| 光剑巡检 `c4efSabF` | 3 | 每秒叫一次 Lua（真正的逻辑已在 `M_C4EF.lua`） | 定时（1 s） |
| 西斯帽子 `c4efSj1-`/`c4efSj2-` | 2 | 没戴帽子就补发 | 装备变化 |
| 鸟自身维护 `_Exists_Timer` | 2 | 防重复生成 | — |
| 选专攻 | 1 | 一次性弹 `c4EFDia` | 一次性 |
| 见敌计时器 | 1 | 设 `c4EF_EnemyEncountedTimer` | 每 tick |

（合计 114。计数来自把 `c4efOBV1.bcs` 反编译后按块分类的一次性脚本，见 §8。）

---

## 4. 逐组：能不能不用鸟

| 组 | 不用鸟靠什么 | 结论 |
|---|---|---|
| 剑式学习 8 | **CLAB**（安装期发 `AP_*`，完全无运行时） | ✅ 最该先做，比鸟更合适 |
| HLA 对账 19 | 学/退 HLA 的法术挂 402 + 读档时对一次 | ✅ |
| 选专攻 1 | 402 或 `AddLoadedListener` 里判一次 | ✅ |
| 侵蚀图标 31 | 每个改侵蚀度的法术挂 402（**要保证覆盖全**），否则退化成低频轮询 | ⚠️ 取决于覆盖率 |
| 七型 16 | 进入 = 切七型法术挂 402；到期 = Lua 自己记 deadline（时长是我们设的） | ✅ |
| 护甲 / 双持 / 西斯帽子 / 光剑巡检 18 | 低频轮询（EEex 无装备事件） | ✅ 需要调度器 |
| 宗派升级 / 堕落救赎 14 | 低频轮询（EEex 无升级事件） | ✅ 需要调度器 |
| 剑式 4/5/西斯2 开关 5 + 见敌 1 | `EvalConditionalStringAsAIBase("See(NearestEnemyOf())")` + 低频轮询 | ✅ 需要调度器 |
| 鸟自身维护 2 | 随鸟一起删 | ✅ |

---

## 5. EEex 的三类缺口

核对 `eeex-v1.3.1` 的监听器全集（`EEex.md` 里 `*Listener` 的 20 余个）后确认**没有**这些事件：

| 缺口 | 受影响的功能 | 只能怎么办 |
|---|---|---|
| 装备变化 | 护甲、双持、西斯帽子、光剑 | 定期比对装备槽 |
| 角色升级 | 宗派升级（剑式学习已可去 CLAB） | 定期比对等级 |
| 战斗开始 / 结束 | 剑式 4/5/西斯2 开关、见敌计时器 | 定期求值 `See()`（或用现有的 `c4EF_EnemyEncountedTimer` 语义） |

替代「每 tick 执行一次」的三种载体：

| 载体 | 代价 | 现状 |
|---|---|---|
| `EEex_Opcode_AddListsResolvedListener(fn)` | 每个 sprite 每 tick 一次回调；最贴近鸟的语义 | **真实频率、暂停时是否停，未在游戏里验过** |
| `.menu` 的 `enabled` 每帧 tick | 要带一个 `.menu` + 面板生命周期三层（HUD onClose / destroyed / initialized） | **已排除**：UI 驱动，只在菜单在栈上时求值，见 §10.1 |
| 保留鸟 | 实体、挡路、`baldur.bcs`、6 份脚本、每 tick 全扫 | 就是现在这样 |

---

## 6. 去鸟计划（两步）

### 第一批：不需要任何调度器（**已完成 27 段**）

- 剑式学习 8 → **CLAB + 402**（见 §9）
- HLA 对账 19 → **读档时对账（`C4EF_SyncHLA`）**
- 选专攻 1 → **暂时保留**：它是「弹窗失败就每 6 秒重试」的兜底；去掉后如果 `StartDialogOverride` 那次没弹起来，
  玩家会卡在 `prof=0`（没有光剑）且无法自愈。等第二批有调度器再一起走。

做完这批，鸟依然在（因为还有别的组），但脚本已经从 114 段降到 106 段，而且不依赖任何未验证的 EEex 钩子。

### 第二批：把剩余 88 段按「需不需要调度器」再切一刀

| 分类 | 段数 | 内容 |
|---|---|---|
| 可以改成事件驱动 | 31 | 侵蚀图标（前提：所有改侵蚀度的法术都挂 402） |
| 必须定期看一眼 | 41 | 宗派升级/堕落 14、双持 8、剑式开关 5、护甲 5、光剑 3、西斯帽子 2、鸟自身 2、选专攻 1、见敌 1 |

> 2026-12-09 更新：七型那 16 段（9 启动 + 6 还原 + 1 兜底）已整体搬进 `M_C4EF.lua`，
> 状态量 `c4EF_Jedi_Style_Form7` / `c4EF_Form7Start` 只由 Lua 写，`c4efJj7Y.spl` 与两个标记 EFF 不再生成，
> 鸟脚本从 57 段降到 **41 段**。

剩下这 41 段现在的实际构成、以及为什么排除 `.menu` tick，见 §10。

### 全部搬完后一起删的东西

- `lib/_functions.tpa` 的 `create_observer`（含 `[1.1]` 生成）
- `baldur.*.bcs` 的 6 条生成块
- `c4efOBV1..6.cre` / `c4efOBV1..6.bcs`
- `lib/empty.baf`（非 EEex 回退分支专用的占位文件）

顺带消失的问题：鸟实体挡路、缺 `[1.1]` 的地图不生效、`baldur.bcs` 与其它 mod 叠块。

---

## 7. 未验证 / 风险

1. **周期载体的触发频率与暂停行为**（设计稿里的 Q1）。它是剩余 38 段逻辑能否搬走的前提。
   候选两个：`EEex_Opcode_AddListsResolvedListener` 与 `EEex_AIBase_AddScriptingObjectUpdatedListener`，
   `.menu` tick 已排除（见 §10.1）。验法：探针里计数 + 打日志，跑 60 秒比对 `Infinity_GetGameTicks()`。
2. **侵蚀度改动的覆盖率**：402 方案要求所有写 `c4EF_Erosion_Stat` 的法术都挂上；漏一个，图标就会停在那一步。
   现在这些写入点分散在 `skills.tpa` / `alignment_change.baf` / `protrait_icon.tpa` 里。
3. **鸟的「永不死亡」是静态推演**：`_Exists_Timer` 的刷新块排在销毁块之前、条件相同，所以销毁块永远不匹配。
   这一条尚未进游戏确认（只影响"鸟到底跑多久"，不影响上面的归组结论）。

---

## 8. 复现

```powershell
$env:NI_GAME = 'C:\robovoid\tools\ni_test\BG2EE_2.7'
ni decompile c4efOBV1.bcs > obv1.baf
# 按块分类：以 ^IF$ / ^END$ 切块，再按关键词归组
# （一次性脚本放 .qwen/tmp，不进 scripts/）
```

当前基线：`c4efOBV1.bcs` = **41 段**；6 只鸟合计 **246 段**。

历史对照（同一套其它组不动，只换光剑 / 七型 / 第一批三块）：

| 版本 | 段/只 | 构成 |
|---|---|---|
| v4.5（光剑还在脚本里） | **316** | 160 光剑 + 54 冗余七型 + 102 其它 |
| v5.0 光剑搬进 Lua 后 | 159 | 3 光剑触发源 + 54 冗余七型 + 102 其它 |
| 七型去重 + 光剑搬走后 | 114 | 3 + 9 + 102 |
| 第一批之后 | **87** | 3 + 9 + 75（HLA 19 与剑式学习 8 已迁走） |
| 七型兜底块 | 88 | 87 + 1（剑式变量不在 1..6 时退回一型） |
| 侵蚀 31 + 七型 16 搬进 Lua（当前） | **41** | 38 逻辑 + 3 个 1 秒调度入口 |

> 注：光剑那 160 段已经搬进 `M_C4EF.lua`，现在只剩 3 段「每秒叫一次 Lua」的触发源 ——
> 这正是「用鸟当定时器」的典型，调度器换掉后可以和鸟一起消失。

---

## 9. 第一批进展（2026-12-08）

### 9.1 剑式学习 8 段 → CLAB + 402

先确认了 `c4efJj<n>R` 的真实语义：**清空全部 7 个切换菜单 + 只发第 n 型**（`172×7` + `171`）。
菜单法术 `c4efJj<n>0` 是 `214 Select spell` + `c4efJj<n>.2da`，第 n 型的 2DA 里有 n 行（一~n 型），
所以「身上只留最新那一型的菜单」是设计如此，不是 bug。

迁移：

- **CLAB 第 7 行**（`ABILITY7`，原来整行 `****`）在 **3/6/9/12/15 级列**放 `c4efJj2R..c4efJj6R`（JediA / JediB）。
  **1 级那列故意留空**：1 级的菜单由 `c4efId1` 上的 402 给，否则同一次 1 级应用会发两遍。
- **`c4efId1..6` 各加一个 `402 → C4EFJJ`**：`AddKit` 不重放 CLAB，所以换宗派后由 Lua 的
  `C4EF_SyncStyleMenu` 按「宗派 + 等级」补一次（已经是对的那一型就不重复施放；西斯则清空）。
- **读档时也跑一遍**，兼作老档迁移（CLAB 不会回溯补发）。

等级 → 菜单：`<3`→一型、`<6`→二型、`<9`→三型、`<12`→四型、`<15`→五型、`>=15`→六型；JediC/D 直接七型。

### 9.2 HLA 对账 19 段 → 读档时对账

`skills_hla_1/2.baf` 不再追加，改由 `C4EF_SyncHLA` 在 `AddLoadedListener` 里对一次：

- 6xx 只对 JediC/D、7xx 只对 SithB（对应原来的 `match_kit`）
- 学会但没登记 → `c4ef<n>Y`；登记过但法术没了 → `c4ef<n>Z`
- 606 / 707 的「已知法术」是 `c4ef606A` / `c4ef707A`
- 706 自带登记，只处理「登记过但身上没有 AURACLEANSING」

代价（已知）：**本次会话内**刚买的 HLA 要等下一次读档/换图才登记；期间若法术被外力移除，
补发也会等到下次加载。原实现是每 tick 对账。

### 9.3 没搬的

选专攻 1 段保留 —— 它是「弹窗失败就每 6 秒重试」的兜底，见 §6。

### 9.3b EEex 改成硬依赖（2026-12-08）

第一批搬完后，剑式菜单补发与 HLA 对账都只在 `M_C4EF.lua` 里，不装 EEex 会静默降级。
按此前 D1「硬依赖」的定调，tp2 加了：

```
REQUIRE_PREDICATE GAME_IS ~bgee bg2ee eet~ @-10000
REQUIRE_PREDICATE FILE_EXISTS_IN_GAME ~M___EEex.lua~ @-20000
```

`@-20000` 的文案在 `lang/schinese/setup.tra`：「本模组需要先安装 EEex（v1.3.1 或更高），
并且必须用 InfinityLoader.exe 启动游戏。不装 EEex 请使用 4.5 版！」

验证：把 `override/M___EEex.lua` 临时改名后 `--force-install 1` → `SKIPPING: [永恒原力]` + 该文案；
改回后正常安装。**于是 `c4ef_eeex = 0` 的分支从此不可达**（`_always.tph` 里已加注说明）。

后续可清理（本次未动）：`lib/empty.baf`、`baf/skills_hla_1.baf`、`baf/skills_hla_2.baf` 已无引用；
`script.tpa` 里 `c4ef_eeex = 0` 的整段 ELSE 分支也可删。

### 9.3c HLA 改用 AP_ 包装（修「爆发升级后高阶丢失」，2026-12-08）

症状：一次性升多级、点了一堆 HLA 之后，**原力武装（604）/ 原力英勇（605）消失**；一级一级升则正常。

机制（已核）：

- IESDP 274：`AddKit` 会「removes ... **Abilities from any previous kit** are removed.」
- 六个宗派的 LUABBR 都是 `c4efHL` → 共用一张 `LUc4efHL.2da`，所以点过的 HLA 全在「上一宗派的技能」范围内。
- 表里 `AP_` = 拾取时应用一次（601/603/…，不进技能书）；`GA_` = 拾取时加进书（602/604/605/702–705）→ **只有 GA_ 这批会被抹**。
- 升级界面是暂停的：一波点完时人物**还是武士**，tick 对账的门槛是 `Kit(JediC/D)` → 604/605 一次都没登记；紧接着 `AddKit` 抹掉它们，`c4EF_Learned_604` 仍是 0 → 补发条件不成立 → 永久丢失。

修法：

1. 9 个 HLA 各生成包装 `C4EF<skill>W` = `177 → C4EF<skill>Y`（登记）+ `171 → 真能力`（606/707 的真能力是 `606A`/`707A`）。
   包装是空法术，**名字/描述/图标要从原法术抄过来**，否则 HLA 选择界面会变成空白（实测 `c4ef604W` 现在显示「原力武装」+ `C4EF604B.BAM`）；
2. `LUc4efHL.2da` 的 ABILITY 列改成 `AP_C4EF<skill>W` —— **登记与发放都在拾取那一刻原子完成**，不再依赖 tick 或当前宗派；
3. `C4EFJJ`（`c4efId*` 上的 402）顺带调 `C4EF_SyncHLA`，换宗派后立刻补回被抹的能力。

验证：`ni validate override\c4ef*.spl` **223 ok / 0 failed**（+9 个包装）；`LUc4efHL.2da` 第 8/10/11/12/14–17/19 行都是 `AP_C4EF…W`；`c4efOBV1.bcs` 仍 87 段；`tools/test_c4ef.lua` 两套运行时 0 failure（含「换宗派后立刻补回」断言）。

### 9.4 验证

| 项目 | 结果 |
|---|---|
| `tools/test_c4ef.lua` | 两套运行时均 **0 failure**；全套 **73 条断言**（新增第 9/10 组：等级→菜单 6 档与边界、已对不发、西斯清空、HLA 四象限、非队友） |
| `c4efOBV1.bcs` | **114 → 87 段** |
| BCS 里 `c4ef_Learned_` / `c4efJj1R` | 各 **0 次**（脚本已摘干净） |
| `c4JediA/B.2da` ABILITY7 | L3=`c4efJj2R` L6=`c4efJj3R` L9=`c4efJj4R` L12=`c4efJj5R` L15=`c4efJj6R` |
| `c4JediC/D.2da` ABILITY7 | 仍为空（菜单由 `c4efId3/4` 的 402 给） |
| `c4efId1..6` | 各 2 个 402：`C4EFSYNC` + `C4EFJJ` |
| `ni validate override\c4ef*.spl` | 214 ok / 0 warning / 0 failed |

**尚未进游戏实测。**

---

## 10. 剩余 41 段（2026-12-09 复核）

已装 `BG2EE_2.7` 的 `c4efOBV1.bcs` 反编译逐块核对：**41 段/只 × 6 = 246 段实例**，
按来源源文件的 `IF` 数（1+1+2+5+5+8+3+4+10 = 39）+ 鸟自身 2 段，与产物完全对上。

| 源文件 | 段 | 做什么 | 缺什么事件 |
|---|---:|---|---|
| `alignment_change.baf` | 10 | 堕落（绝地→SithA/B）、救赎（Rep>17 起 5 天计时、Rep≤18 重置、到期赎回 JediB/C/D） | 声望 / 计时器 |
| `sabre_check_both.baf` | 8 | C/D 副剑单持 → `DisplayStringHead` + `PauseGame` | 装备变化 |
| `styles_abilities.baf` | 5 | 四/五型 `See(NearestEnemyOf())` 开、脱战 `c4efJj{4,5}Z` / `c4efSj2Z` 关 | 战斗开始 / 结束 |
| `armor_check.baf` | 5 | `c4ef[JS]A*` 护甲不在就补发 R | 装备变化 |
| `kit_upgrade.baf` | 4 | A→B→C→D、SithA→SithB 的 `AddKit` | 等级 / 族变量 |
| `sabre_fixup.baf` | 3 | 每秒 `SabChk` + `ApplySpellRES("c4efSabF")` | **只是调度入口**，逻辑已在 Lua |
| `styles_switch_skill.baf` | 2 | 西斯帽子 `c4efSj1-`/`c4efSj2-` 不在就补发 | 装备变化 |
| `create_observer` 的 `_Exists_Timer` | 2 | 鸟自身防重复生成 / 自毁 | 随鸟一起删 |
| `see_enemy.baf` | 1 | 设 `c4EF_EnemyEncountedTimer` | 每 tick 求值 `See()` |
| `choose_prof.baf` | 1 | 弹 `c4EFDia` 选专攻（有意保留的兜底） | 一次性 |

**其中 38 段还有真逻辑，3 段只是「每 1 秒叫一次 Lua」的定时器。**

### 10.1 载体：排除 `.menu` tick

`.menu` 里的 `enabled "expr"` / `text lua` 由**菜单渲染路径**求值，前提是「菜单在栈上 + 当前活动界面是它所属那一层」。
面板被关、换图、会话销毁、对话/过场（buffbot 的 `_ActionbarVisible()` 就要求 `GetActiveEngine()==worldScreen`）都会让它停。
所以它适合面板自愈，**不适合队员的后台状态机**——要它常驻就得挂一个零尺寸隐形菜单并接全套生命周期
（HUD onClose 主收 + destroyed 兜底 + initialized 清脏栈），比保留 3 段 BCS 更脆。

### 10.2 剩下两个引擎侧候选

| 候选 | 源码位置 | 语义 |
|---|---|---|
| `EEex_AIBase_AddScriptingObjectUpdatedListener` | `EEex_AIBase_Patch.lua:6-20`：hook 打在 `CGameAIBase::ApplyTriggers()` / `SetTrigger()` / `CMessageSetLastObject::Run()` 入口；`EEex_Marshal.lua:29` 在用 | 「某个 AIBase 的脚本在跑」，最接近鸟的每 AI tick |
| `EEex_Opcode_AddListsResolvedListener` | `EEex_Opcode.lua:8`（注释：每次效果列表结算后立即回调；高频调用者用 `AddDeferred…`） | 效果列表结算后 |

两者的**实际触发频率、暂停 / 对话时是否走**都还没实测，这是 38 段能否搬走的唯一前提。

### 10.3 迁移顺序

先给「1 秒 tick」找一个非 UI 载体（替掉 `sabre_fixup.baf` 那 3 段），再顺着把 38 段逻辑搬进 Lua。
这样要实测的只剩一个数：候选钩子的触发频率。

---

## 11 重操作评估与减负顺位（2026-12-16）

逐条核对 §10 的 38 段源 baf（含 `_Exists_Timer` 2 段、`choose_prof` 1 段），按「每 AI tick 真的会跑多少次」评估；
初评不涉及改代码，只排顺位（顺位 ① 已于 2026-12-16 实装，见 §11.5 与 `eeex-refactor-plan.md` §9）。

### 11.1 先排除 `PartyHasItem`

**全仓 0 处使用 `PartyHasItem`**。它的语义确实重（IESDP `0x4042`：任一队伍成员的背包，且连带容器/次元袋），
但 38 段里没有它。物品类触发器只剩两个，都只针对**单个指定角色**：

| 触发器 | 用它的段 | 实际检查范围 |
|---|---|---|
| `HasItemEquiped` | `armor_check` 5、`styles_abilities` 2、`styles_switch_skill` 2 | 指定对象的装备槽（不扫背包、不扫容器、不跨队友） |
| `HasItemEquipedReal` | `sabre_check_both` 8 | 更窄：只查已装备的武器槽 |

### 11.2 每 AI tick 的固定成本（38 段）

按 `AI 更新 ~15 Hz` 估，**6 只鸟每 tick 各把 41 段从头扫一遍**（约 3,700 段评估/秒）——固定成本主要是这个「段数 × 鸟数」，
而不是某条特别重的触发器。

| 项 | 位置 | 每鸟每 tick | 6 只估算 | 说明 |
|---|---|---:|---:|---|
| `See(NearestEnemyOf())` | `see_enemy` 1 + `styles_abilities` 四/五型开启 2 | 最多 3 | ~270 次/秒 | **余下唯一遍历区域生物、算最近敌对 + 可见性判定的查询**。四/五型开启块里 `Global(...Form4/5...,0)` 排在 `See` 前面，剑式已激活（>0）时短路，平时（=0）每 tick 都求值 |
| `HasItemEquiped*` | `sabre_check_both` 16 次（8×2）+ `armor_check` 5 + `styles_abilities` 2 + `styles_switch_skill` 2 | ≤25 | ≤2,250 次/秒 | 只看装备槽（`Real` 只看武器槽），常数级、便宜；开启块里的 2 次还排在 `See` 之后，会一起被短路 |
| 其它触发器 | 所有块 | 每块 2–6 个 | — | `Class` / `Kit` / `LevelGT` / 全局与 Local 变量 / `GlobalTimer` / `ReputationGT(String)` 全是 O(1) 读取 |
| `_Exists_Timer` 2 段 | `create_observer` 内联 | 2 个 `GlobalTimerNotExpired` | — | 只查全局计时器，随鸟一起删，可忽略 |

### 11.3 低频但重的动作（不是每 tick）

| 动作 | 位置 | 频率 | 评估 |
|---|---|---|---|
| `AddKit` | `kit_upgrade` 4 + `alignment_change` 6（共 10 处） | 只在转职/堕落/救赎瞬间一次；有 `c4EF_KitChanged_Delay` 3 秒门 + `Wait(1)` + 状态变化本身防重 | 最重的动作（拆上一宗派能力再重建），但不在常规路径上，**不需要优化** |
| `PauseGame` + `DisplayStringHead` | `sabre_check_both` 8 段 | 单持 C/D 半套时**每 tick 命中并重放**（末尾 `Continue()`） | 副作用大（反复暂停 + 头顶刷字）而不是算得重；暂停时脚本不走，恢复后又来。值得加节流计时器/状态锁 |
| `StartDialogOverride` | `choose_prof` 1 段 | 6 秒本地计时器节流；只对 `JediA` 且 `prof=0` | 开对话很重，但已限频，属有意保留的兜底 |
| `ReallyForceSpellRES` | 护甲/帽子/剑式 Z 法术/转职提示等 | 条件命中时一次；法术本身会改状态（生成装备、清零变量），下一 tick 条件即假 | 轻中度；有 `KitChanged_Delay`、计时器兜底的块不会连发 |

### 11.4 真正在扫背包的是 Lua 每秒巡检（不在 38 段内）

每秒 `c4efSabF` → `402 → C4EFSYNC` → 对每个队员：

- `C4EF_SyncSprite` → `NeedRepair`：先查该有的目标剑（≤2 把），再**循环全部 32 把** `C4EF_SABRES` 找「不该带的」→ 每人每秒最多 **34 次 `HasSabre`**（每次现拼字符串调 `EEex_Trigger_EvalConditionalStringAsAIBase("HasItem(...)")`）；6 人约 **204 次/秒**。`StripStray`（非光剑宗派）同样扫 32 把、且不提前 break；`ForceSync` 仅在确实要修时才再扫 32 把 `had`。
  - **2026-12-16 实装顺位 ① 后**：稳态已同步绝地每人 ≤2 次（只查目标剑），非光剑宗派 0 次（`SaberKit=0` 且 `NeedSync≠1` 直接返回）；全表扫只剩换宗派/专攻或 `NeedSync=1` 那一下。6 人约 12 次/秒（原 ~204）。把光剑转交队友的回收不靠巡检：原主人补剑前用 `EEex_Sprite_GetInPortrait(0..5)` 只对「不该带它的人」做 112+123。
- `C4EF_SyncHLA`：大师/大君时最多 9 个 `HaveKnownSpellRES` + 3 个标记 `HaveKnownSpellRES` + 1 个 `CheckStat`；`C4EF_SyncStyleMenu`：最多 7 个 `HaveKnownSpellRES` + 1 个 `HaveSpellRES`；`C4EF_SyncForm7`：算子触发器 + 读 local。
- `HasItem` 是**单人**背包+装备（不跨队伍、不查容器），但上述 34×6 次/秒是本 mod 目前最密集的背包扫描。

### 11.5 减负顺位（从收益/代价排序；① 已于 2026-12-16 实装，②–⑤ 留待后续版本 / 5.1 不含）

1. ✅ **已实装（2026-12-16）Lua 每秒巡检的全表 `HasItem` 扫描**（`NeedRepair` / `StripStray` 的 32 把循环）。量最大、改起来最独立（纯 Lua，不依赖调度器）：平时只查该有的 ≤2 把；「不该带的」全扫只在 kit/专攻变化或 `NeedSync=1` 时做。非光剑宗派在 `SaberKit=0` 且 `NeedSync≠1` 时直接返回（扫完一次会把旧状态清零，防止每秒重扫）。转交队友的剑在主人补发前由 `StripFromOthers` 从「不该带它的人」身上收掉，不靠巡检。顺带减少每秒几百次字符串拼装+触发器求值。实现与测试见 `eeex-refactor-plan.md` §9 的 2026-12-16 第二条。
2. **`See(NearestEnemyOf())` 每 tick 3 次/鸟**（`see_enemy` + `styles_abilities` 四/五型开启）。38 段里唯一遍历区域生物的查询；`see_enemy` 已经在见敌时设 1 轮的 `c4EF_EnemyEncountedTimer`，四/五型开启可复用它/另设状态变量避免重复 `NearestEnemyOf`，等 38 段搬进 Lua 后统一成一次判定即可。实际耗时未实测（需要 profile）。
3. **`sabre_check_both` 的 `PauseGame` + `DisplayStringHead` 每 tick 重放**。加节流计时器/状态锁，或搬 Lua 时只在装备变化事件上触发（依赖 §10.2 的载体）。去掉的是「烦」而不是 CPU。
4. **`AddKit` 10 处**。重但低频且已有 3 秒门，**不专门优化**；调度器选定后随 38 段一起搬。
5. **其余触发器**（`Class` / `Kit` / `LevelGT` / 全局与 Local / `GlobalTimer` / `HasItemEquiped*`）。O(1)，不单独动；它们的主要收益来自把「41 段 × 6 鸟 × 每 tick」的整体扫描换成 Lua 一次调用。