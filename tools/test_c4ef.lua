-- 永恒原力 · M_C4EF.lua 离线单测（不需要游戏）
--
-- 用桩顶替 EEex API，加载真实的 lua/M_C4EF.lua，断言：
--   1. 光剑表 32 条、宗派名合法、按 prof 精确匹配
--   2. 老档（c4EF_CurrentKit 缺失）也能靠 Kit(Myself,xxx) 探到宗派并把剑发回来
--   3. 探针结论优先于 c4EF_CurrentKit 变量
--   4. 非队友 / 非本宗派：不该动手的情况
--   5. 增量：已同步时不动；NeedSync=1 强制重来
--   6. 剑丢了自动补回（「不可丢弃」提示）；错误专攻/错误宗派提示
--   7. 换宗派不报「错误宗派」；非光剑宗派带剑会被收走
--   8. load 回调接线（光剑 + 剑式菜单 + HLA 对账）
--   9. 剑式切换菜单：等级 → 菜单型，已对就不再发；西斯清空
--  10. HLA 对账：登记/补发/错宗派不处理/706 光环
--  11. 侵蚀度：读档清旧递增泵、clamp 29、增量/归零、西斯不记、非队友不动
--  12. 七型：Lua 状态机（武装/按等级到期/中途切走只清标记/入口与堕落 402）
--  13. 每秒巡检只查目标剑（稳态不再扫全表 32 把）
--
-- 两个运行时都要 0 failure：
--   C:\tools\lua-5.2.4_Win64_bin\lua52.exe  <本文件>
--   scripts\luajit-host\bin\Debug\net9.0\luajit-host.exe <本文件>

local here = (debug.getinfo(1, "S").source or ""):gsub("^@", "")
local dir = here:match("^(.*)[/\\][^/\\]*$") or "."
local MOD_LUA = dir .. "/../c4EternalForce/lua/M_C4EF.lua"

local fails = 0
local function ok(cond, msg)
	if cond then
		print("  ok   " .. msg)
	else
		fails = fails + 1
		print("  FAIL " .. msg)
	end
end

--------------------------------------------------
-- 桩
--------------------------------------------------

local calls = {}    -- applyEffect
local msgs = {}     -- DisplayTextRef
local casts = {}    -- ReallyForceSpellRES
local hasItemEvals = 0   -- HasItem 触发器求值次数（每秒巡检开销的量度）
local loadedCb = nil

EEex_Active = true

local function NewSprite(opts)
	opts = opts or {}
	return {
		kit = opts.kit,
		slot = opts.slot,
		level = opts.level,
		aura = opts.aura,
		vars = opts.vars or {},
		items = opts.items or {},
		equipped = opts.equipped or {},
		known = opts.known or {},
		usable = opts.usable,
		-- CMessageDisplayText 通道要用到的精灵字段
		m_id = opts.m_id or 0x42,
		m_sName = opts.name or "测试者",
		m_baseStats = { m_colors = { get = function(self, i) return 0 end } },
	}
end

EEex_Sprite_GetCharacterIndex = function(sp) return sp.slot end

-- 队伍头像位（0..5）；只在测试转交光剑时填充
local portraits = {}
EEex_Sprite_GetInPortrait = function(i) return portraits[i] end

EEex_Sprite_GetLocalInt = function(sp, k)
	local v = sp.vars[k]
	if v == nil then return 0 end
	return v
end

EEex_Sprite_SetLocalInt = function(sp, k, v) sp.vars[k] = v end

EEex_Sprite_GetUUID = function(sp) return 0x11 end

EEex_Sprite_DisplayTextRef = function(sp, strref)
	msgs[#msgs + 1] = strref
end

-- 安装期生成的 strref 表（真实环境里由 C4EFStr.lua 提供）
C4EF_MSG = nil
Infinity_DoFile = function(name)
	if name == "C4EFStr" then
		C4EF_MSG = { jedi = { 11, 12, 13, 14 }, sith = { 21, 22, 23, 24 } }
		C4EF_MSG_EROSION = { up = 31, down = 32, now = 33 }
	end
end

-- 侵蚀度播报的兜底通道（EEex 消息通道不可用时走这里）
EEex_Sprite_GetName = function(sp) return sp.name or "测试者" end
Infinity_FetchString = function(ref)
	local t = { [31] = "侵蚀度上升", [32] = "侵蚀度下降", [33] = "当前" }
	return t[ref] or ("<strref " .. tostring(ref) .. ">")
end

-- 主通道：CMessageDisplayText（m_name / m_text 是 CString，能放动态数字）。
-- stub 只记录「名字|正文|overHead」，真实构造写法见 M_C4EF.lua 的 SayNamed。
local named = {}
EEex_NewUD = function(cls)
	local o = { __cls = cls }
	function o:Construct(name, text, nameColor, textColor, marker, caller, target)
		o.__name = name
		o.__text = text and text.__cstring or nil
		o.__colors = tostring(nameColor) .. "/" .. tostring(textColor)
		o.__marker = marker
		o.__target = target
	end
	return o
end
EEex_RunWithStackManager = function(entries, fn)
	local mgr = {}
	function mgr:getUD(name)
		for i = 1, #entries do
			if entries[i].name == name then
				return { __cstring = entries[i].constructor.args[1] }
			end
		end
	end
	return fn(mgr)
end
CVidPalette = { RANGE_COLORS = { get = function(self, i) return 0 end } }
EngineGlobals = { g_pBaldurChitin = { m_cMessageHandler = {
	AddMessage = function(self, msg, x)
		named[#named + 1] = tostring(msg.__name) .. "|" .. tostring(msg.__text) ..
			"|over=" .. tostring(msg.m_overHead)
	end,
} } }

EEex_Action_ExecuteResponseStringOnAIBaseInstantly = function(str, sp)
	local res = str:match('^ReallyForceSpellRES%("([^"]+)",Myself%)$')
	casts[#casts + 1] = res or str
	return true
end

-- 只认模块里用到的几种触发器
-- Kit() 的参数是 KIT.IDS 符号（c4JediA…），不是显示名 "JediA"：
-- 传错符号时引擎解析不出 kit，这里同样抛错，免得测试替真实环境"兜住"这个 bug。
local C4EF_KIT_IDS = {
	c4JediA = "JediA", c4JediB = "JediB", c4JediC = "JediC", c4JediD = "JediD",
	c4SithA = "SithA", c4SithB = "SithB",
}
EEex_Trigger_EvalConditionalStringAsAIBase = function(cond, sp)
	local kit = cond:match("^Kit%(Myself,(%w+)%)$")
	if kit then
		local name = C4EF_KIT_IDS[kit]
		if not name then error("Kit symbol not in KIT.IDS: " .. kit) end
		return name == sp.kit
	end

	local lv = cond:match("^LevelLT%(Myself,(%d+)%)$")
	if lv then return (sp.level or 1) < tonumber(lv) end

	local item = cond:match('^HasItem%("([^"]+)",Myself%)$')
	if item then
		hasItemEvals = hasItemEvals + 1
		for i = 1, #sp.items do
			if sp.items[i] == item then return true end
		end
		return false
	end

	local equipped = cond:match('^HasItemEquiped%("([^"]+)",Myself%)$')
	if equipped then
		for i = 1, #(sp.equipped or {}) do
			if sp.equipped[i] == equipped then return true end
		end
		return false
	end

	local known = cond:match('^HaveKnownSpellRES%("([^"]+)"%)$')
	if known then
		for i = 1, #sp.known do
			if sp.known[i] == known then return true end
		end
		return false
	end

	-- HaveSpellRES = 已记忆且还有次数；先天能力点一次就用完（书里还在，但不可用）
	local usable = cond:match('^HaveSpellRES%("([^"]+)"%)$')
	if usable then
		local list = sp.usable
		if list == nil then list = sp.known end
		for i = 1, #list do
			if list[i] == usable then return true end
		end
		return false
	end

	if cond == "CheckStat(Myself,1,AURACLEANSING)" then return sp.aura == true end

	return false
end

EEex_GameObject_ApplyEffect = function(sp, args)
	calls[#calls + 1] = { op = args.effectID, res = args.res, sp = sp }
	return true
end

EEex_Sprite_AddLoadedListener = function(cb) loadedCb = cb end

-- 游戏时钟：ticks/秒 = 30 × Maximum Frame Rate（暂停冻结），七型的 Form7Start 用它算时长
local gameTicks = 100000
local fps = 30
Infinity_GetGameTicks = function() return gameTicks end
Infinity_GetINIString = function(section, key, def)
	if section == "Program Options" and key == "Maximum Frame Rate" then return tostring(fps) end
	return def
end
local function Advance(sec) gameTicks = gameTicks + sec * 30 * fps end

local displayed = {}
Infinity_DisplayString = function(s) displayed[#displayed + 1] = s end

--------------------------------------------------
-- 载入真实模块
--------------------------------------------------

dofile(MOD_LUA)
C4EF_DEBUG = false   -- 模块里默认开着面包屑；单测静音

local function CountOp(op)
	local n = 0
	for i = 1, #calls do
		if calls[i].op == op then n = n + 1 end
	end
	return n
end

local function Given()
	local out = {}
	for i = 1, #calls do
		if calls[i].op == 122 then out[#out + 1] = calls[i].res end
	end
	table.sort(out)
	return out
end

local function Joined(t)
	return table.concat(t, ",")
end

local function Msgs()
	local out = {}
	for i = 1, #msgs do out[i] = tostring(msgs[i]) end
	return table.concat(out, ",")
end

local function Casts()
	return table.concat(casts, ",")
end

local function Displays()
	return table.concat(displayed, " | ")
end

local function Named()
	return table.concat(named, " | ")
end

local function Reset()
	calls = {}
	msgs = {}
	casts = {}
	displayed = {}
	named = {}
	hasItemEvals = 0
end

--------------------------------------------------
-- 1. 光剑表自身
--------------------------------------------------

print("[1] 光剑表")
ok(#C4EF_SABRES == 32, "32 条光剑（" .. tostring(#C4EF_SABRES) .. "）")

local kitSet = {}
for i = 1, #C4EF_KITS do
	local k = C4EF_KITS[i]
	kitSet[(type(k) == "table" and k[1]) or k] = true   -- 写成字符串时让它在这里露馅而不是报错
end
ok(C4EF_KITS[1][2] ~= nil and C4EF_KIT_IDS[C4EF_KITS[1][2]] == C4EF_KITS[1][1],
	"C4EF_KITS 的第二列是 KIT.IDS 符号")

local allKitOk = true
for i = 1, #C4EF_SABRES do
	local r = C4EF_SABRES[i]
	if not kitSet[r[2]] or not kitSet[r[3]] then allKitOk = false end
	if type(r[4]) ~= "number" or r[4] == 0 then allKitOk = false end
end
ok(allKitOk, "每条的 kit1/kit2 都在 C4EF_KITS 里、prof 非 0")

ok(#C4EF_Targets("JediB", 1) == 1 and C4EF_Targets("JediB", 1)[1] == "c4efJW1A",
	"JediB prof=1 -> 只发 c4efJW1A")
ok(#C4EF_Targets("JediB", 3) == 2, "JediB prof=3 -> C/D 两把（" ..
	tostring(#C4EF_Targets("JediB", 3)) .. "）")
ok(#C4EF_Targets("JediC", 11) == 1 and C4EF_Targets("JediC", 11)[1] == "c4efJW3A",
	"JediC prof=11 -> 只发 c4efJW3A")
ok(#C4EF_Targets("SithB", 13) == 2, "SithB prof=13 -> SW3C/SW3D 两把")
ok(#C4EF_Targets("JediA", 1) == 0, "学徒没有光剑（0 把）")
ok(#C4EF_Targets("JediB", 0) == 0, "prof=0 时不发剑")

--------------------------------------------------
-- 2. 老档：没有 c4EF_CurrentKit 也能自愈
--------------------------------------------------

print("[2] 老档自愈（c4EF_CurrentKit 缺失）")
Reset()
local sp = NewSprite({
	kit = "JediB", slot = 2, level = 5,
	vars = { ["c4EF_Weapon_Proficiency"] = 1 },   -- 老档：没有 CurrentKit / SaberKit
})
C4EFSYNC(nil, sp)

ok(sp.vars["c4EF_CurrentKit"] == 2, "CurrentKit 被补成 2（JediB）")
ok(sp.vars["c4EF_SaberKit"] == 2, "SaberKit=2")
ok(sp.vars["c4EF_SaberProf"] == 1, "SaberProf=1")
ok(CountOp(112) == 32 and CountOp(123) == 32,
	"剥 32 把（112=" .. CountOp(112) .. " 123=" .. CountOp(123) .. "）")
ok(Joined(Given()) == "c4efJW1A", "发回 c4efJW1A（" .. Joined(Given()) .. "）")
ok(Msgs() == "11", "首次同步给「获得」提示（" .. Msgs() .. "）")

--------------------------------------------------
-- 3. 探针优先于过期变量
--------------------------------------------------

print("[3] 探针优先于过期变量")
Reset()
local sp2 = NewSprite({
	kit = "JediC", slot = 3, level = 13,
	vars = { ["c4EF_CurrentKit"] = 5, ["c4EF_Weapon_Proficiency"] = 11 },  -- 变量谎称 SithA
})
C4EFSYNC(nil, sp2)
ok(sp2.vars["c4EF_CurrentKit"] == 3, "按真实 kit 改写成 3（不是 5）")
ok(Joined(Given()) == "c4efJW3A", "按 JediC+11 发 c4efJW3A（" .. Joined(Given()) .. "）")

--------------------------------------------------
-- 4. 非队友 / 非本宗派
--------------------------------------------------

print("[4] 不该动手的情况")
Reset()
local npc = NewSprite({ kit = "JediB", slot = -1, vars = { ["c4EF_Weapon_Proficiency"] = 1 } })
ok(C4EF_SyncSprite(npc) == false, "非队友返回 false")
ok(#calls == 0 and #msgs == 0, "非队友没有 applyEffect / 提示")

Reset()
local civ = NewSprite({ kit = nil, slot = 1, vars = { ["c4EF_Weapon_Proficiency"] = 1 } })
ok(C4EF_SyncSprite(civ) == false, "不是光剑宗派、也没带剑 -> false")
ok(#calls == 0, "没有 applyEffect")

--------------------------------------------------
-- 5. 增量：已同步不重复剥发；NeedSync 强制重来
--------------------------------------------------

print("[5] 增量与 NeedSync")
Reset()
local sp3 = NewSprite({
	kit = "JediB", slot = 1, level = 3,
	items = { "c4efJW1C", "c4efJW1D" },
	known = { "c4efJj20" },
	vars = {
		["c4EF_Weapon_Proficiency"] = 3,
		["c4EF_CurrentKit"] = 2,
		["c4EF_SaberKit"] = 2,
		["c4EF_SaberProf"] = 3,
		["c4EF_NeedSync"] = 0,
	},
})
ok(C4EF_SyncSprite(sp3) == true, "已同步的队友返回 true")
ok(#calls == 0 and #msgs == 0, "已同步时不剥不发、不提示")

sp3.vars["c4EF_NeedSync"] = 1
ok(C4EF_SyncSprite(sp3) == true, "NeedSync=1 时仍返回 true")
ok(CountOp(112) == 32, "NeedSync 触发一次完整剥离")
ok(sp3.vars["c4EF_NeedSync"] == 0, "NeedSync 被清 0")
ok(Joined(Given()) == "c4efJW1C,c4efJW1D", "按 prof=3 发 C/D（" .. Joined(Given()) .. "）")
ok(#msgs == 0, "剑没丢、也没拿错，所以不提示（" .. Msgs() .. "）")

--------------------------------------------------
-- 6. 丢了自动补回 + 拿错的提示
--------------------------------------------------

print("[6] 丢失补回 / 错误专攻 / 错误宗派")

-- 6a. 同宗派同专攻，剑被人拿走了 -> 补回 + 「不可丢弃」
Reset()
local drop = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = {},
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
ok(C4EF_SyncSprite(drop) == true, "剑丢了要判成需要修复")
ok(CountOp(122) == 1, "补回 1 把")
ok(Msgs() == "12", "给「不可丢弃」提示（" .. Msgs() .. "）")

-- 6b. 同宗派换专攻：旧剑收走 + 「错误专攻」，新剑发出
-- （SaberProf 还是旧值 1 → 状态不符触发 ForceSync 全表扫）
Reset()
local respec = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = { "c4efJW1C", "c4efJW1D", "c4efJW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 3, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
C4EF_SyncSprite(respec)
ok(Joined(Given()) == "c4efJW1C,c4efJW1D", "改成 C/D（" .. Joined(Given()) .. "）")
ok(Msgs() == "13", "给「错误专攻」提示（" .. Msgs() .. "）")

-- 6c. 宗派对但拿了敌对宗派的剑 -> 「错误宗派」
-- （稳态不再扫全表；这个场景由 NeedSync=1 触发 ForceSync 的全表扫描）
Reset()
local stray = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = { "c4efJW1A", "c4efSW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1,
		["c4EF_NeedSync"] = 1 },
})
C4EF_SyncSprite(stray)
ok(Msgs() == "14", "给「错误宗派」提示（" .. Msgs() .. "）")
ok(Joined(Given()) == "c4efJW1A", "自己的剑保留（" .. Joined(Given()) .. "）")

--------------------------------------------------
-- 7. 换宗派 / 非光剑宗派带剑
--------------------------------------------------

print("[7] 换宗派不误报；非光剑宗派收剑")

Reset()
local sw = NewSprite({
	kit = "JediC", slot = 1, level = 13, items = { "c4efJW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
C4EF_SyncSprite(sw)
ok(Joined(Given()) == "c4efJW2A", "换到 JediC 后发 JW2A（" .. Joined(Given()) .. "）")
ok(Msgs() == "11", "换宗派只报「获得」，不报错误宗派（" .. Msgs() .. "）")

Reset()
local noKit = NewSprite({
	kit = nil, slot = 1, level = 5, items = { "c4efSW1A" },
	vars = { ["c4EF_SaberKit"] = 2 },
})
ok(C4EF_SyncSprite(noKit) == true, "非光剑宗派带剑 -> 要动手")
ok(CountOp(112) == 32, "全部收走")
ok(noKit.vars["c4EF_SaberKit"] == 0, "SaberKit 归 0")
ok(Msgs() == "14", "绝地口径的「错误宗派」提示（" .. Msgs() .. "）")

Reset()
local noKitSith = NewSprite({
	kit = nil, slot = 1, level = 5, items = { "c4efSW1A" },
	vars = { ["c4EF_SaberKit"] = 5 },
})
C4EF_SyncSprite(noKitSith)
ok(Msgs() == "24", "西斯口径的提示按上一宗派选（" .. Msgs() .. "）")

--------------------------------------------------
-- 8. load 回调接线
--------------------------------------------------

print("[8] load 回调")
ok(type(loadedCb) == "function", "注册了 EEex_Sprite_AddLoadedListener")
Reset()
if loadedCb then loadedCb(npc) end
ok(#calls == 0 and #msgs == 0 and #casts == 0, "回调里非队友什么都不做")
Reset()
if loadedCb then loadedCb(sp3) end
ok(CountOp(112) == 0 and CountOp(122) == 0 and #casts == 0,
	"回调里已同步的队友不动光剑/不发提示")
ok(CountOp(321) == 9, "清 7 条侵蚀递增泵 + 2 条七型旧写入者（" .. CountOp(321) .. " 条）")

--------------------------------------------------
-- 9. 剑式切换菜单
--------------------------------------------------

print("[9] 剑式切换菜单")

local function MenuCastFor(kit, level, known, usable)
	Reset()
	local s = NewSprite({ kit = kit, slot = 1, level = level, known = known, usable = usable })
	C4EF_SyncStyleMenu(s)
	return Casts()
end

ok(MenuCastFor("JediA", 1) == "c4efJj1R", "JediA 1 级 -> 一型菜单")
ok(MenuCastFor("JediB", 2) == "c4efJj1R", "JediB 2 级 -> 一型菜单")
ok(MenuCastFor("JediB", 3) == "c4efJj2R", "JediB 3 级 -> 二型菜单")
ok(MenuCastFor("JediA", 8) == "c4efJj3R", "JediA 8 级 -> 三型菜单")
ok(MenuCastFor("JediB", 9) == "c4efJj4R", "JediB 9 级 -> 四型菜单")
ok(MenuCastFor("JediB", 13) == "c4efJj5R", "JediB 13 级 -> 五型菜单")
ok(MenuCastFor("JediB", 15) == "c4efJj6R", "JediB 15 级 -> 六型菜单")
ok(MenuCastFor("JediB", 30) == "c4efJj6R", "JediB 30 级仍是六型")
ok(MenuCastFor("JediC", 13) == "c4efJj7R", "JediC -> 七型菜单")
ok(MenuCastFor("JediD", 3) == "c4efJj7R", "JediD（低等级）也是七型菜单")
ok(MenuCastFor("JediB", 9, { "c4efJj40" }) == "", "菜单已经对了就不重复发")
-- 换剑式菜单是一日一次的先天能力：点一次就用完，但法术本身还在书里。
-- 只用 HaveKnownSpellRES 判「还在」→ 切一次之后就再也不发（用户实测就是丢技能）。
ok(MenuCastFor("JediB", 9, { "c4efJj40" }, {}) == "c4efJj4R",
	"菜单在书里但已经用完 -> 重新发一次")
ok(MenuCastFor("JediD", 26, { "c4efJj70" }, { "c4efJj70" }) == "",
	"七型菜单还能点 -> 不动")
ok(MenuCastFor("SithB", 20, { "c4efJj70" }) == "c4efJj0R", "西斯带着菜单 -> 清空")
ok(MenuCastFor("SithB", 20) == "", "西斯没有菜单 -> 什么都不做")
ok(MenuCastFor(nil, 9) == "", "不是剑式宗派 -> 不处理")

Reset()
ok(C4EF_SyncStyleMenu(NewSprite({ kit = "JediB", slot = -1, level = 9 })) == false,
	"非队友返回 false")
ok(#casts == 0, "非队友不施放")

--------------------------------------------------
-- 10. HLA 对账
--------------------------------------------------

print("[10] HLA 对账")

local function HLA(kit, known, vars, aura)
	Reset()
	local s = NewSprite({ kit = kit, slot = 1, level = 20, known = known, vars = vars or {}, aura = aura })
	C4EF_SyncHLA(s)
	return Casts()
end

ok(HLA("JediC", { "c4ef602" }) == "c4ef602Y", "大师学会 602 但没登记 -> 登记")
ok(HLA("JediC", {}, { ["c4EF_Learned_602"] = 1 }) == "c4ef602Z",
	"登记过但法术没了 -> 补发")
ok(HLA("JediC", { "c4ef602" }, { ["c4EF_Learned_602"] = 1 }) == "", "两样都对 -> 不动")
ok(HLA("JediC", { "c4ef606A" }) == "c4ef606Y", "606 的已知法术是 c4ef606A")
ok(HLA("JediC", { "c4ef707" }) == "", "绝地大师不处理 7xx")
ok(HLA("SithB", { "c4ef702" }) == "c4ef702Y", "西斯大君处理 7xx")
ok(HLA("SithB", { "c4ef602" }) == "", "西斯大君不处理 6xx")
ok(HLA("JediB", { "c4ef602" }) == "", "武士不处理 HLA")
ok(HLA("SithB", {}, { ["c4EF_Learned_706"] = 1 }, false) == "c4ef706Z",
	"登记过 706 但没有光环效果 -> 重新施放")
ok(HLA("SithB", {}, { ["c4EF_Learned_706"] = 1 }, true) == "",
	"光环效果还在 -> 不动 706")
ok(HLA("JediC", {}, { ["c4EF_Learned_706"] = 1 }, false) == "",
	"不是西斯大君 -> 不碰 706")

Reset()
ok(C4EF_SyncHLA(NewSprite({ kit = "SithB", slot = -1, known = { "c4ef702" } })) == false,
	"非队友返回 false")
ok(#casts == 0, "非队友不施放")

-- 换宗派的 402 回调必须顺手补 HLA（AddKit 会抹掉上一宗派的技能）
Reset()
local afterKit = NewSprite({
	kit = "JediD", slot = 1, level = 20, known = { "c4efJj70" },
	vars = { ["c4EF_Learned_604"] = 1 },
})
C4EFJJ(nil, afterKit)
ok(Casts() == "c4ef604Z", "换宗派后立刻补回被抹掉的 HLA（" .. Casts() .. "）")

-- 每秒巡检（c4efSabF → C4EFSYNC）也要对账：AddKit 排在玩家动作队列上，
-- 紧随其后的 c4efIdN 可能先跑到，只靠 402 会漏。
local function GivenOp(op)
	local out = {}
	for i = 1, #calls do
		if calls[i].op == op then out[#out + 1] = calls[i].res end
	end
	table.sort(out)
	return table.concat(out, ",")
end

Reset()
local burst = NewSprite({
	kit = "JediD", slot = 1, level = 26, known = { "c4efJj70" },
	vars = {
		["c4EF_Learned_604"] = 1, ["c4EF_Learned_605"] = 1,
		["c4EF_Jedi_Master"] = 1, ["c4EF_Jedi_Enlightened"] = 1,
	},
})
C4EFSYNC(nil, burst)
ok(Casts() == "c4ef604Z,c4ef605Z",
	"每秒巡检补回被 AddKit 抹掉的 HLA（" .. Casts() .. "）")
ok(GivenOp(171) == "" and GivenOp(172) == "",
	"601/603 是 AP_ 标记，不该往法术书里塞（171=" .. GivenOp(171) .. " 172=" .. GivenOp(172) .. "）")
ok(CountOp(321) == 0, "补书不重放效果，不需要 321 清 177（321=" .. CountOp(321) .. "）")

-- 旧版本（有 bug 的那版）用 171 把 601/603/701 塞进了书里，特技栏多出点了没反应的按钮
Reset()
local burst2 = NewSprite({
	kit = "JediD", slot = 1, level = 26,
	known = { "c4efJj70", "c4ef604", "c4ef605", "c4ef601", "c4ef603" },
	vars = { ["c4EF_Learned_604"] = 1, ["c4EF_Learned_605"] = 1,
		["c4EF_Jedi_Master"] = 1, ["c4EF_Jedi_Enlightened"] = 1 },
})
C4EFSYNC(nil, burst2)
ok(Casts() == "", "HLA 都在 -> 不补（" .. Casts() .. "）")
ok(GivenOp(172) == "c4ef601,c4ef603",
	"误入法术书的标记法术用 172 收掉（" .. GivenOp(172) .. "）")
ok(GivenOp(171) == "", "不再用 171 往书里塞标记（171=" .. GivenOp(171) .. "）")

Reset()
local sithLord = NewSprite({
	kit = "SithB", slot = 1, level = 26, known = { "c4efJj70" },
	vars = { ["c4EF_Learned_702"] = 1, ["c4EF_Sith_Master"] = 1 },
})
C4EFSYNC(nil, sithLord)
ok(Casts():find("c4ef702Z", 1, true) ~= nil, "西斯大君同理补 702（" .. Casts() .. "）")
ok(GivenOp(171) == "" and GivenOp(172) == "",
	"西斯大君也不往书里塞 701（171=" .. GivenOp(171) .. "）")

Reset()
local pending = NewSprite({
	kit = "JediB", slot = 1, level = 9, known = { "c4efJj10" },
	vars = { ["c4EF_Jedi_Master"] = 1 },
})
C4EFSYNC(nil, pending)
ok(Casts() == "c4efJj4R" and GivenOp(171) == "" and GivenOp(172) == "",
	"武士不碰标记法术（" .. Casts() .. "）")

-- 剑式菜单也走每秒巡检：用完（或干脆丢了）的时候 1 秒内自动还回来
Reset()
local noMenu = NewSprite({ kit = "JediD", slot = 1, level = 26, known = {} })
C4EFSYNC(nil, noMenu)
ok(Casts() == "c4efJj7R", "每秒巡检补回剑式菜单（" .. Casts() .. "）")

--------------------------------------------------
-- 11. 侵蚀度（Lua 单一写入者）
--------------------------------------------------

print("[11] 侵蚀度")

-- 读档：清 7 条旧递增泵，把被旧 bug 泵大的值压回 29，并换成第 5 档图标
Reset()
local jedi = NewSprite({ kit = "JediB", slot = 1, level = 12,
	vars = { ["c4EF_Erosion_Stat"] = 200, ["c4EF_Erosion_Icon"] = 200 } })
ok(C4EF_SyncErosion(jedi) == true, "读档同步返回 true")
ok(jedi.vars["c4EF_Erosion_Stat"] == 29, "老档 200 -> clamp 29（" ..
	tostring(jedi.vars["c4EF_Erosion_Stat"]) .. "）")
ok(jedi.vars["c4EF_Erosion_Icon"] == 5, "图标变量记成档位 5（" ..
	tostring(jedi.vars["c4EF_Erosion_Icon"]) .. "）")
ok(CountOp(321) == 7, "清了 7 条旧递增泵（" .. CountOp(321) .. "）")
ok(Casts() == "c4efEI5", "施放第 5 档图标（" .. Casts() .. "）")

Reset()
C4EF_SyncErosion(jedi)
ok(Casts() == "", "数值和图标已经一致 -> 不重复施放")

-- 增量：5 -> 6 跨档（1-5 档 -> 6-10 档），消息栏报精确值
Reset()
jedi.vars["c4EF_Erosion_Stat"] = 5
jedi.vars["c4EF_Erosion_Icon"] = 1
C4EFER1(nil, jedi)
ok(jedi.vars["c4EF_Erosion_Stat"] == 6, "C4EFER1 +1 -> 6")
ok(Casts() == "c4efEI2", "跨档换图标 2（" .. Casts() .. "）")
ok(Named() == "测试者|侵蚀度上升 1（当前 6）|over=0",
	"CMessageDisplayText 播报（名字 + 正文分开传）" .. Named())
ok(Displays() == "", "走原版通道时不再打纯文本行（" .. Displays() .. "）")

-- EEex 上没有消息通道时退回 Infinity_DisplayString（名字自己拼）
Reset()
local savedGlobals = EngineGlobals
EngineGlobals = nil
jedi.vars["c4EF_Erosion_Stat"] = 6
jedi.vars["c4EF_Erosion_Icon"] = 2
C4EFER1(nil, jedi)
ok(Named() == "", "没有消息通道 -> 不构造 CMessageDisplayText")
ok(Displays() == "测试者：侵蚀度上升 1（当前 7）", "退回纯文本行（" .. Displays() .. "）")
EngineGlobals = savedGlobals

-- 同一档内：图标不换，但消息照报
Reset()
jedi.vars["c4EF_Erosion_Stat"] = 6
jedi.vars["c4EF_Erosion_Icon"] = 2
C4EFER1(nil, jedi)
ok(Casts() == "", "同档不重发图标")
ok(Named() == "测试者|侵蚀度上升 1（当前 7）|over=0", "同档也播报（" .. Named() .. "）")

-- 0 以下钳住：值不动就不播报
Reset()
jedi.vars["c4EF_Erosion_Stat"] = 0
jedi.vars["c4EF_Erosion_Icon"] = 0
C4EFERM(nil, jedi)
ok(jedi.vars["c4EF_Erosion_Stat"] == 0, "0 - 1 钳在 0，不会变负")
ok(Casts() == "", "图标本来就是 0 -> 不重复清")
ok(Displays() == "" and Named() == "", "没变就不播报（" .. Displays() .. "/" .. Named() .. "）")

-- 各档增量：0 -> 2 -> 5 -> 9 -> 14，档位 1 / 1 / 2 / 3
Reset()
jedi.vars["c4EF_Erosion_Stat"] = 0
jedi.vars["c4EF_Erosion_Icon"] = 0
C4EFER2(nil, jedi)
C4EFER3(nil, jedi)
C4EFER4(nil, jedi)
C4EFER5(nil, jedi)
ok(jedi.vars["c4EF_Erosion_Stat"] == 14, "2+3+4+5 = 14（" ..
	tostring(jedi.vars["c4EF_Erosion_Stat"]) .. "）")
ok(Casts() == "c4efEI1,c4efEI2,c4efEI3", "按档换图标（" .. Casts() .. "）")
ok(#named == 4, "四次变化各播报一次（" .. tostring(#named) .. "）")

-- 5 档的颜色/条数：20->21 是最后一档
Reset()
jedi.vars["c4EF_Erosion_Stat"] = 20
jedi.vars["c4EF_Erosion_Icon"] = 4
C4EFER1(nil, jedi)
ok(jedi.vars["c4EF_Erosion_Icon"] == 5, "20 -> 21 进第 5 档")
ok(Casts() == "c4efEI5", "第 5 档图标（" .. Casts() .. "）")

-- 30 是堕落线：不能钳在 29，否则永远堕落不了
Reset()
jedi.vars["c4EF_Erosion_Stat"] = 27
jedi.vars["c4EF_Erosion_Icon"] = 5
C4EFER5(nil, jedi)
ok(jedi.vars["c4EF_Erosion_Stat"] == 30, "27 + 5 钳在 30（" ..
	tostring(jedi.vars["c4EF_Erosion_Stat"]) .. "）")
ok(Casts() == "", "已经第 5 档 -> 图标不重发")
ok(Named() == "测试者|侵蚀度上升 3（当前 30）|over=0", "按实际增量播报（" .. Named() .. "）")

-- 归零回调（c4efES0 → 402）
Reset()
C4EFER0(nil, jedi)
ok(jedi.vars["c4EF_Erosion_Stat"] == 0, "C4EFER0 归零侵蚀度")
ok(jedi.vars["c4EF_Erosion_Icon"] == 0, "图标变量一起归零")
ok(Casts() == "c4efEI0", "施放 c4efEI0 清图标（" .. Casts() .. "）")

-- 西斯不记侵蚀度（旧脚本：见到非 0 就归零；也没有图标、不播报）
Reset()
local sith = NewSprite({ kit = "SithA", slot = 2, level = 12,
	vars = { ["c4EF_Erosion_Stat"] = 7, ["c4EF_Erosion_Icon"] = 3 } })
ok(C4EF_SyncErosion(sith) == true, "西斯读档同步返回 true")
ok(sith.vars["c4EF_Erosion_Stat"] == 0, "西斯读档 -> 侵蚀度归零")
ok(sith.vars["c4EF_Erosion_Icon"] == 0, "西斯读档 -> 图标变量归零")
ok(Casts() == "c4efEI0", "西斯只施放一次清图标（" .. Casts() .. "）")

Reset()
sith.vars["c4EF_Erosion_Stat"] = 0
C4EFER5(nil, sith)
ok(sith.vars["c4EF_Erosion_Stat"] == 0, "西斯用黑暗技能也不累计")
ok(#casts == 0, "西斯不换图标")
ok(#named == 0 and #displayed == 0, "西斯不播报")

-- 非队友 / nil
Reset()
local enemy = NewSprite({ kit = "JediB", slot = -1, vars = { ["c4EF_Erosion_Stat"] = 5 } })
C4EFER1(nil, enemy)
ok(enemy.vars["c4EF_Erosion_Stat"] == 5, "非队友不改侵蚀度")
ok(#calls == 0 and #casts == 0, "非队友不施放/不改效果")
ok(C4EF_SyncErosion(enemy) == false, "C4EF_SyncErosion 非队友返回 false")
ok(C4EF_SyncErosion(nil) == false, "nil 不崩")

--------------------------------------------------
-- 12. 七型（Lua 状态机）
--------------------------------------------------

print("[12] 七型")

-- 18 级：时长 12 秒。戴帽 + Form7=0 -> 武装
Reset()
local f7 = NewSprite({
	kit = "JediC", slot = 1, level = 18,
	equipped = { "c4efJj7" },
	vars = { ["c4EF_Jedi_Style"] = 3 },
})
ok(C4EF_SyncForm7(f7) == true, "戴 Jj7 + Form7=0 -> 武装")
ok(f7.vars["c4EF_Jedi_Style_Form7"] == 1, "Form7 置 1")
ok(f7.vars["c4EF_Form7Start"] == gameTicks, "起始时刻 = 当前 tick")
ok(#casts == 0, "武装时不还原")

Advance(11)
Reset()
C4EF_SyncForm7(f7)
ok(#casts == 0, "18 级 11 秒时还不到期")

Advance(1)
Reset()
C4EF_SyncForm7(f7)
ok(Casts() == "c4efJj73", "12 秒到期还原到三型（" .. Casts() .. "）")
ok(f7.vars["c4EF_Jedi_Style_Form7"] == 0, "还原后 Form7=0")
ok(f7.vars["c4EF_Form7Start"] == 0, "还原后清空起始时刻")

-- 34 级：时长 60 秒
Reset()
local f7b = NewSprite({
	kit = "JediD", slot = 2, level = 34,
	equipped = { "c4efJj7" },
	vars = { ["c4EF_Jedi_Style"] = 6 },
})
C4EF_SyncForm7(f7b)
Advance(59)
Reset()
C4EF_SyncForm7(f7b)
ok(#casts == 0, "34 级 59 秒时还不到期")
Advance(1)
Reset()
C4EF_SyncForm7(f7b)
ok(Casts() == "c4efJj76", "60 秒到期还原到六型（" .. Casts() .. "）")

-- 60 fps：ticks/秒 = 1800，时长仍按游戏秒算（写死 1000 会在这里提前一半还原）
fps = 60
Reset()
local f7g = NewSprite({
	kit = "JediC", slot = 2, level = 18,
	equipped = { "c4efJj7" },
	vars = { ["c4EF_Jedi_Style"] = 2 },
})
C4EF_SyncForm7(f7g)
Advance(11)
Reset()
C4EF_SyncForm7(f7g)
ok(#casts == 0, "60 fps：18 级 11 秒时还不到期")
Advance(1)
Reset()
C4EF_SyncForm7(f7g)
ok(Casts() == "c4efJj72", "60 fps：12 秒到期还原到二型（" .. Casts() .. "）")
fps = 30

-- 中途切走（帽子换成别的型）：只清标记，不还原
Reset()
local f7c = NewSprite({
	kit = "JediC", slot = 3, level = 20,
	equipped = { "c4efJj3" },
	vars = { ["c4EF_Jedi_Style_Form7"] = 1, ["c4EF_Form7Start"] = gameTicks,
		["c4EF_Jedi_Style"] = 3 },
})
C4EF_SyncForm7(f7c)
ok(f7c.vars["c4EF_Jedi_Style_Form7"] == 0, "帽子不是 Jj7 -> 清标记")
ok(#casts == 0, "切走时不施放还原（不抢帽子）")

-- 没有起始时刻（老档/异常）按到期处理；上一型未知 -> 一型
Reset()
local f7d = NewSprite({
	kit = "JediC", slot = 4, level = 22,
	equipped = { "c4efJj7" },
	vars = { ["c4EF_Jedi_Style_Form7"] = 1, ["c4EF_Jedi_Style"] = 0 },
})
C4EF_SyncForm7(f7d)
ok(Casts() == "c4efJj71", "没有起始时刻 -> 立刻还原；上一型未知退回一型（" .. Casts() .. "）")

-- 入口 402：开一场 / 重复点=重新计时
Reset()
local f7e = NewSprite({
	kit = "JediB", slot = 5, level = 20,
	equipped = { "c4efJj7" },
	vars = { ["c4EF_Jedi_Style_Form7"] = 1, ["c4EF_Form7Start"] = 1 },
})
C4EFJS0(nil, f7e)
ok(f7e.vars["c4EF_Jedi_Style_Form7"] == 1, "C4EFJS0 置 1")
ok(f7e.vars["c4EF_Form7Start"] == gameTicks, "C4EFJS0 刷新起始时刻")
ok(CountOp(321) == 2, "C4EFJS0 清两条旧写入者（" .. CountOp(321) .. "）")

-- 堕落重置
Reset()
C4EFJS1(nil, f7e)
ok(f7e.vars["c4EF_Jedi_Style_Form7"] == 0 and f7e.vars["c4EF_Form7Start"] == 0,
	"C4EFJS1 归零（堕落）")
ok(CountOp(321) == 2, "C4EFJS1 也清旧写入者")

-- 读档：清旧写入者
Reset()
local f7f = NewSprite({ kit = "JediC", slot = 6, level = 20 })
ok(C4EF_SyncForm7(f7f, true) == true, "读档同步返回 true")
ok(CountOp(321) == 2, "读档清 2 条七型旧写入者（" .. CountOp(321) .. "）")

-- 非绝地 / 非队友
Reset()
local sith7 = NewSprite({ kit = "SithB", slot = 1, equipped = { "c4efJj7" },
	vars = { ["c4EF_Jedi_Style_Form7"] = 1 } })
ok(C4EF_SyncForm7(sith7) == false, "西斯不归七型管")
ok(sith7.vars["c4EF_Jedi_Style_Form7"] == 1, "西斯的状态不动")
ok(C4EF_SyncForm7(nil) == false, "nil 不崩")

--------------------------------------------------
-- 13. 每秒巡检不再扫全表（§11 顺位 1）
--------------------------------------------------

print("[13] 每秒巡检只查目标剑")

-- 13a. 已同步 Jedi：只查目标 ≤2 把
Reset()
local s1 = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = { "c4efJW1C", "c4efJW1D" },
	vars = { ["c4EF_Weapon_Proficiency"] = 3, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 3 },
})
ok(C4EF_SyncSprite(s1) == true, "已同步 Jedi 返回 true")
ok(hasItemEvals == 2, "稳态 Jedi 只查 2 把目标剑（HasItem=" .. hasItemEvals .. "）")
ok(#calls == 0, "稳态 Jedi 不动背包")

-- 13b. 非光剑宗派、SaberKit=0：不扫背包
Reset()
local s2 = NewSprite({ kit = nil, slot = 2, level = 5,
	vars = { ["c4EF_SaberKit"] = 0, ["c4EF_SaberProf"] = 0 } })
ok(C4EF_SyncSprite(s2) == false, "非光剑宗派无标记返回 false")
ok(hasItemEvals == 0, "稳态非光剑宗派 0 次 HasItem（" .. hasItemEvals .. "）")

-- 13c. 非光剑宗派但留着旧 SaberKit：扫一次后清标记，第二次 0 次
Reset()
local s3 = NewSprite({ kit = nil, slot = 3, level = 5,
	vars = { ["c4EF_SaberKit"] = 3, ["c4EF_SaberProf"] = 1 } })
ok(C4EF_SyncSprite(s3) == false, "刚失去宗派、身上没剑 -> false")
ok(hasItemEvals == 32, "第一次扫全表 32 把（" .. hasItemEvals .. "）")
ok(s3.vars["c4EF_SaberKit"] == 0 and s3.vars["c4EF_SaberProf"] == 0,
	"没剑也把旧 SaberKit/SaberProf 清 0")
Reset()
C4EF_SyncSprite(s3)
ok(hasItemEvals == 0, "清过标记后第二次不再扫（" .. hasItemEvals .. "）")

-- 13d. 非光剑宗派带剑（旧宗派标记）-> 全表扫一次、收走、清状态
Reset()
local s4 = NewSprite({ kit = nil, slot = 4, level = 5, items = { "c4efSW1A" },
	vars = { ["c4EF_SaberKit"] = 5 } })
ok(C4EF_SyncSprite(s4) == true, "非光剑宗派带剑 -> 要动手")
ok(hasItemEvals == 32, "收 stray 时扫全表（" .. hasItemEvals .. "）")
ok(CountOp(112) == 32, "剥 32 把")
ok(s4.vars["c4EF_SaberKit"] == 0 and s4.vars["c4EF_NeedSync"] == 0,
	"收完也清 SaberKit/NeedSync")
ok(Msgs() == "24", "按旧宗派给西斯口径提示（" .. Msgs() .. "）")

-- 13e. 非光剑宗派且 NeedSync=1（没剑）：扫一次后清 NeedSync，不再每秒扫
Reset()
local s5 = NewSprite({ kit = nil, slot = 5, level = 5,
	vars = { ["c4EF_NeedSync"] = 1 } })
C4EF_SyncSprite(s5)
ok(hasItemEvals == 32, "NeedSync=1 时扫一次全表（" .. hasItemEvals .. "）")
ok(s5.vars["c4EF_NeedSync"] == 0, "NeedSync 清 0")
Reset()
C4EF_SyncSprite(s5)
ok(hasItemEvals == 0, "之后不再扫（" .. hasItemEvals .. "）")

-- 13f. 换宗派：状态不符 -> ForceSync 扫全表
Reset()
local s6 = NewSprite({
	kit = "JediC", slot = 6, level = 13, items = { "c4efJW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
C4EF_SyncSprite(s6)
ok(hasItemEvals == 32, "换宗派那一下扫全表（" .. hasItemEvals .. "）")
ok(Joined(Given()) == "c4efJW2A", "换成 JediC 发 JW2A（" .. Joined(Given()) .. "）")

-- 13g. 整条每秒巡检：1 个已同步 Jedi + 1 个已同步非 Jedi => 2 次 HasItem
Reset()
local party = {
	NewSprite({ kit = "JediB", slot = 1, level = 5, items = { "c4efJW1C", "c4efJW1D" },
		vars = { ["c4EF_Weapon_Proficiency"] = 3, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 3 } }),
	NewSprite({ kit = nil, slot = 2, level = 5,
		vars = { ["c4EF_SaberKit"] = 0, ["c4EF_SaberProf"] = 0 } }),
}
for i = 1, #party do C4EFSYNC(nil, party[i]) end
ok(hasItemEvals == 2, "一次巡检两人合计只 2 次 HasItem（原 34+32，现 " .. hasItemEvals .. "）")

-- 13h. 把光剑转交给非光剑宗派队友：原主人补剑时，从对方身上收掉那把，不会变两把
Reset()
local owner = NewSprite({
	kit = "JediB", slot = 1, level = 5, items = {},
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
local buddy = NewSprite({ kit = nil, slot = 2, level = 5, items = { "c4efJW1A" },
	vars = { ["c4EF_SaberKit"] = 0 } })
portraits = { [0] = owner, [1] = buddy }
C4EF_SyncSprite(owner)
ok(Joined(Given()) == "c4efJW1A", "原主人补回 JW1A（" .. Joined(Given()) .. "）")
local strippedBuddy, givenBuddy = false, false
for i = 1, #calls do
	local c = calls[i]
	if c.sp == buddy and c.res == "c4efJW1A" and (c.op == 112 or c.op == 123) then strippedBuddy = true end
	if c.sp == buddy and c.op == 122 then givenBuddy = true end
end
ok(strippedBuddy, "从非光剑宗派队友身上收走 JW1A（112/123）")
ok(not givenBuddy, "不给队友发剑")
ok(Msgs() == "12", "原主人给「不可丢弃」提示（" .. Msgs() .. "）")

-- 同宗派同专攻的队友本来就该有这把剑：不误收
Reset()
local mate = NewSprite({
	kit = "JediB", slot = 2, level = 5, items = { "c4efJW1A" },
	vars = { ["c4EF_Weapon_Proficiency"] = 1, ["c4EF_SaberKit"] = 2, ["c4EF_SaberProf"] = 1 },
})
portraits = { [0] = owner, [1] = mate }
C4EF_SyncSprite(owner)
local strippedMate = false
for i = 1, #calls do
	local c = calls[i]
	if c.sp == mate and (c.op == 112 or c.op == 123) then strippedMate = true end
end
ok(not strippedMate, "同宗派同专攻队友的 JW1A 不误收")
portraits = {}

--------------------------------------------------
-- 汇总
--------------------------------------------------

print("")
print(string.format("%d failure(s)", fails))
if fails > 0 then os.exit(1) end