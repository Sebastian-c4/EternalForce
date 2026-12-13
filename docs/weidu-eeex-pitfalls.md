# WeiDU / EEex 踩坑清单（2026-11-30 光剑同步改造中踩到的）

> 只记「症状 → 真因 → 正确写法」，都来自实际安装/实测日志。改脚本前先扫一遍。

## 一、WeiDU 安装期（TP2 / TPH / TPA）

| 症状 | 真因 | 正确写法 |
|---|---|---|
| 所有分支都生效、结果总等于最后一个分支 | `ACTION_IF ~%var%~ STR_EQ ~值~` 不参与实际比较，条件恒真 | 不要用字符串比较分支。需要"按名字取值"时改成 `ACTION_FOR_EACH var IN 字面清单` + 计数器 |
| `PARSE ERROR ... Near Text: "%xxx%"` | `~…~` 字符串里出现了**双引号** | 字符串内只用单引号或不用引号；要写 Lua 表就换别的方案，不要拼串 |
| `PARSE ERROR ... Near Text: END`（行号处看着没问题） | 增删 `ACTION_IF … BEGIN … END` 块后多了一个孤立 `END` | 删块时成对删 `BEGIN`/`END`，改完数一遍 `BEGIN` 与 `END` 出现次数 |
| `PARSE ERROR ... Near Text: -` | LPF/函数参数里写了裸负数（如 `multi_probability1=-5`） | 用 `~-5~`，或改用 `PATCH_IF` + `WRITE_BYTE` 直写 |
| 改完只有部分产物更新、像是"没生效" | 装的是游戏目录里那份 `c4EternalForce/` 副本，不是工作区 | 先同步 `…/c4EternalForce/` 再重装；用 `weidu.log` 与产物时间戳核对 |
| 找不到安装期 `PRINT` 的内容 | 几百个 kit 循环各打一行，散落在 5000+ 行日志里 | `grep` 关键字（如 `[c4efId]`），别指望末尾附近 |
| `COPY_EXISTING …` 块里写 `PRINT`/`WARN`，紧跟的 `PATCH_IF` 报 `Parse error (state 923) at PATCH_IF`（`[454] OUTER_WHILE` 那种鬼话也一起出现） | `PRINT`/`WARN` 是**动作**语句，出现在 patch 段里会把该段提前结束；后面的 `PATCH_IF` 就落到动作作用域里，动作语句表里没有它 | patch 段里用 `PATCH_PRINT` / `PATCH_WARN` / `PATCH_FAIL`；`SET`、`READ_2DA_ENTRY`、`COUNT_2DA_ROWS` 本来就是 patch 语句，不用换 |
| （同一段里）`LPF ADD_SPELL_EFFECT … parameter2=~icon%t%~` 报 `ERROR: cannot convert icon%t% or %icon%t%% to an integer` | **patch 作用域里 `~…~` 不做 `%变量%` 替换**（动作作用域的 `OUTER_FOR`、`~override/x%t%.y~` 才会替换），于是拿到的就是字面量 `icon%t%` | 参数里要动态取值就写**字面量**（`parameter2=icon1` 一条条列出来），或者先在动作作用域把值算进一个普通变量再传裸变量名；只有**文件名/字符串**那半截能用 `%t%` |

安装失败的第一动作：读游戏目录的 `SETUP-<MOD>.DEBUG`，按 `PARSE ERROR at line N` + `Near Text` 定位，只改那一处。

**不重装也能先验一遍**：在 `.qwen/tmp/<名>/` 搭一个最小游戏目录 —— 拷 `chitin.key`、`lang/zh_CN/dialog.tlk`、`weidu.conf`（`lang_dir = zh_CN`）、要 `COPY_EXISTING` 的 `override/*.2da`，再写个只装这一段组件的 `setup-<名>.tp2`（exe 与 tp2 同名），跑 `setup-<名>.exe --yes < nul`。这样 `COPY`/`APPEND`/`LPF` 会真的执行，产物与 `PATCH_PRINT` 都能看，不必麻烦用户每次重装整包。

## 二、IE / EEex 运行时

| 症状 | 真因 | 正确写法 |
|---|---|---|
| 状态变量总被改回旧值；巡检/联动逻辑每秒重复触发 | `opcode 187`（存 local）写成 `timing=1`（永久效果）会被引擎**每 tick 重放** | 一次性标记用 `timing=0`，或用 `SetGlobal("x","Locals",n)` / `EEex_Sprite_SetLocalInt`；换机制时**顺手改变量名**，让旧存档里的残留效果失效 |
| 用一次性 187 清状态清不掉，下一 tick 又变回去 | `opcode 177` 本身就按 duration 留在身上，**每 tick 重新解码一次 EFF**；永久 177 里的 187 等于每 tick 写一次 | 清状态要在后面**追加一条 `timing=9` 的 177**，让它在效果表里排最后、每 tick 最后写；只写一次（tm=0）的时间点再对也会被旧 177 覆盖 |
| 每启用一次技能，存档和效果表都变长 | 永久 177 会一直留在生物身上，每 tick 解码，越叠越多 | 追加新 177 之前先 `321` 清旧：`opcode=321 timing=0 duration=0 parameter2=0 insert_point=0`，`resource` 填**旧 177 的 resref**；321 只看直接挂在生物身上的效果（177 包进去的 EFF 不用管） |
| 日志显示"发了物品"，物品栏里却没有 | `opcode 122` 自带一条按 `duration` 计时的 `123` 移除效果；`ApplyEffect` 默认 `durationType=0/duration=0` → 生成即删 | `EEex_GameObject_ApplyEffect(sp, {effectID=122, targetType=1, res=…, durationType=1, effectAmount=1})` |
| 转职后依赖 CLAB 写的状态没变 | `AddKit()` 只改 kit 字段，**不补发新宗派 CLAB** | 转职响应里紧跟一次该宗派的标识法术，并用 `SetGlobal` 直接写状态兜底 |
| 一次性升很多级后高阶技能（原力武装/原力英勇）消失，读档才回来 | ① `AddKit` 会「移除上一宗派的全部能力」，爆发升级连着转两次职就抹两遍；② 补发只挂在读档和 `c4efId*` 的 402 上，而 `ActionOverride(Player, AddKit(...))` 排在玩家动作队列里、紧随的 `ReallyForceSpellRES(c4efIdN, Player)` 是**鸟当场执行**的，402 可能比 AddKit 先跑到（看到旧宗派 → 不补） | 补发不要只靠「转职那一刻」的 402：把 `C4EF_SyncHLA` 并进每秒巡检（`c4efSabF` → `C4EFSYNC`）自愈 |
| 切换剑式的菜单选项排成 1、7、3、2、5、6、4 | `opcode 214`（Select Spell）的菜单是按**法术名称文本**排序的，不是按 2DA 行序；中文数字的 Unicode 码位是 一(4E00) 七(4E03) 三(4E09) 二(4E8C) 五(4E94) 六(516D) 四(56DB) | 名称前面加 ASCII 序号（`1 一型剑式`…`7 七型剑式`，0x31–0x37 递增）；2DA 行序、strref 顺序都改不动它 |
| 头像图标（`opcode 142`）一直不显示，侵蚀度数字却正常 | ① `statdesc.2da` 里「连续 N 行共用同一个 BAM」时，引擎按**行序取 BAM 的第 0..N-1 帧**（原版 196..203 那 8 行共用 `spwi510d`，那张 BAM 正好 8 帧）；只给 29 行配 1 帧的 BAM，第 2 行往后一律画不出来。② `opcode 240`（摘图标）写成 `timing=9` 永久效果会留在身上，和 `142` 抢同一个 id。③ 图标帧要 32×32、中心 (16,16)。④ **`statdesc.2da` 的行位与第一列 id 可能被别的 mod 搞错位**（本机 204..214 插入了一批、后面又追加了 204..206），我们的行标签 207..235 实际落在第 218..246 行 —— 引擎按行位取图，207 指到的不是我们那行 | 图标 BAM 帧数 ≥ 用到它的行数、每帧 32×32；`240` 用 `timing=0`、`142` 用 `timing=9`；追加 statdesc 行时 **id 写「当前行数」**（即 id == 行号），不要写「最后一行 id+1」；产物里核对 `行号 == 第一列` |
| 为了在头像上显示「等级数字」一口气往 `statdesc.2da` 加二三十行 | 这张表是**所有 mod 共享**的；`142` 的 id 又按行号取图，越靠表尾越容易被「往前面插行」的 mod 弄歪。IESDP 并没有「最多 255 个 id」的硬上限（255 是 `STATES.BAM` 的 sequence 范围），所以别人也不会因为满而报错，只会被挤到更错的行 | 头像图标只做**少量档位**（本例 5 档），精确数值用 `Infinity_DisplayString` 在消息栏播报（「名字：侵蚀度上升 2（当前 7）」）。名字用 `EEex_Sprite_GetName`，数字自己拼 |
| 想在消息里显示动态数字，用 `EEex_Sprite_DisplayTextRef` 一直拼不出来 | 它构造的是 `CMessageDisplayTextRef`，`m_text` 是 **unsigned int strref**（`m_name` 也是 strref），只能整条静态文本 | 动态文本用 `Infinity_DisplayString`（参数是真 Lua 字符串，M_Stick 的命中播报就这么写）；要保留「谁说的」就自己把 `EEex_Sprite_GetName` 拼在前面 |
| 特技栏（法术书）里多出「原力光明 / 原力启迪 / 原力黑暗」，点了没反应 | HLA 表（`LU*.2DA`）里 `AP_` 前缀 = 强化时**当场把法术施放在角色身上**（`GA_` 才是发到书里）。601/603/701 是这种标记法术，效果是永久 187 写 local，本来就不该出现在书里；用 `171` 给它们「补发」等于往书里塞了个空壳 | 标记法术只能「施放」不能「给」：判断要不要补时读它写下的 local，不要 `171`；已经误入书里的副本用 `172`（一次性，`durationType=0`）收掉 |
| 切换剑式用一次就没了，要读档才回来 | 换剑式菜单是一日一次的先天能力：点开菜单就用完，按钮从特技栏消失，但法术仍在书里。用 `HaveKnownSpellRES` 判「还在」会永远为真 → 不再补发。v4.4 的脚本块用的是 `!HaveSpellRES`（已记忆**且可用**） | 补发判据用 `HaveSpellRES`（`HaveSpell` 系列 = 还能用，`HaveKnownSpell` = 书里有），并把它并进每秒巡检：用完 1 秒内自动重发 |
| 402 回调毫无反应（连日志都没有） | 402 用 resource 当 Lua **全局函数名**，找不到就静默返回；且名字必须 ≤8 字符、全大写 | 先确认 `M_*.lua` 真的加载、函数名对得上；埋 `print` 面包屑（走 EEex 控制台） |
| 调试日志被刷屏 | `EEex_Sprite_AddLoadedListener` 对场上**每个生物**（含 NPC）各回调一次 | 逐 sprite 处理器对不符合条件的对象**静默返回**，只在真正命中分支打日志 |
| `M_*.lua` 一加载游戏就崩（`0xC0000005`） | `M_*.lua` 在 UI 初始化阶段加载，此时引擎函数不可用 | 顶层只放纯 Lua；引擎调用放到运行期回调里 |
| 时长类效果随玩家改刷新率整体漂移（60 fps 下只有一半、30 fps 下多 11%），且没有任何报错 | `Infinity_GetGameTicks()` 的 ticks/**游戏**秒 **= 30 × Maximum Frame Rate**（`2 × TIMER_UPDATES_PER_SECOND × m_gameTime`，`m_gameTime` 每秒涨 帧率/2），不是固定毫秒：30 fps = 900、60 fps = 1800。写死 `1000` 只在 30 fps 勉强近似 | 不要写死常量：启动时读 `Maximum Frame Rate` 定 `TICKS_PER_SEC = 30 × fps`，所有时长阈值从这一个常量派生；换 30↔60 fps 后重测时长。**别用 `Infinity_GetClockTicks()`（SDL 真实毫秒）反推**——游戏时钟在 60 fps 下比真实时间快一倍，真实 ticks/s ≈ 帧率²（30 → 900、60 → 3600），反推正好得两倍（gsCombatStats 0.26.0 踩过，0.90.4 删除）。详见 `eeex-refactor-plan.md` §9 的 2026-12-10 条目 |

| 光剑（或其它按宗派发的装备）一把也不发，已有的还会被收走；HLA 掉了不补（如原力武装）、侵蚀值不涨/读档被清 0、七型戴上不还原——凡按宗派分派的 Lua 分支全哑 | Lua 里用 `Kit(Myself,JediA)` 探宗派，但 `Kit()` 要的是 **KIT.IDS 符号**：`ADD_KIT ~c4JediA~` 往 KIT.IDS 写的是 `c4JediA`，显示名 `JediA` 不是合法符号。解析失败 → `KitOf` 恒返回 nil → 下游各 `if not kitName` 分支全部提前返回 | 先用 ni 离线验一行：`Kit(Myself,JediA)` 报 `[JediA] not found in KIT.IDS`，`Kit(Myself,c4JediA)` 才能编译。Lua 侧把 `{ 显示名, IDS 符号 }` 两列一起存、拼触发器时用第二列；单测桩遇到未知符号要直接 `error`，否则桩会替真实环境把这个 bug 兜住 |

## 三、设计习惯（比上面几条更省时间）

1. **一个映射只定义一处**：如「宗派序号 ↔ 宗派名」这种双侧数据，要么两侧写**同一份字面清单**（并在安装期 `PRINT` 出来核对），要么安装期生成，绝不各写一份平行数组。
2. **改完立刻用安装产物验证**，不要用日志推测：
   ```bat
   dir /b "…\override\c4efId*.spl"
   findstr /i c4efId "…\override\c4JediB.2da"
   ```
3. **症状与假设冲突时查产物**：说过"是场上 NPC 刷的""是你没装对"两次都错了，实际是安装期判定写错。用户否定某个归因就直接排除它。
4. **Lua 改动先桩测再进游戏**：`tools/test_c4ef.lua` 用桩函数覆盖分支，Lua 5.2.4 与 LuaJIT 两边输出要逐字节一致（`fc` 对比）。