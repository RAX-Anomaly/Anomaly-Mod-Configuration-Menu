-- Runs the real MCM scripts against a stubbed engine. No game needed.
-- Usage, from the repository root: lua tests/mcm_test.lua   (LuaJIT or Lua 5.2+)
local DIR = (arg[0]:match("^(.*)[/\\]tests[/\\]") or ".") .. "/gamedata/scripts/"
unpack = unpack or table.unpack

------------------------------------------------------------
-- Engine stubs
------------------------------------------------------------
local defaults = { GetHeight = 22, GetWidth = 90, GetFValue = 1, CurrentID = 1, IsShown = false, IsCursorOverWindow = false, GetCheck = false }
local function mock(methods)
	return setmetatable(methods or {}, { __index = function(_, k)
		if defaults[k] ~= nil then return function() return defaults[k] end end
		if k == "GetWndPos" then return function() return { x = 0, y = 0 } end end
		return function() return mock() end
	end })
end

local store -- what axr_options.ltx holds, as strings
local cfg = {} -- r_value and w_value behave like ini_file_ex in _g.script
function cfg:r_value(_, k, typ, def)
	if self.cache[k] then return self.cache[k] end
	local v = store[k]
	if v == nil then return def end
	if typ == 1 then v = v == "true" elseif typ == 2 then v = tonumber(v) or def end
	self.cache[k] = v
	if v == nil then return def end
	return v
end
function cfg:w_value(_, k, val)
	self.cache[k] = val
	store[k] = val ~= nil and tostring(val) or ""
end
local saves = 0
function cfg:save() saves = saves + 1 end
function cfg:line_exist(_, k) return store[k] ~= nil end
function cfg:collect_section()
	local t = {}
	for k, v in pairs(store) do t[k] = v end
	return t
end
axr_main = { config = cfg }

function str_explode(str, sep)
	local t = {}
	for s in (str .. sep):gmatch("(.-)" .. sep) do t[#t + 1] = s end
	return t
end
function clamp(v, min, max) return (v < min and min) or (v > max and max) or v end
function round_idp(v) return v end
function empty_table(t) for k in pairs(t) do t[k] = nil end end
function copy_table(d, s)
	for k, v in pairs(s) do
		if type(v) == "table" then
			d[k] = {}
			copy_table(d[k], v)
		else
			d[k] = v
		end
	end
end
function dup_table(s)
	local d = {}
	copy_table(d, s)
	return d
end
function size_table(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
function is_not_empty(t) return t ~= nil and next(t) ~= nil end
function strformat(text, ...)
	local i, p = 0, { ... }
	if not text:find("%%s") then return table.concat({ text, ... }, " ") end -- an id without translation
	return (text:gsub("%%s", function() i = i + 1 return tostring(p[i]) end))
end
function has_translation() return false end
function time_continual() return 100000 end
function GetARGB() return 1 end
function vector2() return { set = function(self) return self end } end
function dik_to_bind() return 0 end
function key_state() return 0 end
function bit_or() return 0 end
function get_console_cmd() return 0 end
function ini_file() return mock({ section_exist = function() return false end }) end
function ini_file_ex() return mock({ r_value = function(_, _, k) return "K" .. tostring(k) end }) end
function super() end
local printed, callbacks
function printf(s) printed[#printed + 1] = tostring(s) end
printe = printf
local plain_printf = printf
function RegisterScriptCallback(name, f) callbacks[name] = f end
for _, name in ipairs({ "CUIScriptWnd", "exec_console_cmd", "AddScriptCallback", "SendScriptCallback", "Register_UI", "Unregister_UI", "AddUniqueCall" }) do
	_G[name] = function() end
end
local fs = mock({ file_list_open_ex = function() return mock({ Size = function() return 0 end }) end, update_path = function() return "" end })
function getFS() return fs end
FS = {}
DIK_keys = mock()
ui_events = {}
game = { translate_string = function(s) return s end }
level = { present = function() return true end }
utils_xml = { get_color = function() end, is_widescreen = function() return true end }

-- Every script gets its own namespace that falls back to _G, like the engine does
local function load_script(name)
	local env = setmetatable({}, { __index = _G })
	env.class = function(n)
		env[n] = {}
		env[n].__index = env[n]
		return function() end
	end
	local f = assert(io.open(DIR .. name .. ".script", "rb"))
	local src = f:read("*a")
	f:close()
	rawset(_G, name, env)
	assert(load(src, "@" .. name, "t", env))()
	return env
end

local function upvalue(f, name)
	for i = 1, 60 do
		local n, v = debug.getupvalue(f, i)
		if n == name then return v end
	end
	error("no upvalue " .. name)
end

local M -- ui_mcm
local function new_menu(options)
	store, cfg.cache, printed, callbacks = {}, {}, {}, {}
	mcm_log, printf = nil, plain_printf -- undo what loading mcm_log does
	M = load_script("ui_mcm")
	M.init_opt_base()
	for _, o in ipairs(options) do table.insert(M.options, o) end
	M.init_opt_coder()
	local ui = { tree = {}, bl = {}, tmp_grp = {}, _Cap = {}, _Check = {}, _List = {}, _Input = {}, _Track = {}, _Radio = {}, _Hint = {}, _Row = {}, show_all = {} }
	for _, k in ipairs({ "xml", "scroll_opt", "preset", "preset_cap", "mod_search", "pending", "dialog", "message_box", "owner" }) do ui[k] = mock() end
	for _, k in ipairs({ "Register", "AddCallback", "HideDialog" }) do ui[k] = function() end end
	return setmetatable(ui, M.UI_MCM)
end
local function check(id, def) return { id = id, type = "check", val = 1, def = def } end
local function eq(got, want, what)
	if got ~= want then error(("%s: expected %s, got %s"):format(what, tostring(want), tostring(got)), 2) end
end

------------------------------------------------------------
-- Tests
------------------------------------------------------------
local tests = {}
local function test(name, f) tests[#tests + 1] = { name, f } end

local function save_storage_menu()
	new_menu({ { id = "ex", gr = {
		{ id = "one", sh = true, gr = { check("a", true) } },
		{ id = "two", sh = true, gr = { check("b", true), check("c", true) } },
	} } })
	return load_script("dph_mcm_save_storage")
end

test("save storage keeps only the registered path", function()
	local D = save_storage_menu()
	D.register_module("ex/two/b")
	D.register_module("ex/one")
	for _, p in ipairs({ "ex/one/a", "ex/two/b", "ex/two/c" }) do M.set(p, true) end
	local data = {}
	D.save_state(data)
	eq(size_table(data["ex/two/b"]), 1, "options stored for one option path")
	eq(data["ex/two/b"]["ex/two/b"], true, "registered option")
	eq(size_table(data["ex/one"]), 1, "options stored for a branch path")
	eq(data["ex/one"]["ex/one/a"], true, "option of the branch")
end)

test("loading a save restores its values, false included", function()
	local D = save_storage_menu()
	D.register_module("ex")
	M.set("ex/one/a", false)
	M.set("ex/two/b", true)
	local data = {}
	D.save_state(data)
	M.set("ex/one/a", true)
	M.set("ex/two/b", false)
	D.load_state(data)
	eq(M.get("ex/one/a"), false, "ex/one/a")
	eq(M.get("ex/two/b"), true, "ex/two/b")
end)

test("loading a save leaves options it does not know alone", function()
	local D = save_storage_menu()
	D.register_module("ex")
	M.set("ex/one/a", true)
	local data = {}
	D.save_state(data)
	M.set("ex/two/c", true) -- first written after that save was made
	D.load_state(data)
	eq(M.get("ex/two/c"), true, "ex/two/c")
	D.load_state({}) -- save made before the addon was installed
	eq(M.get("ex/one/a"), true, "ex/one/a")
end)

test("loading an old save ignores unregistered options in it", function()
	local D = save_storage_menu()
	D.register_module("ex/two/b")
	M.set("ex/one/a", true)
	D.load_state({ ["ex/two/b"] = { ["ex/one/a"] = false, ["ex/two/b"] = false } })
	eq(M.get("ex/one/a"), true, "unregistered option")
	eq(M.get("ex/two/b"), false, "registered option")
end)

test("addon search takes any text literally", function()
	for query, found in pairs({ ["fire-mod"] = 1, ["FIRE"] = 1, ["("] = 1, ["["] = 0, ["%"] = 0, ["."] = 0, ["zzz"] = 0 }) do
		local ui = new_menu({ { id = "n", text = "Fire-Mod (beta)", sh = true, gr = {} } })
		ui:Set_Filter(query)
		ui:Register_Tree(1, "", M.options, 1)
		eq(#ui.bl[1][""] - 1, found, "search '" .. query .. "'") -- MCM itself is always listed
	end
end)

test("get_gui returns the window only while it is open", function()
	local ui = new_menu({})
	eq(M.get_gui(), nil, "before opening")
	ui:Open_to()
	eq(M.get_gui(), ui, "while open")
	ui:On_Cancel()
	eq(M.get_gui(), nil, "after closing")
end)

test("a locked page clears the previous page", function()
	local ui = new_menu({})
	local shown
	ui.preset = mock({ Show = function(_, f) shown = f end })
	ui:Reset_opt({ id = "p", presets = { "low" }, gr = {} }, "p")
	eq(shown, true, "presets on an open page")
	ui._Cap.old = mock()
	ui:Reset_opt({ id = "q", presets = { "low" }, precondition = { function() return false end }, gr = {} }, "q")
	eq(shown, false, "presets on a locked page")
	eq(next(ui._Cap), nil, "controls of the previous page")
end)

test("a value changed outside MCM can be changed back", function()
	local ui = new_menu({ { id = "m", sh = true, gr = { check("n", false) } } })
	local v = M.get_opt_table("m/n")
	M.set("m/n", false)
	ui:CacheValue("m", "n", true, v)
	ui:On_Discard()
	M.set("m/n", true) -- another script changes it
	ui:CacheValue("m", "n", false, v)
	ui:On_Accept()
	eq(M.get("m/n"), false, "m/n")
end)

test("reset only touches the current page", function()
	local ui = new_menu({ { id = "m", sh = true, gr = { check("n", false) } }, { id = "m2", sh = true, gr = { check("n", false) } } })
	local pending
	ui.pending = mock({ SetText = function(_, t) pending = t end })
	ui:CacheValue("m", "n", true, M.get_opt_table("m/n"))
	ui:CacheValue("m2", "n", true, M.get_opt_table("m2/n"))
	eq(pending, "ui_mm_warning_pending 2", "pending before reset")
	ui.last_path, ui.last_curr_tree = "m", { gr = {} }
	ui:OnButton_Reset()
	eq(pending, "ui_mm_warning_pending 1", "pending after reset")
end)

test("default button caches the default value", function()
	local ui = new_menu({ { id = "m", sh = true, gr = { { id = "t", type = "track", val = 2, def = 5, min = 0, max = 9, step = 1 } } } })
	M.set("m/t", 7)
	local v = M.get_opt_table("m/t")
	eq(ui:GetValue("m", "t", v, {}), 7, "current value")
	eq(ui:GetValue("m", "t", v, { def = true }), 5, "default value")
	ui:On_Accept()
	eq(M.get("m/t"), 5, "saved value")
end)

test("a freed key is not a conflict", function()
	new_menu({})
	M.update_conflict("p1", 30)
	M.update_conflict("p2", 31)
	eq(M.get_conflict("p2", 30), true, "key used by p1")
	M.update_conflict("p1", 32)
	eq(not M.get_conflict("p2", 30), true, "key freed by p1")
	M.update_conflict("p2", 32)
	eq(M.get_conflict("p1"), true, "key shared by p1 and p2")
	M.update_conflict("p2", 33)
	eq(M.get_conflict("p1"), false, "key no longer shared")
end)

test("radio passes the documented handlers", function()
	local ui, got = new_menu({}), nil
	local v = { id = "r", type = "radio_h", val = 2, def = 1, content = { { 1, "a" }, { 2, "b" } }, ui_hook_functor = { function(_, h) got = h end } }
	ui:Register_Radio(ui.xml, mock(), "m", "r", v, true, {})
	eq(#rawget(got, "ctrltbl"), 2, "ctrltbl")
	eq(#rawget(got, "txttbl"), 2, "txttbl")
	eq(rawget(got, "cap") ~= nil, true, "cap")
end)

test("debug lines follow the debug option", function()
	new_menu({})
	printed = {}
	M.print_dbg("x")
	eq(#printed, 0, "lines with debug off")
	M.MCM_DEBUG = true
	M.print_dbg("x")
	eq(#printed, 1, "lines with debug on")
end)

test("mcm_log keeps its defaults and honours the number of logs", function()
	new_menu({})
	local L = load_script("mcm_log")
	L.on_game_start()
	callbacks.on_option_change(true)
	eq(upvalue(L.timed_flush, "LOG_SAVE_FREQUENCY"), 1000, "savefreq")
	eq(upvalue(callbacks.on_option_change, "TIMESTAMP_FREQ"), 1000, "timestamp")

	cfg:w_value("mcm", "mcm/mcm_log/numlogs", 4)
	callbacks.on_option_change(true)
	-- newest first, like flist:Sort(5) leaves them
	local names = { "some_script_other_9.log", "some_script_9.log", "some_script_8.log", "some_script_7.log", "some_script_6.log", "some_script_other_5.log", "some_script_5.log", "some_script_4.log" }
	local deleted = {}
	local real_getFS = getFS
	getFS = function()
		return mock({
			file_list_open_ex = function()
				return mock({ Size = function() return #names end, GetAt = function(_, i)
					return mock({ NameFull = function() return names[i + 1] end })
				end })
			end,
			update_path = function(_, _, name) return name end,
			file_delete = function(_, name) deleted[#deleted + 1] = name end,
		})
	end
	L.fsgame_append = function() return true end
	upvalue(L.close_logs, "files").Some_Script = mock()
	L.close_logs()
	getFS = real_getFS
	eq(table.concat(deleted, " "), "some_script_5.log some_script_4.log", "deleted logs")
end)

test("save storage works when nothing gathered the options yet", function()
	local D = save_storage_menu()
	M.set("ex/one/a", false)
	local real_get = M.get
	M.get = function(id) -- the first get() runs on_mcm_load, where addons register
		D.register_module("ex")
		return real_get(id)
	end
	D.load_state({ ex = { ["ex/one/a"] = true, ["ex/gone"] = true } })
	eq(M.get("ex/one/a"), true, "saved value")
	eq(store["ex/gone"], nil, "option the addon no longer has")
	store["ex/in_game_only"] = "false" -- not in the menu while the save loads
	D.load_state({ ex = { ["ex/in_game_only"] = true } })
	eq(store["ex/in_game_only"], "true", "option that is only listed in game")
end)

test("a pending change survives an addon closing the window", function()
	local ui = new_menu({ { id = "m", sh = true, gr = { check("n", false) } } })
	local v = M.get_opt_table("m/n")
	ui:CacheValue("m", "n", true, v)
	ui:On_Cancel()
	ui:Open_to()
	ui:CacheValue("m", "n", true, v)
	ui:On_Accept()
	eq(M.get("m/n"), true, "m/n")
end)

test("a control never reuses a callback id", function()
	local ui = new_menu({ { id = "m", sh = true, gr = { check("n", false) } } })
	local seen = {}
	ui.AddCallback = function(_, id)
		if id:sub(1, 2) == "m/" then
			eq(seen[id], nil, "earlier use of " .. id)
			seen[id] = true
		end
	end
	ui:Open_to("m")
	ui:OnButton_Default()
	ui:Open_to("m")
	eq(size_table(seen), 3, "ids")
end)

test("apply to all sends the chosen value after Default", function()
	local function page(id) return { id = id, sh = true, apply_to_all = true, id_gr = "g", gr = { { id = "t", type = "track", val = 2, def = 5, min = 0, max = 9, step = 1 } } } end
	local ui = new_menu({ page("a"), page("b") })
	local v = M.get_opt_table("a/t")
	ui:CacheValue("a", "t", 8, v)
	ui:Callback_BtnAll(nil, "a", "t", v, { def = true, group = "g" })
	ui:On_Accept()
	eq(M.get("a/t"), 8, "a/t")
	eq(M.get("b/t"), 8, "b/t")
end)

test("numbers stay inside min and max, which are optional", function()
	local ui = new_menu({ { id = "m", sh = true, gr = {
		{ id = "t", type = "track", val = 2, def = 5, min = 0, max = 9, step = 1 },
		{ id = "i", type = "input", val = 2, def = 5 },
	} } })
	ui:CacheValue("m", "t", 50, M.get_opt_table("m/t")) -- what a preset does
	ui:Callback_Input(mock({ GetText = function() return "7" end }), "m", "i", M.get_opt_table("m/i"))
	ui:On_Accept()
	eq(M.get("m/t"), 9, "preset above max")
	eq(M.get("m/i"), 7, "input without limits")
end)

test("a list shows the real value when it is not one of its entries", function()
	local v = { id = "l", type = "list", val = 0, def = "a", content = { { "a" }, { "b" } } }
	local p = { id = "p", type = "preset", val = 0, def = "a", content = { { "a" }, { "b" } } }
	local ui = new_menu({ { id = "m", sh = true, gr = { v, p } } })
	local text
	ui.xml = mock({ InitComboBox = function() return mock({ SetText = function(_, t) text = t end }) end })
	for value, want in pairs({ b = "_lst_b", gone = "gone" }) do
		M.set("m/l", value)
		M.set("m/p", value)
		ui:Register_List(ui.xml, mock(), "m", "l", v, {})
		eq(text, #want > 4 and "m_l" .. want or want, "list")
		ui:Register_Preset_New(ui.xml, mock(), "m", "p", p, {})
		eq(text, #want > 4 and "m_p" .. want or want, "preset")
	end
end)

test("a list finds a number that was read back as text", function()
	local v = { id = "l", type = "list", val = 0, def = 1, content = { { 1, "one" }, { 2, "two" } } }
	local p = { id = "p", type = "preset", val = 0, def = 1, content = v.content }
	local r = { id = "r", type = "radio_h", val = 0, def = 1, content = v.content }
	local ui = new_menu({ { id = "m", sh = true, gr = { v, p, r } } })
	local text
	local checked = {}
	ui.xml = mock({
		InitComboBox = function() return mock({ SetText = function(_, t) text = t end }) end,
		InitCheck = function() return mock({ SetCheck = function(_, on) checked[#checked + 1] = tostring(on) end }) end,
	})
	store["m/l"], store["m/p"], store["m/r"] = "2", "2", "2"
	ui:Register_List(ui.xml, mock(), "m", "l", v, {})
	eq(text, "m_l_lst_two", "list")
	ui:Register_Preset_New(ui.xml, mock(), "m", "p", p, {})
	eq(text, "m_p_lst_two", "preset")
	ui:Register_Radio(ui.xml, mock(), "m", "r", r, true, {})
	eq(table.concat(checked, " "), "false true", "radio")
end)

test("the search placeholder is not a search", function()
	local ui = new_menu({ { id = "n", sh = true, gr = {} } })
	ui.mod_search = mock({ GetText = function() return "ui_mcm_menu_search" end })
	ui:OnSearch()
	eq(#ui.bl[1][""], 2, "addons listed")
end)

test("debug logging starts and stops when the option is applied", function()
	local ui = new_menu({})
	for _, on in ipairs({ true, false }) do
		ui:CacheValue("mcm/mcm_log", "debug_logging2", on, M.get_opt_table("mcm/mcm_log/debug_logging2"))
		ui:On_Accept()
		printed = {}
		M.print_dbg("x")
		eq(#printed, on and 1 or 0, "lines")
	end
end)

test("simple_press runs once for a tap, also after a late second press", function()
	new_menu({})
	local now, events, runs = 0, {}, 0
	local real_time = time_continual
	time_continual = function() return now end
	CreateTimeEvent = function(_, id, seconds, f, ...)
		if not events[id] then events[id] = { at = now + seconds * 1000, f = f, args = { ... } } end
	end
	RemoveTimeEvent = function(_, id) events[id] = nil end
	local function run(held, second_press) -- one key, 1 ms steps, default window of 200 ms
		events, runs = {}, 0
		for i = 0, 1000 do
			now = now + 1
			if i == 0 or i == second_press then M.simple_press("id", 30, function() runs = runs + 1 end) end
			if i == held or (second_press and i == second_press + held) then M.on_key_release(30) end
			for id, e in pairs(events) do
				if now >= e.at and e.f(unpack(e.args)) then events[id] = nil end
			end
		end
		return runs
	end
	local got = { run(50), run(210), run(400), run(50, 100), run(50, 210) }
	time_continual = real_time
	eq(table.concat(got, " "), "1 1 0 0 1", "runs for tap, slow tap, long press, double tap, late second press")
end)

test("every key code has one name", function()
	local seen = {}
	local f = assert(io.open(DIR .. "../configs/mcm_key_localization.ltx", "rb"))
	for line in f:lines() do
		if line:match("^%[") then seen = {} end
		local key = line:match("^(%-?%d+)%s*=")
		if key then
			eq(seen[key], nil, "earlier line for key " .. key)
			seen[key] = line
		end
	end
	f:close()
end)

local function page(options, id) return { id = id or "m", sh = true, gr = options } end
local function shown(ui, tr, path)
	local t = {}
	for i, node in ipairs(ui.tmp_grp[tr][path]) do t[i] = node.id end
	return table.concat(t, " ")
end
-- Opens a page of MCM itself and returns its rows by id
local function mcm_page(ui, id)
	ui:Open_to("mcm/" .. id)
	local rows = {}
	for _, node in ipairs(M.options[1].gr) do
		if node.id == id then
			for _, v in ipairs(node.gr) do rows[v.id] = v end
		end
	end
	return rows
end
local function click(ui, row)
	row.functor_ui[1](ui)
	ui.hint_wnd = mock()
	ui:Update()
end
CUIScriptWnd = { Update = function() end, OnKeyboard = function() return false end }

test("one broken addon does not take the others down", function()
	new_menu({})
	local addons = {
		good_mcm = function() return page({ check("a", true) }, "good") end,
		group_mcm = function() return page({ check("a", true) }, "sub"), "collection" end,
		crash_mcm = function() error("boom") end,
		noval_mcm = function() return page({ { id = "a", type = "check" } }, "noval") end,
		nogr_mcm = function() return { id = "nogr" } end,
		direct_mcm = function(options) table.insert(options, { id = "direct" }) end,
	}
	local names = {}
	for name, f in pairs(addons) do
		names[#names + 1] = name
		_G[name] = { on_mcm_load = f }
	end
	table.sort(names)
	local real_getFS = getFS
	getFS = function()
		return mock({ file_list_open_ex = function()
			return mock({ Size = function() return #names end, GetAt = function(_, i)
				return mock({ NameShort = function() return names[i + 1] .. ".script" end, Size = function() return 1 end })
			end })
		end })
	end
	local ok, err = pcall(M.init_opt_base)
	getFS = real_getFS
	for name in pairs(addons) do _G[name] = nil end
	assert(ok, err)
	local ids = {}
	for i, o in ipairs(M.options) do ids[i] = o.id end
	eq(table.concat(ids, " "), "mcm collection good", "addons listed")
	eq(M.get("good/a"), true, "option of a good addon")
	local about = M.options[1].gr[1].gr
	local text = about[#about].text
	for _, name in ipairs({ "crash_mcm", "noval_mcm", "nogr_mcm", "direct" }) do
		eq(text:find(name, 1, true) ~= nil, true, name .. " on the About page")
	end
end)

test("one broken option does not take its page down", function()
	local ui = new_menu({ page({ check("a", true),
		{ id = "bad", type = "list", val = 0, def = "x", content = { function() error("boom") end } },
		{ id = "bad2", type = "check", val = 1, def = true, precondition = { function() error("boom") end } },
		check("b", true) }) })
	ui:Open_to("m")
	eq(ui._Row.m_a ~= nil and ui._Row.m_b ~= nil, true, "options around it")
	eq(ui._Row.m_bad, nil, "broken option")
	local v = M.get_opt_table("m/a")
	v.functor = { function() error("boom") end }
	ui:CacheValue("m", "a", false, v)
	ui:On_Accept()
	eq(M.get("m/a"), false, "value whose functor fails")
end)

test("search finds options and opens the first match", function()
	local ui = new_menu({
		page({ check("plain", true) }, "a"),
		{ id = "zz", gr = { page({ check("x", true) }, "one"), page({ check("y", true), check("volume", true) }, "two") } },
	})
	ui:Set_Filter("VOLUME")
	ui:Register_Tree(1, "", M.options, 1)
	eq(shown(ui, 1, ""), "mcm zz", "addons")
	eq(shown(ui, 2, "zz"), "two", "pages")
	eq(ui.last_path, "zz/two", "open page")
	eq(ui.match_y > 0, true, "position of the match")
	ui:Set_Filter("zz")
	ui:Register_Tree(1, "", M.options, 1)
	eq(shown(ui, 2, "zz"), "one two", "pages of an addon found by its name")
	ui:Open_to("a")
	eq(shown(ui, 1, ""), "mcm a zz", "addons after the search")
end)

test("search ignores case in Cyrillic", function()
	local ui = new_menu({ { id = "n", text = "\199\226\243\234", sh = true, gr = {} } }) -- "Zvuk" in cp1251
	ui:Set_Filter("\231\194\211\202")
	ui:Register_Tree(1, "", M.options, 1)
	eq(shown(ui, 1, ""), "mcm n", "addons")
end)

test("tooltip shows the default and a right click restores it", function()
	local ui = new_menu({ page({ { id = "l", type = "list", val = 2, def = 1, content = { { 1, "one" }, { 2, "two" } } }, check("c", true) }) })
	game.translate_string = function(s) return s == "ui_mcm_tip_default" and "D:%s" or s end
	M.set("m/l", 2)
	ui:Open_to("m")
	local hint, hint_c = ui:Get_Hint("m_l"), ui:Get_Hint("m_c")
	game.translate_string = function(s) return s end
	eq(hint, "D:m_l_lst_one", "list")
	eq(hint_c, "D:ui_mcm_tip_on", "check")

	DIK_keys, ui_events = { MOUSE_2 = 338 }, { WINDOW_KEY_RELEASED = 1 }
	ui._Cap.m_l.IsCursorOverWindow = function() return true end
	ui:OnKeyboard(338, 1)
	eq(ui:GetCurrentValue("m", "l", M.get_opt_table("m/l")), 2, "list scrolled out of view")
	ui.scroll_opt = mock({ IsCursorOverWindow = function() return true end })
	ui:OnKeyboard(338, 1)
	DIK_keys, ui_events = mock(), {}
	eq(M.get("m/l"), 2, "before applying")
	ui:On_Accept()
	eq(M.get("m/l"), 1, "after applying")
end)

test("tooltip of a key names what else uses it", function()
	local function key(id) return page({ { id = "k", type = "key_bind", val = 2, def = 30 } }, id) end
	local ui = new_menu({ key("a"), key("b") })
	M.update_conflict("a/k", 30)
	M.update_conflict("b/k", 30)
	game.translate_string = function(s) return s == "ui_mcm_tip_key_users" and "U:%s" or s end
	ui:Open_to("a")
	local hint = ui:Get_Hint("a_k")
	M.update_conflict("b/k", 31)
	local alone = ui:Get_Hint("a_k")
	game.translate_string = function(s) return s end
	eq(hint:match("U:(.*)"), "ui_mcm_menu_b - ui_mcm_b_k", "shared key")
	eq(alone:match("U:(.*)"), nil, "key of its own")
end)

test("changed options lists what is not at its default and opens it", function()
	local ui = new_menu({ page({ check("same", true), check("off", true),
		{ id = "num", type = "track", val = 2, def = 0.3, min = 0, max = 1, step = 0.1 },
		{ id = "random", type = "input", val = 2, def = { function() return 4 end } } }) })
	M.set("m/same", true)
	M.set("m/off", false)
	M.set("m/num", 0.1 + 0.2)
	M.set("m/random", 9)
	local rows, found = mcm_page(ui, "mcm_changed"), {}
	for _, v in pairs(rows) do
		if v.type == "button" then found[#found + 1] = v end
	end
	eq(#found, 1, "options listed")
	eq(found[1].cap_text, "ui_mcm_m_off: ui_mcm_tip_off", "text")
	click(ui, found[1])
	eq(ui.last_path, "m", "page after the click")
end)

test("a profile brings the saved values back as pending changes", function()
	local ui = new_menu({ page({ check("c", true), check("gone", true),
		{ id = "t", type = "track", val = 2, def = 5, min = 0, max = 9, step = 1 },
		{ id = "s", type = "input", val = 0, def = "a = b" } }) })
	local real_open, files = io.open, {}
	io.open = function(name, mode) -- profiles stay in memory
		if mode == "wb" then
			return { write = function(_, ...) files[name] = table.concat({ ... }) return true end, close = function() end }
		end
		local text = files[name]
		if not text then return nil, "no file" end
		return { read = function() return text:match("[^\n]*") end, lines = function() return text:gmatch("([^\n]*)\n") end, close = function() end }
	end
	fs.update_path = function(_, _, name) return name end
	local ok, err = pcall(function()
		M.set("m/c", false)
		M.set("m/t", 7)
		click(ui, mcm_page(ui, "mcm_profiles").save_1)
		eq(files["mcm_profile_1.ltx"] ~= nil, true, "file written")
		local first = files["mcm_profile_1.ltx"]

		M.set("m/c", true)
		M.set("m/t", 2)
		M.get_opt_table("m/gone").precondition = { function() return false end }
		M.set("m/gone", false)
		click(ui, mcm_page(ui, "mcm_profiles").save_1)
		eq(files["mcm_profile_1.ltx"], first, "file after one click on a used profile")

		click(ui, mcm_page(ui, "mcm_profiles").load_1)
		eq(M.get("m/t"), 2, "before applying")
		ui:On_Accept()
		eq(M.get("m/c"), false, "check")
		eq(M.get("m/t"), 7, "track")
		eq(M.get("m/s"), "a = b", "text with an equals sign")
		eq(M.get("m/gone"), false, "hidden option is left alone")

		ui:Open_to("mcm/mcm_profiles")
		ui.confirm_slot = 1 -- what the first click leaves behind
		click(ui, mcm_page(ui, "mcm_profiles").save_1)
		eq(files["mcm_profile_1.ltx"] ~= first, true, "file after confirming")
	end)
	io.open, fs.update_path = real_open, function() return "" end
	assert(ok, err)
end)

test("bind keeps a table of settings up to date", function()
	local ui = new_menu({ { id = "ex", gr = { page({ check("a", true), check("b", true) }, "one") } }, page({ check("a", true) }, "ex2") })
	local calls = {}
	local values = M.bind("ex", function(v, changed)
		calls[#calls + 1] = next(changed) .. "=" .. tostring(v["one/a"]) .. (size_table(changed) > 1 and "+" or "")
	end)
	eq(size_table(values), 2, "options below ex")
	eq(values["one/a"], true, "value")
	M.set("ex/one/a", false)
	eq(values["one/a"], false, "after set")
	M.set("ex2/a", false)
	ui:CacheValue("ex/one", "a", true, M.get_opt_table("ex/one/a"))
	local seen
	SendScriptCallback = function() seen = values["one/a"] end
	ui:On_Accept()
	SendScriptCallback = function() end
	eq(seen, true, "value that callbacks see after Apply")
	eq(table.concat(calls, " "), "one/a=false one/a=true", "on_change calls")
end)

test("bind calls on_change only for new values, with every table up to date", function()
	new_menu({ { id = "ex", gr = { page({ { id = "n", type = "input", val = 2, def = 1 } }, "one"), page({ check("b", true) }, "two") } } })
	local two = M.bind("ex/two")
	local runs, seen = 0, nil
	M.bind("ex/one", function(v)
		runs = runs + 1
		seen = two.b
		if runs < 50 then M.set("ex/one/n", math.min(v.n, 5)) end -- an addon correcting its own value
	end)
	local three = M.bind("ex/two") -- bound after the table with the callback
	M.set_many({ ["ex/one/n"] = 9, ["ex/two/b"] = false })
	eq(runs, 2, "runs for 9, corrected to 5")
	eq(seen, false, "other table inside on_change")
	eq(three.b, false, "table bound later")
	M.set("ex/one/n", 5)
	eq(runs, 2, "runs after storing the same value")
end)

test("locked pages stay out of Changed options and profiles", function()
	local locked = page({ check("a", true) }, "locked")
	locked.precondition = { function() return false end }
	local ui = new_menu({ locked })
	M.set("locked/a", false)
	eq(mcm_page(ui, "mcm_changed").none ~= nil, true, "nothing listed")
	local real_open = io.open
	io.open = function() return { lines = function() return ("locked/a = true\n"):gmatch("([^\n]*)\n") end, close = function() end } end
	local ok, err = pcall(ui.Load_Profile, ui, 1)
	io.open = real_open
	assert(ok, err)
	eq(ui:GetCurrentValue("locked", "a", M.get_opt_table("locked/a")), false, "option of the locked page")
	eq(ui.profile_msg:match("%d+$"), "1", "options left alone")
end)

test("a profile wins over a key left pending on the All keybinds page", function()
	local ui = new_menu({ page({ { id = "k", type = "key_bind", val = 2, def = 30 } }, "a") })
	local copy = dup_table(M.get_opt_table("a/k"))
	copy.id, copy.kb_path = "k_1", "a/k"
	copy.functor = { function(p, v) M.set(p, v) end, "a/k" }
	copy.curr = { M.get, "a/k" }
	table.insert(M.options, page({ copy }, "copies"))
	M.init_opt_coder()
	M.set("a/k", 30)
	ui:CacheValue("copies", "k_1", 44, copy)
	local real_open = io.open
	io.open = function() return { lines = function() return ("a/k = 30\n"):gmatch("([^\n]*)\n") end, close = function() end } end
	local ok, err = pcall(ui.Load_Profile, ui, 1)
	io.open = real_open
	assert(ok, err)
	ui:On_Accept()
	eq(M.get("a/k"), 30, "key")
end)

test("Default does not store the copies on the All keybinds page", function()
	local ui = new_menu({ page({ { id = "k", type = "key_bind", val = 2, def = 30 } }, "a") })
	M.set("a/k", 44)
	local copy = dup_table(M.get_opt_table("a/k"))
	copy.curr = { M.get, "a/k" }
	eq(ui:GetValue("mcm/mcm_kb/mcm_all_kb", "k_1", copy, { def = true }), 30, "default")
	eq(store["mcm/mcm_kb/mcm_all_kb/k_1"], nil, "stored copy")
	eq(M.get("a/k"), 44, "key before applying")
end)

test("a stored value out of range can be restored", function()
	local ui = new_menu({ page({ { id = "t", type = "track", val = 2, def = 1, min = 0, max = 1, step = 0.1 } }) })
	M.set("m/t", 7)
	ui:CacheValue("m", "t", 1, M.get_opt_table("m/t"))
	ui:On_Accept()
	eq(M.get("m/t"), 1, "m/t")
end)

test("a value out of range is no change when it is what is stored", function()
	local ui = new_menu({ page({ { id = "t", type = "track", val = 2, def = 300, min = 0, max = 255, step = 1 } }) })
	local v = M.get_opt_table("m/t")
	M.set("m/t", 300)
	ui:CacheValue("m", "t", 300, v) -- a profile
	ui:GetValue("m", "t", v, { def = true }) -- the Default button
	ui:On_Accept()
	eq(M.get("m/t"), 300, "m/t")
end)

test("restoring a default that fails does not close the game", function()
	local ui = new_menu({ page({ { id = "x", type = "input", val = 2, def = { function() error("no actor") end } } }) })
	M.set("m/x", 3)
	ui:Open_to("m")
	ui.scroll_opt = mock({ IsCursorOverWindow = function() return true end })
	ui._Cap.m_x.IsCursorOverWindow = function() return true end
	ui:Restore_Default()
	eq(M.get("m/x"), 3, "m/x")
end)

test("search ignores the rows of the MCM pages", function()
	local ui = new_menu({ page({ check("save_it", true) }) })
	mcm_page(ui, "mcm_profiles")
	mcm_page(ui, "mcm_changed")
	ui:Set_Filter("save_")
	ui:Register_Tree(1, "", M.options, 1)
	eq(ui.last_path, "m", "page opened")
end)

test("set_many writes the file once", function()
	new_menu({ page({ check("a", true), check("b", true), check("c", true) }) })
	saves = 0
	M.set_many({ ["m/a"] = false, ["m/b"] = false, ["m/c"] = false })
	eq(saves, 1, "saves")
	eq(M.get("m/b"), false, "m/b")
	M.set_many({})
	eq(saves, 1, "saves for nothing")
	store, cfg.cache = {}, {} -- a new addon, every default gets written
	saves = 0
	M.bind("m")
	eq(saves, 1, "saves for the defaults of a new addon")
	eq(store["m/c"], "true", "default of m/c")
end)

test("every text that MCM uses exists in both languages", function()
	local f = assert(io.open(DIR .. "ui_mcm.script", "rb"))
	local code = f:read("*a"):match("^(.-)%-%- Tutorial:Table of Contents")
	f:close()
	new_menu({})
	for _, menu in ipairs(M.options[1].gr) do -- the options of MCM itself, issue 16
		for _, p in ipairs(menu.sh and { menu } or menu.gr) do
			for _, v in ipairs(p.gr) do
				if v.val then code = code .. '"ui_mcm_mcm_' .. menu.id .. "_" .. (menu.sh and "" or p.id .. "_") .. v.id .. '"' end
			end
		end
	end
	for _, lang in ipairs({ "eng", "rus" }) do
		f = assert(io.open(DIR .. "../configs/text/" .. lang .. "/ui_st_mcm.xml", "rb"))
		local xml = f:read("*a")
		f:close()
		for _, pattern in ipairs({ '"(ui_mcm_mcm_[%w_]+)"', '"(ui_mcm_tip_[%w_]+)"', '"(ui_mcm_option_[%w_]+)"', '{id = "(mcm_[%w_]+)", sh' }) do
			for id in code:gmatch(pattern) do
				if not id:find("^ui_") then id = "ui_mcm_menu_" .. id end
				eq(xml:find('id="' .. id .. '"', 1, true) ~= nil, true, lang .. " " .. id)
			end
		end
	end
end)

test("functors can use get_gui", function() -- issue 31
	local got = {}
	local v = check("n", false)
	v.functor = { function() got[1] = M.get_gui() end }
	local ui = new_menu({ page({ v }) })
	ui:Open_to("m")
	ui:Callback_Button(nil, "m", "b", { functor_ui = { function() got[2] = M.get_gui() end } })
	ui:CacheValue("m", "n", true, v)
	ui:On_Accept()
	eq(got[1], ui, "functor")
	eq(got[2], ui, "functor_ui")
end)

test("interface functors get their own parameters after the ones of MCM", function() -- issue 32
	local ui, got = new_menu({}), nil
	local function keep(...) got = table.concat({ select("#", ...), select(-2, ...) }, " ") end
	local button = { functor_ui = { keep, "x", "y" } }
	ui:Callback_Button(nil, "m", "b", button)
	ui:Callback_Button(nil, "m", "b", button)
	eq(got, "3 x y", "functor_ui")
	eq(#button.functor_ui, 3, "functor_ui is left as it was")
	ui:CacheValue("m", "o", 5, { type = "input", val = 2, def = 1, on_selection_functor = { keep, "x", "y" } })
	eq(got, "6 x y", "on_selection_functor")
	ui:Register_Line(ui.xml, mock(), { type = "line", ui_hook_functor = { keep, "x", "y" } })
	eq(got, "6 x y", "ui_hook_functor")
	local first
	ui:Callback_Button(nil, "m", "b", { functor_ui = { function(gui) first = gui end, "x" } })
	eq(first, ui, "first parameter")
end)

test("mcm_log creates its folder and reports a failure once", function() -- issue 18
	new_menu({})
	local L = load_script("mcm_log")
	local real_open, real_name = io.open, str_explode
	local made, tries = {}, 0
	lfs = { mkdir = function(path) made[#made + 1] = path end }
	io.open = function() tries = tries + 1 return nil, "No such file or directory" end
	local log = setmetatable({ prefix = "P", fname = "some_script", enabled = true }, L.MCM_Log)
	printed = {}
	local ok, err = pcall(function() log:log("one") log:log("two") end)
	io.open, lfs = real_open, nil
	assert(ok, err)
	eq(#made, 1, "folders made before opening the file")
	eq(tries, 1, "tries")
	local errors = 0
	for _, line in ipairs(printed) do if line:find("MCM Logs") then errors = errors + 1 end end
	eq(errors, 1, "messages")
end)

test("open_to can list a single addon", function() -- issue 33
	local ui = new_menu({
		page({ check("x", true) }, "a"),
		{ id = "zz", gr = { page({ check("x", true) }, "one"), page({ check("y", true) }, "two") } },
	})
	local text
	ui.mod_search = mock({ SetText = function(_, t) text = t end })
	ui:Open_to("zz/two", "ZZ")
	eq(shown(ui, 1, ""), "mcm zz", "addons listed")
	eq(shown(ui, 2, "zz"), "one two", "pages of the addon")
	eq(ui.last_path, "zz/two", "page")
	eq(text, "ZZ", "search box")
	ui:Open_to("zz/two/y", "ZZ")
	eq(ui.last_path, "zz/two", "page of an option")
	ui:Open_to(nil, "zz")
	eq(ui.last_path, "zz/one", "page without a path")
	ui:Open_to("a", "zz") -- the filter hides the path
	eq(ui.last_path, "a", "page the filter would hide")
	eq(shown(ui, 1, ""), "mcm a zz", "addons listed without the filter")
	ui:Open_to("zz", "")
	eq(shown(ui, 1, ""), "mcm a zz", "addons listed for an empty filter")

	-- from the game, through the main menu
	level.press_action, level.release_action = function() end, function() end
	bind_to_dik, key_bindings, UnregisterScriptCallback = function() end, {}, function() end
	M.open_to("zz/two", "zz")
	local mm = {}
	callbacks.main_menu_on_init(mm)
	eq(mm.auto_mcm_path .. " " .. mm.auto_mcm_filter, "zz/two zz", "handed to the main menu")
	local f = assert(io.open(DIR .. "ui_main_menu.script", "rb"))
	eq(f:read("*a"):find("Open_to(self.auto_mcm_path, self.auto_mcm_filter)", 1, true) ~= nil, true, "main menu uses it")
	f:close()
end)

test("a track can show its value as its own text", function() -- pull request 34
	local function clock(path, opt, v, value, unit) return path .. "/" .. opt .. " " .. value * v.step .. unit end
	local v = { id = "t", type = "track", val = 2, def = 5, min = 0, max = 9, step = 1, set_text_functor = { clock, "s" } }
	local ui = new_menu({ page({ v }) })
	local text
	ui.xml = mock({ InitTextWnd = function() return mock({ SetText = function(_, t) text = t end }) end })
	ui:Register_Track(ui.xml, mock(), "m", "t", v, {})
	eq(text, "m/t 5s", "when drawn")
	ui:Callback_Track(mock({ SetText = function(_, t) text = t end }), "m", "t", v, 7)
	eq(text, "m/t 7s", "when moved")
	eq(ui:GetCurrentValue("m", "t", v), 7, "value")
	eq(ui:Value_Text("m/t", v, 5), "m/t 5s", "default in the tooltip")
	v.set_text_functor = { function() error("boom") end }
	ui:Callback_Track(mock({ SetText = function(_, t) text = t end }), "m", "t", v, 8)
	eq(text, 8, "when the functor fails")
end)

test("copies of a key bind keep the name of the option", function()
	new_menu({ { id = "ex", gr = { page({ { id = "k", type = "key_bind", val = 2, def = 30 } }, "one") } } })
	local copies = { all = {}, conflict = {} }
	M.init_opt_coder(copies)
	for _, v in ipairs(copies.all) do
		if v.kb_path == "ex/one/k" then eq(v.hint, "ex_one_k", "hint") return end
	end
	error("no copy")
end)

test("save storage accepts a path that ends with /", function()
	local D = save_storage_menu()
	D.register_module("ex/one/")
	M.set("ex/one/a", true)
	M.set("ex/two/b", true)
	local data = {}
	D.save_state(data)
	eq(data["ex/one/"]["ex/one/a"], true, "option of the page")
	eq(data["ex/one/"]["ex/two/b"], nil, "option of another page")
end)

test("only tracks are kept inside of min and max", function()
	local ui = new_menu({ page({
		{ id = "l", type = "list", val = 2, def = 1, min = 1, max = 3, content = { { 1, "a" }, { 5, "b" } } },
		{ id = "i", type = "input", val = 2, def = 5, min = 10, max = 20 },
	}) })
	M.set("m/l", 1)
	M.set("m/i", 15)
	ui:CacheValue("m", "l", 5, M.get_opt_table("m/l"))
	eq(ui:GetValue("m", "i", M.get_opt_table("m/i"), { def = true }), 5, "default shown")
	ui:On_Accept()
	eq(M.get("m/l"), 5, "list entry above max")
	eq(M.get("m/i"), 5, "default stored")
end)

test("lists find their texts under every documented id", function() -- issue 38
	local v = { id = "l", type = "list", val = 0, def = "a", content = { { "a", "one" } } }
	local ui = new_menu({ page({ v }) })
	local real, text = has_translation, nil
	ui.xml = mock({ InitComboBox = function() return mock({ SetText = function(_, t) text = t end }) end })
	local ids = { "m_l_lst_one", "ui_mcm_m_l_lst_one", "ui_mcm_lst_one" }
	for i = 1, 3 do -- the first ones are not translated
		has_translation = function(s) for j = i, 3 do if s == ids[j] then return true end end return false end
		local ok, err = pcall(ui.Register_List, ui, ui.xml, mock(), "m", "l", v, {})
		has_translation = real
		assert(ok, err)
		eq(text, ids[i], "text")
	end
end)

test("version matches in every file", function()
	new_menu({})
	local f = assert(io.open(DIR .. "../VERSIONS/AMCM.ltx"))
	local version = f:read("*a"):match("\nversion = (%S+)")
	f:close()
	eq(version, M.VERSION, "AMCM.ltx")
end)

local failed = 0
for _, t in ipairs(tests) do
	local ok, err = pcall(t[2])
	if not ok then failed = failed + 1 end
	print((ok and "ok    " or "FAIL  ") .. t[1] .. (ok and "" or "\n        " .. tostring(err)))
end
print(("%d of %d passed"):format(#tests - failed, #tests))
os.exit(failed == 0 and 0 or 1)
