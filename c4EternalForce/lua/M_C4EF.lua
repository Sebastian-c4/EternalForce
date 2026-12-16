-- 永恒原力：光剑/宗派状态同步（EEex 实现）
-- 取代 lib/sabre_check.baf 那 32×5 = 160 条轮询块。
-- 语法约束：必须同时能在 Lua 5.2.4 与 LuaJIT 2.1(5.1) 下运行 —— 不用 goto / 整除 / 位运算 / table.unpack。

-- 没有用 InfinityLoader.exe 启动时 EEex 不活动，直接退出
if EEex_Active == false then return end

-- 提示文本的 strref 表（安装期由 lib/script.tpa 生成）；找不到文件就静默不提提示
if Infinity_DoFile then pcall(Infinity_DoFile, "C4EFStr") end

-- 调试开关：消息栏 + 控制台打 [C4EF] 面包屑
-- TODO(发布前)：改成 false —— 现在留着 true 方便进游戏核对同步日志
C4EF_DEBUG = true

function C4EF_Dbg(msg)
	if not C4EF_DEBUG then return end
	local line = "[C4EF] " .. tostring(msg)
	if Infinity_DisplayString then pcall(Infinity_DisplayString, line) end
	pcall(print, line)
end

-- 宗派顺序必须与 lib/sabre_checks.tph 里
--   ACTION_FOR_EACH kit0 IN JediA JediB JediC JediD SithA SithB
-- 完全一致（标识法术 c4efId1..6 按这个顺序生成）
--
-- 每项是 { 显示名, KIT.IDS 符号 }。第二列不能省：ADD_KIT 在 KIT.IDS 里写的是
-- c4JediA…（带 c4 前缀），而 Kit() 触发器只认 IDS 符号 —— 传 "JediA" 连 ni 编译都过不了
-- （[JediA] not found in KIT.IDS）。求值失败时 KitOf 恒返回 nil，C4EF_SyncSprite 就会把
-- 队伍成员都当成「不是光剑宗派」，于是剥剑、不发剑。
C4EF_KITS = {
	{ "JediA", "c4JediA" },
	{ "JediB", "c4JediB" },
	{ "JediC", "c4JediC" },
	{ "JediD", "c4JediD" },
	{ "SithA", "c4SithA" },
	{ "SithB", "c4SithB" },
}

-- 与 lib/_always.tph 的 sabre_check 数组一一对应：{ 武器, 宗派1, 宗派2, 专攻值 }
C4EF_SABRES = {
	{ "c4efJW4A", "JediB", "JediB", 11 },
	{ "c4efJW4B", "JediB", "JediB", 12 },
	{ "c4efJW4C", "JediB", "JediB", 13 },
	{ "c4efJW4D", "JediB", "JediB", 13 },
	{ "c4efSW4A", "SithA", "SithA", 11 },
	{ "c4efSW4B", "SithA", "SithA", 12 },
	{ "c4efSW4C", "SithA", "SithA", 13 },
	{ "c4efSW4D", "SithA", "SithA", 13 },
	{ "c4efJW1A", "JediB", "JediB", 1 },
	{ "c4efJW1B", "JediB", "JediB", 2 },
	{ "c4efJW1C", "JediB", "JediB", 3 },
	{ "c4efJW1D", "JediB", "JediB", 3 },
	{ "c4efJW2A", "JediC", "JediD", 1 },
	{ "c4efJW2B", "JediC", "JediD", 2 },
	{ "c4efJW2C", "JediC", "JediD", 3 },
	{ "c4efJW2D", "JediC", "JediD", 3 },
	{ "c4efJW3A", "JediC", "JediD", 11 },
	{ "c4efJW3B", "JediC", "JediD", 12 },
	{ "c4efJW3C", "JediC", "JediD", 13 },
	{ "c4efJW3D", "JediC", "JediD", 13 },
	{ "c4efSW1A", "SithA", "SithA", 1 },
	{ "c4efSW1B", "SithA", "SithA", 2 },
	{ "c4efSW1C", "SithA", "SithA", 3 },
	{ "c4efSW1D", "SithA", "SithA", 3 },
	{ "c4efSW2A", "SithB", "SithB", 1 },
	{ "c4efSW2B", "SithB", "SithB", 2 },
	{ "c4efSW2C", "SithB", "SithB", 3 },
	{ "c4efSW2D", "SithB", "SithB", 3 },
	{ "c4efSW3A", "SithB", "SithB", 11 },
	{ "c4efSW3B", "SithB", "SithB", 12 },
	{ "c4efSW3C", "SithB", "SithB", 13 },
	{ "c4efSW3D", "SithB", "SithB", 13 },
}

local function Apply(sp, opcode, res)
	if not sp then return false end
	local args = {
		effectID = opcode,
		targetType = 1,
		res = res,
		-- 122（Create Inventory Item）自带一条按 duration 计时的 123 移除效果；
		-- 默认 durationType=0/duration=0 会让物品生成后立刻被删（看着像"没发"），
		-- 这里统一用永久（1），和原版 give 法术的 timing=1 一致。
		durationType = 1,
	}
	if opcode == 122 then
		args.effectAmount = 1   -- Charges：0 可能表示不生成
	end
	local ok = pcall(EEex_GameObject_ApplyEffect, sp, args)
	if not ok then
		C4EF_Dbg("apply " .. tostring(opcode) .. " " .. tostring(res) .. " failed")
	end
	return ok
end

-- 一次性效果（timing 0）：172 这种「摘法术」的效果若按永久挂着，会每 tick 重复执行
local function ApplyOnce(sp, opcode, res)
	if not sp then return false end
	local ok = pcall(EEex_GameObject_ApplyEffect, sp, {
		effectID = opcode,
		targetType = 1,
		res = res,
		durationType = 0,
	})
	if not ok then
		C4EF_Dbg("apply " .. tostring(opcode) .. " " .. tostring(res) .. " failed")
	end
	return ok
end

-- 移除身上所有光剑（112 背包 + 123 已装备）
function C4EF_Strip(sp)
	for i = 1, #C4EF_SABRES do
		local w = C4EF_SABRES[i][1]
		Apply(sp, 112, w)
		Apply(sp, 123, w)
	end
end

-- 该宗派 + 专攻值对应的光剑（同档的 C/D 两把都会返回）
function C4EF_Targets(kitName, prof)
	local out = {}
	if not prof or prof == 0 then return out end
	for i = 1, #C4EF_SABRES do
		local r = C4EF_SABRES[i]
		if r[4] == prof and (r[2] == kitName or r[3] == kitName) then
			out[#out + 1] = r[1]
		end
	end
	return out
end

-- 读当前宗派：直接问引擎「Myself 是不是某个 kit」。
--
-- 不要信 c4EF_CurrentKit 变量：它只有 c4efId1..6 会写，而 c4efId1..6 挂在 CLAB 第 1 级，
-- 已经升过级的老档永远拿不到（CLAB 只读升级到的那一列）。那种档 KitOf 会返回 nil，
-- 可 c4efSabF 已经把剑剥掉了 —— 表现就是「升级到这一版后光剑没了，而且再也发不出来」。
local C4EF_HAS_TRIGGER_EVAL = (EEex_Trigger_EvalConditionalStringAsAIBase ~= nil)

local function KitOf(sp)
	local kits = C4EF_KITS
	if not kits or #kits == 0 then return nil end

	if C4EF_HAS_TRIGGER_EVAL then
		for i = 1, #kits do
			local ok, res = pcall(EEex_Trigger_EvalConditionalStringAsAIBase,
				"Kit(Myself," .. kits[i][2] .. ")", sp)
			if ok and res then return i, kits[i][1] end
		end
		return nil   -- 探到「不是这 6 个宗派」就是真的不是，不要退回变量
	end

	-- 兜底：EEex 太老、没有触发器求值时，退回变量
	local idx = EEex_Sprite_GetLocalInt(sp, "c4EF_CurrentKit")
	if not idx or idx < 1 or idx > #kits then return nil end
	return idx, kits[idx][1]
end

-- 日志里用来区分是哪个角色（同一个坐标刷多条时能看出来是不是同一个 sprite）
local function Uid(sp)
	local ok, id = pcall(EEex_Sprite_GetUUID, sp)
	if ok and id then return tostring(id) end
	return "?"
end

-- 身上有没有这把光剑（HasItem 覆盖背包+装备，与原脚本块 3/4/5 的判定一致）
local function HasSabre(sp, res)
	local ok, found = pcall(EEex_Trigger_EvalConditionalStringAsAIBase,
		'HasItem("' .. res .. '",Myself)', sp)
	return ok and found
end

-- 已知法术（含先天能力）
local function HasKnownSpell(sp, res)
	local ok, found = pcall(EEex_Trigger_EvalConditionalStringAsAIBase,
		'HaveKnownSpellRES("' .. res .. '")', sp)
	return ok and found
end

-- 求值一条任意触发器（等级、CheckStat 之类）
local function HasTrigger(sp, cond)
	local ok, res = pcall(EEex_Trigger_EvalConditionalStringAsAIBase, cond, sp)
	return ok and res
end

-- 即时施放一个 RES 法术（181 ReallyForceSpellRES 在 INSTANT.IDS 里）
local function Cast(sp, res)
	local ok = pcall(EEex_Action_ExecuteResponseStringOnAIBaseInstantly,
		'ReallyForceSpellRES("' .. res .. '",Myself)', sp)
	if not ok then C4EF_Dbg("cast " .. res .. " failed") end
	return ok
end

-- 是不是队伍成员（load 回调对场上每个生物都会触发）
local function IsParty(sp)
	if not sp then return false end
	if not EEex_Sprite_GetCharacterIndex then return false end
	local slot = EEex_Sprite_GetCharacterIndex(sp)
	return slot ~= nil and slot >= 0
end

-- 剑式切换菜单：菜单 n 包含一~n 型；等级只决定发到哪一型
local C4EF_STYLE_BANDS = { 3, 6, 9, 12, 15 }

local function StyleMenuFor(sp, kitName)
	if kitName == "JediC" or kitName == "JediD" then return 7 end
	if kitName == "SithA" or kitName == "SithB" then return 0 end
	for i = 1, #C4EF_STYLE_BANDS do
		if HasTrigger(sp, "LevelLT(Myself," .. C4EF_STYLE_BANDS[i] .. ")") then
			return i
		end
	end
	return 6
end

local function AnyStyleMenu(sp)
	for i = 1, 7 do
		if HasKnownSpell(sp, "c4efJj" .. i .. "0") then return true end
	end
	return false
end

-- 「法术还在书里」不等于「还能点」：切换剑式菜单是一日一次的先天能力，点开一次就用完，
-- 按钮会从特技栏消失（法术本身仍在书里）。所以判断要不要补发必须用 HaveSpellRES
-- （已记忆且可用），用 HaveKnownSpellRES 会永远认为「还在」→ 切一次就再也不给。
local function CanCastSpell(sp, res)
	return HasTrigger(sp, 'HaveSpellRES("' .. res .. '")')
end

-- 强制重发当前等级档的菜单（c4efJj<n>R = 摘掉全部 7 个 + 只发第 n 型）
local function GrantStyleMenu(sp)
	local _, kitName = KitOf(sp)
	if not kitName then return false end
	local n = StyleMenuFor(sp, kitName)
	if n == 0 then return false end
	Cast(sp, "c4efJj" .. n .. "R")
	return true
end

-- 剑式菜单对账：换宗派（c4efId* 上的 402）、读档、每秒 c4efSabF 巡检都走这里。
-- 每支 c4efJj<n>R = 清空全部 7 个菜单 + 只发第 n 型；已经是对的那一型且还能点就不重复施放。
function C4EF_SyncStyleMenu(sp)
	if not IsParty(sp) then return false end
	local _, kitName = KitOf(sp)
	if not kitName then return false end

	local n = StyleMenuFor(sp, kitName)
	if n == 0 then
		if AnyStyleMenu(sp) then Cast(sp, "c4efJj0R") end
		return true
	end
	local res = "c4efJj" .. n .. "0"
	if not HasKnownSpell(sp, res) or not CanCastSpell(sp, res) then
		GrantStyleMenu(sp)
	end
	return true
end

-- HLA 对账：6xx 只对绝地大师（C/D），7xx 只对西斯大君（B）
local C4EF_HLA = { 602, 604, 605, 606, 702, 703, 704, 705, 707 }
local C4EF_HLA_REAL = { [606] = "606A", [707] = "707A" }

-- 601 原力光明 / 603 原力启迪 / 701 原力黑暗：HLA 表里是 AP_ 前缀 = 强化时「当场把法术
-- 施放在角色身上」，效果是永久 187 写在 local 上，法术本身不进法术书 —— 它们没有可用的
-- 主动效果，只是转职的解锁标记。
--
-- 所以千万不要用 171 往书里塞（特技栏会多出「点了没反应」的按钮）；误入法术书的副本
-- 只能 172 收掉。标记效果（local）本来就在身上，AddKit 也清不掉，不需要重放。
local C4EF_HLA_MARKS = { "601", "603", "701" }

function C4EF_SyncHLA(sp)
	if not IsParty(sp) then return false end
	local _, kitName = KitOf(sp)
	if not kitName then return false end
	local isJediMaster = (kitName == "JediC" or kitName == "JediD")
	local isSithLord = (kitName == "SithB")

	for i = 1, #C4EF_HLA do
		local n = C4EF_HLA[i]
		local rightKit = (n < 700 and isJediMaster) or (n >= 700 and isSithLord)
		if rightKit then
			local real = C4EF_HLA_REAL[n] or tostring(n)
			local learned = EEex_Sprite_GetLocalInt(sp, "c4EF_Learned_" .. n) == 1
			local known = HasKnownSpell(sp, "c4ef" .. real)
			if learned and not known then
				Cast(sp, "c4ef" .. n .. "Z")     -- 登记过但法术没了 → 补发
			elseif known and not learned then
				Cast(sp, "c4ef" .. n .. "Y")     -- 学会但没登记 → 登记
			end
		end
	end

	-- 601/603/701：解锁标记，靠 AP_ 当场施放写入 local；法术不该在书里
	for i = 1, #C4EF_HLA_MARKS do
		local res = "c4ef" .. C4EF_HLA_MARKS[i]
		if HasKnownSpell(sp, res) then ApplyOnce(sp, 172, res) end
	end

	-- 706 自带登记；这里只处理「登记过但光环效果没了」
	if isSithLord and EEex_Sprite_GetLocalInt(sp, "c4EF_Learned_706") == 1
		and not HasTrigger(sp, "CheckStat(Myself,1,AURACLEANSING)") then
		Cast(sp, "c4ef706Z")
	end
	return true
end

-- 提示文本按宗派取表；缺表就静默
local function MsgSet(kitName)
	if not C4EF_MSG then return nil end
	if kitName == "SithA" or kitName == "SithB" then return C4EF_MSG.sith end
	return C4EF_MSG.jedi
end

local function Say(sp, strref)
	if not strref or strref <= 0 then return end
	pcall(EEex_Sprite_DisplayTextRef, sp, strref)
end

-- 目标剑在主人身上不见了：可能是被转交给了别的队友。只在发现丢失的这一下，从
-- 「不该带这把剑的队友」身上收掉它（别的宗派/专攻，或非光剑宗派），这样主人补剑
-- 不会凭空多出一把；不参与每秒巡检。同宗派同专攻的队友本来就该带这把剑，不动。
local function StripFromOthers(missing)
	if #missing == 0 or not EEex_Sprite_GetInPortrait then return end
	for slot = 0, 5 do
		local ok, other = pcall(EEex_Sprite_GetInPortrait, slot)
		if ok and other then
			local okit, okitName = KitOf(other)
			local wanted = {}
			if okit and okitName then
				local oprof = EEex_Sprite_GetLocalInt(other, "c4EF_Weapon_Proficiency")
				local targets = C4EF_Targets(okitName, oprof)
				for j = 1, #targets do wanted[targets[j]] = true end
			end
			for i = 1, #missing do
				local w = missing[i]
				if not wanted[w] then
					Apply(other, 112, w)
					Apply(other, 123, w)
				end
			end
		end
	end
end

-- 整套重来：剥光剑 → 按当前宗派/专攻发 → 记录状态 → 清掉 NeedSync → 补提示
local function ForceSync(sp, kitIdx, kitName, prof)
	local weapons = C4EF_Targets(kitName, prof)

	local want = {}
	for i = 1, #weapons do want[weapons[i]] = true end

	-- 动手前记下身上本来有哪些光剑（只有走这条路径才会扫背包）
	local had = {}
	for i = 1, #C4EF_SABRES do
		local w = C4EF_SABRES[i][1]
		had[w] = HasSabre(sp, w)
	end

	local wasKit = EEex_Sprite_GetLocalInt(sp, "c4EF_SaberKit")
	-- 第一次同步 / 刚换过宗派 → 「获得」；同宗派再补 → 「不可丢弃」（对应原脚本的 1 → 2 状态）
	local firstTime = (wasKit ~= kitIdx)

	-- 补剑前先把「刚失踪的剑」从不该带它的队友身上收掉，免得转交后一份变两份
	local missing = {}
	for i = 1, #weapons do
		if not had[weapons[i]] then missing[#missing + 1] = weapons[i] end
	end
	StripFromOthers(missing)

	C4EF_Strip(sp)
	for i = 1, #weapons do Apply(sp, 122, weapons[i]) end

	EEex_Sprite_SetLocalInt(sp, "c4EF_CurrentKit", kitIdx)  -- 顺手把老档里缺的变量补上
	EEex_Sprite_SetLocalInt(sp, "c4EF_SaberKit", kitIdx)
	EEex_Sprite_SetLocalInt(sp, "c4EF_SaberProf", prof)
	EEex_Sprite_SetLocalInt(sp, "c4EF_NeedSync", 0)

	local gotNew, gotBack, badProf, badKit = false, false, false, false
	for i = 1, #weapons do
		if not had[weapons[i]] then
			if firstTime then gotNew = true else gotBack = true end
		end
	end
	-- 换宗派是预期内的换装，不报「错误宗派/专攻」（原脚本靠 c4efId* 先剥光，也不会报）
	if wasKit == kitIdx then
		for i = 1, #C4EF_SABRES do
			local r = C4EF_SABRES[i]
			if had[r[1]] and not want[r[1]] then
				if r[2] == kitName or r[3] == kitName then badProf = true else badKit = true end
			end
		end
	end

	local msg = MsgSet(kitName)
	if msg then
		if badProf then Say(sp, msg[3]) end
		if badKit  then Say(sp, msg[4]) end
		if gotNew  then Say(sp, msg[1]) end
		if gotBack then Say(sp, msg[2]) end
	end

	C4EF_Dbg("sync: " .. kitName .. " prof=" .. tostring(prof) .. " -> " .. table.concat(weapons, ",") ..
		" [uuid=" .. Uid(sp) .. "]")
end

-- 不是光剑宗派却还带着光剑：按原脚本块 4/5 收走并提示。
-- 不再每秒扫全表 32 把：ForceSync 发剑前已经用 C4EF_Strip 剥光、只发该有的，
-- 所以「非光剑宗派却带剑」只会出现在刚失去宗派的那一刻（SaberKit 还留着旧值）
-- 或 NeedSync=1 时。平时 SaberKit=0 且 NeedSync≠1 直接返回，不动背包。
local function StripStray(sp)
	local prev = EEex_Sprite_GetLocalInt(sp, "c4EF_SaberKit")
	local need = EEex_Sprite_GetLocalInt(sp, "c4EF_NeedSync") == 1
	if prev == 0 and not need then return false end

	local any = false
	for i = 1, #C4EF_SABRES do
		if HasSabre(sp, C4EF_SABRES[i][1]) then any = true end
	end

	if not any then
		-- 没有 stray 也要把旧状态清掉，否则下一次巡检仍会满足上面的门槛、每秒重扫
		EEex_Sprite_SetLocalInt(sp, "c4EF_NeedSync", 0)
		if prev ~= 0 then
			EEex_Sprite_SetLocalInt(sp, "c4EF_SaberKit", 0)
			EEex_Sprite_SetLocalInt(sp, "c4EF_SaberProf", 0)
		end
		return false
	end

	C4EF_Strip(sp)
	EEex_Sprite_SetLocalInt(sp, "c4EF_SaberKit", 0)
	EEex_Sprite_SetLocalInt(sp, "c4EF_SaberProf", 0)
	EEex_Sprite_SetLocalInt(sp, "c4EF_NeedSync", 0)
	if C4EF_MSG then
		if prev == 5 or prev == 6 then Say(sp, C4EF_MSG.sith[4]) else Say(sp, C4EF_MSG.jedi[4]) end
	end
	C4EF_Dbg("stray stripped [uuid=" .. Uid(sp) .. "]")
	return true
end

-- 该不该动手：状态不一致、或者该有的剑不见了。
-- 平时只查该有的 ≤2 把，不再每秒拼 32 次 HasItem 找「不该带的剑」：
-- ForceSync 已经剥掉全部 32 把、只发 want，所以错宗派/错专攻的剑只会在宗派或专攻
-- 变化后出现 —— 那正好命中上面第一段判定 → ForceSync 扫全表算 badProf/badKit 并提示。
-- 稳态（SaberKit / SaberProf 与现状一致且 NeedSync=0）下不再有全表扫描。
local function NeedRepair(sp, kitIdx, kitName, prof)
	if kitIdx ~= EEex_Sprite_GetLocalInt(sp, "c4EF_SaberKit")
		or prof ~= EEex_Sprite_GetLocalInt(sp, "c4EF_SaberProf")
		or EEex_Sprite_GetLocalInt(sp, "c4EF_NeedSync") == 1 then
		return true
	end

	-- 该有的剑不在了（玩家丢掉 / 被别的脚本收走）→ 补回并提示「不可丢弃」
	local weapons = C4EF_Targets(kitName, prof)
	for i = 1, #weapons do
		if not HasSabre(sp, weapons[i]) then return true end
	end

	return false
end

-- 换图/读档、402 巡检都走这里
function C4EF_SyncSprite(sp)
	if not IsParty(sp) then return false end

	local kitIdx, kitName = KitOf(sp)
	if not kitIdx then
		return StripStray(sp)
	end

	local prof = EEex_Sprite_GetLocalInt(sp, "c4EF_Weapon_Proficiency")
	if NeedRepair(sp, kitIdx, kitName, prof) then
		ForceSync(sp, kitIdx, kitName, prof)
	end
	return true
end

--------------------------------------------------
-- 侵蚀度（0..30；头像图标只按 5 档显示）
--------------------------------------------------
-- 旧实现：技能里挂永久 177 → 309 Increment。op177 按 duration 留在身上，
-- 引擎每 tick 重新解码 EFF，于是侵蚀度每秒涨好几次、一路冲过 29；
-- 而图标脚本只认 1..29（没有 >29 的分支），所以图标永远不出现。
-- 现在技能里的 402 回调是唯一写入口，数值每次施法只变一次。
local EROSION_VAR = "c4EF_Erosion_Stat"
local EROSION_ICON_VAR = "c4EF_Erosion_Icon"
local EROSION_MAX = 29         -- 读档时的钳位（30 是堕落线，运行时能到 30）
local EROSION_FALL = 30        -- alignment_change.baf 的堕落阈值（不能钳在 29，否则永远堕落不了）

-- 图标只做 5 档：statdesc.2da 是所有 mod 共享的表，`142` 的 id 还按行号取图，
-- 我们一家占 29 行会把后面的 mod 挤掉（见 lib/protrait_icon.tpa）。
-- 精确数值改由 SayErosion 在每次变化时打到消息栏，图标只表示「现在有多严重」。
local EROSION_TIERS = { 5, 10, 15, 20 }   -- 1-5 / 6-10 / 11-15 / 16-20 / 21以上

local function ErosionTier(v)
	if v <= 0 then return 0 end
	for i = 1, #EROSION_TIERS do
		if v <= EROSION_TIERS[i] then return i end
	end
	return #EROSION_TIERS + 1
end

-- 老档身上遗留的「递增泵」：永久 177 的 resource 就是这些 EFF
local EROSION_PUMPS = {
	"c4efES0", "c4efES1", "c4efES2", "c4efES3", "c4efES4", "c4efES5", "c4efES-1",
}

-- 按 resource 清效果（321 Type=0 = 任意 timing）；只清 177 本身，EFF 内容不看
local function StripByRes(sp, res)
	if not sp then return end
	pcall(EEex_GameObject_ApplyEffect, sp, {
		effectID = 321, targetType = 1, res = res,
		durationType = 0, duration = 0, dwFlags = 0,
	})
end

-- 消息栏播报：「名字：侵蚀度上升 2（当前 7）」
-- 三段固定文字是 tlk 里的 strref（C4EFStr.lua 的表），名字与数字在 Lua 里拼。
--
-- 走原版消息通道 CMessageDisplayText：它的 m_name / m_text 是 **CString**（不是 strref），
-- 所以能放运行时拼出来的数字，名字还带角色配色，看起来和原生提示一样。
-- （EEex_Sprite_DisplayTextRef 用的是 CMessageDisplayTextRef，m_text 是 strref，做不到；
--   Infinity_DisplayString 能显示但只是纯文本行，没有「谁：」的格式。）
-- 构造写法抄 bg-eeex-buffbot 的 BfBotCor.lua（那边已实测 v1.3.1 可用）：
-- CString 由 EEex_RunWithStackManager 在栈上造，名字直接传 sprite.m_sName。
local MSG_TEXT_COLOR = 0xBED7D7   -- 与 EEex_Sprite_DisplayTextRef 默认文字色一致

local function SayNamed(sp, text)
	if not (EEex_NewUD and EEex_RunWithStackManager) then return false end
	if not (EngineGlobals and EngineGlobals.g_pBaldurChitin) then return false end
	local handler = EngineGlobals.g_pBaldurChitin.m_cMessageHandler
	if not handler then return false end
	local ok = pcall(function()
		local id = sp.m_id
		local nameColor = CVidPalette.RANGE_COLORS:get(sp.m_baseStats.m_colors:get(2))
		local msg = EEex_NewUD("CMessageDisplayText")
		EEex_RunWithStackManager({
			{ name = "text", struct = "CString", constructor = { args = { text } } },
		}, function(manager)
			msg:Construct(sp.m_sName, manager:getUD("text"),
				nameColor, MSG_TEXT_COLOR, -1, id, id)
		end)
		msg.m_overHead = 0   -- 0 = 进消息栏（1 = 悬浮在角色头上）
		handler:AddMessage(msg, false)
	end)
	return ok
end

local function SayErosion(sp, delta, v)
	local t = C4EF_MSG_EROSION
	if not t or not Infinity_FetchString then return end
	local function word(ref)
		local ok, s = pcall(Infinity_FetchString, ref)
		if ok and type(s) == "string" then return s end
		return nil
	end
	local verb = word((delta > 0) and t.up or t.down)
	local now = word(t.now)
	if not verb or not now then return end
	local d = delta
	if d < 0 then d = -d end
	local line = verb .. " " .. tostring(d) .. "（" .. now .. " " .. tostring(v) .. "）"

	-- 先试原版消息通道；EEex 版本不带这些函数时退回纯文本行（名字自己拼）
	if SayNamed(sp, line) then return end
	local name = "?"
	if EEex_Sprite_GetName then
		local ok, n = pcall(EEex_Sprite_GetName, sp)
		if ok and type(n) == "string" and n ~= "" then name = n end
	end
	pcall(Infinity_DisplayString, name .. "：" .. line)
end

-- 只在与变量记录不同的时候才施放（c4efEI0 清空，c4efEI1..5 表示 5 档）
local function RefreshErosionIcon(sp, v)
	local want = ErosionTier(v)
	if EEex_Sprite_GetLocalInt(sp, EROSION_ICON_VAR) == want then return end
	Cast(sp, "c4efEI" .. want)
	EEex_Sprite_SetLocalInt(sp, EROSION_ICON_VAR, want)
end

-- 只有绝地（JediA..D）记侵蚀度：西斯没有图标、也不需要这个数，
-- 旧脚本对西斯是「见到非 0 就归零」，这里保持一致。
local function IsErosionKit(sp)
	local idx = KitOf(sp)
	return idx ~= nil and idx <= 4
end

-- 运行期增量：0..30（30 留给堕落判定；图标按 5 档取，精确值走消息栏）
local function ErosionAdd(sp, delta)
	if not IsParty(sp) then return false end
	if not IsErosionKit(sp) then return false end
	local old = EEex_Sprite_GetLocalInt(sp, EROSION_VAR)
	local v = old + delta
	if v < 0 then v = 0 end
	if v > EROSION_FALL then v = EROSION_FALL end
	if v == old then
		-- 已经贴在 0 / 30 上：不写值、不播报（否则「侵蚀度上升 0」会刷屏）
		C4EF_Dbg("erosion " .. tostring(delta) .. " -> " .. tostring(v) .. "（已到边界） [uuid=" .. Uid(sp) .. "]")
		return true
	end
	EEex_Sprite_SetLocalInt(sp, EROSION_VAR, v)
	RefreshErosionIcon(sp, v)
	SayErosion(sp, v - old, v)
	C4EF_Dbg("erosion " .. tostring(delta) .. " -> " .. tostring(v) .. " [uuid=" .. Uid(sp) .. "]")
	return true
end

-- 读档/换图：先清老档的递增泵，再把被旧 bug 泵大的值压回 29。
-- 西斯不记这个数（旧脚本也是见到非 0 就归零），直接清零并收图标。
function C4EF_SyncErosion(sp)
	if not IsParty(sp) then return false end
	for i = 1, #EROSION_PUMPS do StripByRes(sp, EROSION_PUMPS[i]) end

	if not IsErosionKit(sp) then
		EEex_Sprite_SetLocalInt(sp, EROSION_VAR, 0)
		RefreshErosionIcon(sp, 0)
		return true
	end

	local v = EEex_Sprite_GetLocalInt(sp, EROSION_VAR)
	if v < 0 then v = 0 end
	if v > EROSION_MAX then v = EROSION_MAX end
	EEex_Sprite_SetLocalInt(sp, EROSION_VAR, v)
	RefreshErosionIcon(sp, v)
	return true
end

--------------------------------------------------
-- 七型剑式（状态机整体在 Lua；BCS 侧的 16 段已删）
--------------------------------------------------
-- 旧实现：9 个启动块（按等级分档武装计时器）+ 6 个还原块 + 1 个兜底，共 16 段观察者鸟脚本。
-- 现在两个状态量都由 Lua 写：
--   c4EF_Jedi_Style_Form7  0/1        「七型进行中」
--   c4EF_Form7Start        ticks      本场开始时刻（Infinity_GetGameTicks；ticks/秒 = 30 × 帧率）
-- 入口 c4efJj7- 挂 402 → C4EFJS0 开一场；读档与每秒 SabF 巡检都走 C4EF_SyncForm7。
-- 时长 = 6 + 6*档位（18–19 级 12 秒 … 34 级以上 60 秒），另有 120 秒硬上限。
local FORM7_VAR = "c4EF_Jedi_Style_Form7"
local FORM7_START = "c4EF_Form7Start"
local FORM7_CAP = 120
local FORM7_BANDS = { 20, 22, 24, 26, 28, 30, 32, 34 }
-- 引擎时钟的 ticks/秒 = 30 × 帧率，不是固定毫秒：
--   Infinity_GetGameTicks() = 2 × TIMER_UPDATES_PER_SECOND × m_gameTime，
--   m_gameTime 固定 15 Hz，TIMER_UPDATES_PER_SECOND 跟「Program Options / Maximum Frame Rate」走。
-- 所以 30 fps → 900、60 fps → 1800。写死 1000 在 30 fps 偏长 11%，
-- 60 fps 下只剩 0.55 倍时长（七型会提前还原）。比例由 Form7Tps() 按配置读，别写死。
local FORM7_TPS_FALLBACK = 900   -- 30 fps 的引擎默认值

local function IsJediKit(kitName)
	return kitName == "JediA" or kitName == "JediB" or kitName == "JediC" or kitName == "JediD"
end

-- 当前等级对应的七型时长（秒）
local function Form7Duration(sp)
	for i = 1, #FORM7_BANDS do
		if HasTrigger(sp, "LevelLT(Myself," .. FORM7_BANDS[i] .. ")") then
			return 6 + i * 6
		end
	end
	return 60
end

local function NowTicks()
	if not Infinity_GetGameTicks then return nil end
	local ok, t = pcall(Infinity_GetGameTicks)
	if ok and t then return t end
	return nil
end

-- ticks/秒：读「Maximum Frame Rate」→ 30 × fps；读不到按 30 fps（900）。
-- 不要拿 Infinity_GetClockTicks()（SDL 真实毫秒）反推：游戏时钟在 60 fps 下比真实时间快一倍。
local function Form7Tps()
	local fps
	if type(Infinity_GetINIString) == "function" then
		local ok, v = pcall(Infinity_GetINIString, "Program Options", "Maximum Frame Rate", "30")
		if ok then fps = tonumber(v) end
	end
	if not fps or fps < 1 or fps > 500 then return FORM7_TPS_FALLBACK end
	return 30 * fps
end

local function ClearForm7(sp)
	EEex_Sprite_SetLocalInt(sp, FORM7_VAR, 0)
	EEex_Sprite_SetLocalInt(sp, FORM7_START, 0)
end

-- 收掉七型：先清状态再施放还原法术（法术只负责换帽子 / 写 Jedi_Style / 提示）
local function RestoreForm7(sp)
	local style = EEex_Sprite_GetLocalInt(sp, "c4EF_Jedi_Style")
	if not style or style < 1 or style > 6 then style = 1 end
	ClearForm7(sp)
	Cast(sp, "c4efJj7" .. style)
	C4EF_Dbg("form7 end -> style " .. tostring(style) .. " [uuid=" .. Uid(sp) .. "]")
end

-- 读档（fromLoad=true，顺带清老档的 177 写入者）与每秒巡检共用
function C4EF_SyncForm7(sp, fromLoad)
	if not IsParty(sp) then return false end
	local _, kitName = KitOf(sp)
	if not kitName or not IsJediKit(kitName) then return false end

	if fromLoad then
		-- 老档遗留的「每 tick 写 1/0」的 177 写入者，留着会盖掉 Lua 的判断
		StripByRes(sp, "c4efJj7Y")
		StripByRes(sp, "c4efJj7Z")
	end

	local f7 = EEex_Sprite_GetLocalInt(sp, FORM7_VAR)
	local hat7 = HasTrigger(sp, 'HasItemEquiped("c4efJj7",Myself)')

	if f7 == 1 then
		if not hat7 then
			-- 手动切到别的剑式 / 帽子被拿走：只清状态，不还原（否则会把帽子抢回来）
			ClearForm7(sp)
			return true
		end
		local now = NowTicks()
		local start = EEex_Sprite_GetLocalInt(sp, FORM7_START)
		local dur = Form7Duration(sp)
		if dur > FORM7_CAP then dur = FORM7_CAP end
		if not now or not start or start <= 0 or now < start then
			RestoreForm7(sp)          -- 没有起点（老档 / 异常）按到期处理
		elseif (now - start) >= dur * Form7Tps() then
			RestoreForm7(sp)
		end
	elseif hat7 then
		-- 戴着七型帽但状态是 0：入口 402 还没跑到（或老档）——在这里武装
		local now = NowTicks()
		if now then
			EEex_Sprite_SetLocalInt(sp, FORM7_VAR, 1)
			EEex_Sprite_SetLocalInt(sp, FORM7_START, now)
			C4EF_Dbg("form7 start [uuid=" .. Uid(sp) .. "]")
		end
	end
	return true
end

-- 402 回调（函数名必须 ≤8 字符且全大写）
-- C4EFSYNC：宗派标识法术、专攻/精通法术、巡检法术 c4efSabF → 光剑同步 + 七型 + 剑式菜单 + HLA 对账
-- C4EFJJ  ：宗派标识法术 c4efId1..6 → 剑式切换菜单对账
-- C4EFER* ：侵蚀度增量/归零（安装期按 erosion_value 挂到各技能上）
--
-- HLA 也放进每秒巡检：AddKit 会抹掉上一宗派发放的 HLA，而 kit_upgrade 的
-- ActionOverride(AddKit) 排在玩家动作队列上、紧随其后的 c4efIdN 是鸟当场执行的，
-- 402 可能比 AddKit 先跑到（看到旧宗派就什么都不补）。只靠 402 会漏，靠读档又太晚。
-- 剑式菜单同理：点一次就用完（一日一次），不靠巡检的话切一次就再也切不了。
function C4EFSYNC(op402, sprite)
	if not sprite then return end
	C4EF_SyncSprite(sprite)
	C4EF_SyncForm7(sprite)
	C4EF_SyncStyleMenu(sprite)
	C4EF_SyncHLA(sprite)
end

-- 七型入口/堕落：402 把状态写进 Lua（不再用 177 包装 187）
function C4EFJS0(op402, sprite)
	if not sprite then return end
	local _, kitName = KitOf(sprite)
	if not kitName or not IsJediKit(kitName) then return end
	StripByRes(sprite, "c4efJj7Y")
	StripByRes(sprite, "c4efJj7Z")
	EEex_Sprite_SetLocalInt(sprite, FORM7_VAR, 1)
	EEex_Sprite_SetLocalInt(sprite, FORM7_START, NowTicks() or 0)
	C4EF_Dbg("form7 enter [uuid=" .. Uid(sprite) .. "]")
end

function C4EFJS1(op402, sprite)
	if not sprite then return end
	StripByRes(sprite, "c4efJj7Y")
	StripByRes(sprite, "c4efJj7Z")
	ClearForm7(sprite)
end

function C4EFJJ(op402, sprite)
	if not sprite then return end
	C4EF_SyncStyleMenu(sprite)
	-- AddKit 会把「上一个宗派」的技能一起抹掉，而 HLA 表是全宗派共用的 →
	-- 换宗派后立刻补一次，别等到下次读档/换图。
	C4EF_SyncHLA(sprite)
end

-- 增量回调：资源名按 erosion_value 的绝对值区分（-1 用 C4EFERM）
function C4EFERM(op402, sprite) ErosionAdd(sprite, -1) end
function C4EFER1(op402, sprite) ErosionAdd(sprite, 1) end
function C4EFER2(op402, sprite) ErosionAdd(sprite, 2) end
function C4EFER3(op402, sprite) ErosionAdd(sprite, 3) end
function C4EFER4(op402, sprite) ErosionAdd(sprite, 4) end
function C4EFER5(op402, sprite) ErosionAdd(sprite, 5) end

-- 归零：c4efES0（堕落/救赎/图标清理的旧调用点都还在用这个法术）
function C4EFER0(op402, sprite)
	if not IsParty(sprite) then return end
	EEex_Sprite_SetLocalInt(sprite, EROSION_VAR, 0)
	RefreshErosionIcon(sprite, 0)
end

-- 换图/读档后校正一次（光剑 → 剑式菜单 → HLA 对账 → 侵蚀度）
if EEex_Sprite_AddLoadedListener then
	pcall(EEex_Sprite_AddLoadedListener, function(sprite)
		if not sprite then return end
		C4EF_SyncSprite(sprite)
		C4EF_SyncForm7(sprite, true)
		C4EF_SyncStyleMenu(sprite)
		C4EF_SyncHLA(sprite)
		C4EF_SyncErosion(sprite)
	end)
end