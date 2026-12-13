-- C4EFStr.lua — 光剑提示文本的 strref 表
--
-- 由 WeiDU 安装期生成（lib/script.tpa 里用 RESOLVE_STR_REF 解析 items.tra 的 @1011..@1024），
-- 然后由 M_C4EF.lua 用 Infinity_DoFile("C4EFStr") 载入。**不要手改**。
--
-- 顺序：获得 / 不可丢弃 / 错误专攻 / 错误宗派

C4EF_MSG = {
	jedi = { %s_jedi_new%, %s_jedi_nodrop%, %s_jedi_prof%, %s_jedi_kit% },
	sith = { %s_sith_new%, %s_sith_nodrop%, %s_sith_prof%, %s_sith_kit% },
}

-- 侵蚀度变化的消息栏播报：上升 / 下降 / 当前（数值由 Lua 拼进去）
C4EF_MSG_EROSION = { up = %s_erosion_up%, down = %s_erosion_down%, now = %s_erosion_now% }