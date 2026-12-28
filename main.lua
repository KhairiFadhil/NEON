--!nolint
-- NEON — a Roblox/Luau mod-menu UI library (WindUI-style single-file bundle)
-- Style: "MODKIT / NEON" — cyan #A8D8EA panel on ink #0A0A0A, Oswald(display)+Montserrat(body).
-- Target: exploit executors (parents to gethui()/CoreGui). loadstring(game:HttpGet(url))()
--
-- API (see example.lua for a full reproduction of the design):
--   local NEON = loadstring(game:HttpGet(URL))()
--   local Window = NEON:CreateWindow({ Title="MODKIT", SubTitle="Session Active · Wanderer",
--                                      Build="2.4.1", ToggleKey=Enum.KeyCode.F4 })
--   local Tab = Window:CreateTab({ Title="Character" })
--   Tab:Toggle{ Title="God Mode", Desc="...", Badge="SIGNATURE", Feature=true, Default=true, Callback=fn }
--   Tab:Checkbox{...}  Tab:Slider{...}  Tab:Input{...}  Tab:Keybind{...}
--   Tab:Dropdown{...}  Tab:Segmented{...}  Tab:Colorpicker{...}  Tab:Button{...}
--   Window:Notify("God Mode — Executed")

local Players           = game:GetService("Players")
local UserInputService  = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local RunService        = game:GetService("RunService")

------------------------------------------------------------------- nothing escapes
-- An error in an event handler or a spawned thread is printed by the engine as "Script ''", and a game can listen to that
-- log. So no handler here runs bare: signals connect through listen(), and `task` below is the real one with its callbacks
-- guarded -- a caller's own Callback included. NEON.SetErrorHandler(fn) hears about a failure (each message at most 3 times).
local OnError, seenErrors = {}, {}
local function guard(f)
	return function(...)
		local r = table.pack(pcall(f, ...))
		if r[1] then return table.unpack(r, 2, r.n) end
		local m = tostring(r[2])
		seenErrors[m] = (seenErrors[m] or 0) + 1
		if OnError.fn and seenErrors[m] <= 3 then pcall(OnError.fn, m) end
	end
end
local function listen(signal, f) return signal:Connect(guard(f)) end
local rawTask = task
local task = { wait = rawTask.wait,
	spawn = function(f, ...) return rawTask.spawn(guard(f), ...) end,
	defer = function(f, ...) return rawTask.defer(guard(f), ...) end,
	delay = function(t, f, ...) return rawTask.delay(t, guard(f), ...) end }
-- fn once, when this press ends. The mouse is ONE InputObject for the whole session: a connection left on it would run again
-- on every later click, long after the drag and even the menu are gone (2026-12-27: that was an error per click).
local function onRelease(i, fn)
	local c
	c = listen(i.Changed, function()
		if i.UserInputState ~= Enum.UserInputState.End then return end
		c:Disconnect()
		fn()
	end)
end

------------------------------------------------------------------- theme
local ACCENT = Color3.fromHex("A8D8EA")   -- cyan
local INK    = Color3.fromHex("0A0A0A")   -- black
local DANGER = Color3.fromHex("C62828")   -- destructive actions only (Button{ Danger = true })

-- ONE COLOUR IS THE WHOLE THEME (2026-12-27): the user picks the panel colour, the ink follows from it, and every tint
-- is ink at some transparency -- so no pick can end in unreadable text. A mid-tone is lightened/darkened to 8:1.
local THEMES = { "A8D8EA", "A8EAC9", "CDB8F0", "F2B8C6", "EAD8A8", "ECECEC", "1B1D21", "131A2B" }
local INK_DARK, INK_LIGHT = Color3.fromHex("0A0A0A"), Color3.fromHex("F4F4F5")
local function luminance(c)
	local function f(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
	return 0.2126 * f(c.R) + 0.7152 * f(c.G) + 0.0722 * f(c.B)
end
local function contrast(a, b)
	local x, y = luminance(a), luminance(b)
	return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05)
end
local function palette(accent)
	local dark = contrast(accent, INK_DARK) >= contrast(accent, INK_LIGHT)
	local ink = dark and INK_DARK or INK_LIGHT
	for _ = 1, 40 do
		if contrast(accent, ink) >= 8 then break end
		accent = accent:Lerp(dark and Color3.new(1, 1, 1) or Color3.new(0, 0, 0), 0.06)
	end
	-- never pure white: that is the tint of full-colour art, which a repaint must leave alone
	if accent:ToHex() == "ffffff" then accent = Color3.fromHex("FDFDFD") end
	return Color3.fromHex(accent:ToHex()), ink, Color3.fromHex(dark and "C62828" or "FF8A80")
end
-- a caller's own label colours (Dropdown Colors), pulled towards the ink until they read on this panel
local TINTS = {}
local function readable(c)
	if not table.find(TINTS, c) then TINTS[#TINTS + 1] = c end
	for _ = 1, 12 do
		if contrast(c, ACCENT) >= 3.5 then break end
		c = c:Lerp(INK, 0.12)
	end
	return c
end
-- every colour the library paints with, in a fixed order: a repaint maps the old list onto the new one BY VALUE, so no
-- element has to register itself. RAW = instances whose colour is content (theme swatches).
local RAW = {}
local function painted()
	local t = { ACCENT, INK, DANGER, INK:Lerp(ACCENT, 0.3), INK:Lerp(ACCENT, 0.45) }
	for _, c in ipairs(table.clone(TINTS)) do t[#t + 1] = readable(c) end
	return t
end
local function repaint(root, accent)
	local old = painted()
	ACCENT, INK, DANGER = palette(accent)
	local map = {}
	for i, c in ipairs(painted()) do
		local k = old[i]:ToHex()
		if not map[k] then map[k] = c end
	end
	local function swap(o, prop)
		local c = map[o[prop]:ToHex()]
		if c then o[prop] = c end
	end
	for _, o in ipairs(root:GetDescendants()) do
		if RAW[o] then continue end
		if o:IsA("GuiObject") then
			swap(o, "BackgroundColor3")
			if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then swap(o, "TextColor3") end
			if o:IsA("TextBox") then swap(o, "PlaceholderColor3") end
			if o:IsA("ImageLabel") or o:IsA("ImageButton") then swap(o, "ImageColor3") end
			if o:IsA("ScrollingFrame") then swap(o, "ScrollBarImageColor3") end
		elseif o:IsA("UIStroke") then swap(o, "Color") end
	end
end

-- Body ~= Archivo. Montserrat (built-in) is close and ships every weight, so we keep it.
local BODY_FAMILY = "rbxasset://fonts/families/Montserrat.json"
local function bodyFont(weight) return Font.new(BODY_FAMILY, weight or Enum.FontWeight.Medium) end

-- Display font = Oswald (built-in condensed). We USED to download + register the real Anton Google font via
-- writefile(HttpGet(github TTF)) + getcustomasset + Font.new at load — but that custom-font registration
-- HARD-CRASHES the Roblox client non-deterministically on some executors (Potassium: "kadang bisa kadang ga",
-- crashed inside the NEON module load, uncatchable by pcall — it's a native crash, not a Lua error). The download
-- also YIELDED during module load. Oswald ships with Roblox = no download, no getcustomasset, no crash. If you want
-- Anton back, register it OUT-OF-BAND before loading NEON and set NEON's font there, never at load.
local DISPLAY_FONT = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold)
local function displayFont() return DISPLAY_FONT end

------------------------------------------------------------------- tiny helpers
local function new(class, props)
	local o = Instance.new(class)
	local parent = props.Parent
	props.Parent = nil
	for k, v in pairs(props) do o[k] = v end
	if parent then o.Parent = parent end
	return o
end

local function pad(parent, t, r, b, l)
	return new("UIPadding", {
		Parent = parent,
		PaddingTop = UDim.new(0, t), PaddingRight = UDim.new(0, r or t),
		PaddingBottom = UDim.new(0, b or t), PaddingLeft = UDim.new(0, l or r or t),
	})
end
local function corner(parent, r) return new("UICorner", { Parent = parent, CornerRadius = UDim.new(0, r) }) end
local function stroke(parent, thick, color, trans)
	return new("UIStroke", { Parent = parent, Thickness = thick, Color = color or INK,
		Transparency = trans or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end
local function hlist(parent, gap, align)
	return new("UIListLayout", { Parent = parent, FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
		Padding = UDim.new(0, gap or 0), SortOrder = Enum.SortOrder.LayoutOrder })
end
local function vlist(parent, gap)
	return new("UIListLayout", { Parent = parent, FillDirection = Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gap or 0), SortOrder = Enum.SortOrder.LayoutOrder })
end
local function label(parent, text, size, weight, color)
	return new("TextLabel", {
		Parent = parent, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0), Text = text, TextColor3 = color or INK,
		FontFace = bodyFont(weight), TextSize = size, TextXAlignment = Enum.TextXAlignment.Left,
	})
end
-- ONE CONTROL LANGUAGE (2026-12-27): every control is a soft ink fill, CTRL_H tall, CTRL_R round, no outline; solid ink
-- means "on" or "do it". Mixed outlines, fills and heights are what made a page of rows look unfinished.
-- LANGUAGE (2026-12-27): callers write English; every caption goes through say(), which remembers the English source, so
-- a language switch rewrites the labels in place -- no rebuild, nothing the user set is touched. Only what is SHOWN is
-- translated: a dropdown still hands its callback the English option. No translation for a text = English.
local TR, TEXTS, RELANG = nil, {}, {} -- active table | [label] = { src, caps, prop } | functions that redraw on a switch
local function tr(t) return TR and TR[t] or t end
-- string.upper/lower only know ASCII: these also do the Latin accents (e-acute, n-tilde, ...)
local function caps(t)
	return (string.gsub(string.upper(t), "\195([\160-\190])", function(c)
		return c ~= "\183" and "\195" .. string.char(string.byte(c) - 32) or nil
	end))
end
local function low(t)
	return (string.gsub(string.lower(t), "\195([\128-\158])", function(c)
		return c ~= "\151" and "\195" .. string.char(string.byte(c) + 32) or nil
	end))
end
local function both(t) return TR and TR[t] and low(t) .. " " .. low(TR[t]) or low(t) end -- searchable in either language
local function say(o, src, up, prop)
	src = tostring(src or "")
	TEXTS[o] = { src = src, caps = up, prop = prop or "Text" }
	o[prop or "Text"] = up and caps(tr(src)) or tr(src)
	return o
end
-- which language a country gets, if the caller ships it; every other country gets English
local REGIONS = { ID = "id", TH = "th", VN = "vi", BR = "pt", PT = "pt", FR = "fr", DE = "de", AT = "de", RU = "ru", TR = "tr",
	PL = "pl", IT = "it", JP = "ja", KR = "ko", MY = "ms", BN = "ms", PH = "tl" }
for c in string.gmatch("ES MX AR CO PE VE CL EC GT CU BO DO HN PY SV NI CR PA UY PR", "%a+") do REGIONS[c] = "es" end
for c in string.gmatch("SA AE EG MA DZ TN IQ JO KW LB LY OM QA SY YE BH SD PS", "%a+") do REGIONS[c] = "ar" end
local CTRL_H, CTRL_R, CTRL_REST, CTRL_HOVER = 34, 8, 0.9, 0.83
local TWEEN = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- the panel<->button morph, the button's own pop, and the info reveal (2026-12-28)
local MORPH = TweenInfo.new(0.26, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local POP = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local REVEAL = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local ZOOM_MIN = 0.35 -- smallest Size/grip factor; below this the rows stop being readable
-- ⭐ ONE TWEEN PER INSTANCE: cancel and destroy the one still running before starting the next.
-- The old one-liner threw the handle away, so a mouse swept across N rows left N live Tweens racing on
-- the same property until GC and whichever finished LAST won — a fast enter/leave could settle on the
-- wrong transparency. Cascade keeps a handle per animated element for exactly this; across WindUI,
-- Cascade, LinoriaLib and Rayfield there is not a single :Cancel() call, and WindUI's window drag
-- allocates a TweenInfo AND a Tween per InputChanged without cancelling any of them.
-- Weak keys so a destroyed instance drops out on its own; no Completed connection on purpose (that
-- would allocate one per tween, while a stale handle only costs a no-op Cancel next time).
local _tweening = setmetatable({}, { __mode = "k" })
local function tween(o, props, info)
	local prev = _tweening[o]
	if prev then pcall(function() prev:Cancel(); prev:Destroy() end) end
	local t = TweenService:Create(o, info or TWEEN, props)
	_tweening[o] = t
	t:Play()
	return t
end

------------------------------------------------------------------- gui root
local function mountRoot()
	-- Remove any previous NEON window so re-running a script never stacks menus.
	for _, r in ipairs({ (function() local ok,h=pcall(function() return gethui() end) return ok and h or nil end)(),
		game:GetService("CoreGui") }) do
		if r then for _, sg in ipairs(r:GetChildren()) do
			if sg:IsA("ScreenGui") and sg:GetAttribute("NEON") then sg:Destroy() end
		end end
	end
	local gui = new("ScreenGui", {
		Name = "\0NEON\0", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		IgnoreGuiInset = true, DisplayOrder = 999999,
	})
	gui:SetAttribute("NEON", true)
	pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
	pcall(function() if protectgui then protectgui(gui) end end)
	local parent
	pcall(function() parent = gethui and gethui() end)
	parent = parent or game:GetService("CoreGui")
	gui.Parent = parent
	return gui
end

------------------------------------------------------------------- drag utility
-- ⭐ ONE InputChanged FOR EVERY DRAG, AND ONLY WHILE SOMETHING IS ACTUALLY BEING DRAGGED.
-- Each slider and handle used to Connect its own PERMANENT UserInputService.InputChanged at build time,
-- every one of them invoked on every mouse move just to return early. MEASURED to scale exactly 1:1:
-- 61 listeners before the panel, 64 after the window, 70 after six sliders, 80 after ten more.
-- A registry instead, with the connection created on the first active drag and dropped when the last
-- one ends — so at rest this library holds NO input listeners at all.
local _drags, _dragN, _dragConn = {}, 0, nil
local function dragTrack(token, fn)
	if fn then
		if _drags[token] == nil then _dragN = _dragN + 1 end
		_drags[token] = fn
		if not _dragConn then
			_dragConn = listen(UserInputService.InputChanged, function(i)
				if i.UserInputType ~= Enum.UserInputType.MouseMovement
					and i.UserInputType ~= Enum.UserInputType.Touch then return end
				for _, f in pairs(_drags) do f(i) end
			end)
		end
	else
		if _drags[token] ~= nil then _dragN = _dragN - 1 end
		_drags[token] = nil
		if _dragN <= 0 then
			_dragN = 0
			if _dragConn then _dragConn:Disconnect(); _dragConn = nil end
		end
	end
end

-- Drags/resizes an offset-positioned frame via the given handle.
local function bindDrag(handle, panel, mode, onDone)
	local startInput, startVal
	local function move(i)
		local d = i.Position - startInput
		if onDone then onDone(startVal, Vector2.new(d.X, d.Y)) end
	end
	listen(handle.InputBegan, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			startInput = i.Position
			startVal = (mode == "resize") and Vector2.new(panel.Size.X.Offset, panel.Size.Y.Offset)
				or Vector2.new(panel.Position.X.Offset, panel.Position.Y.Offset)
			dragTrack(handle, move)
			onRelease(i, function() dragTrack(handle, nil) end)
		end
	end)
end

-- Dim a handle's parts to `dim` at rest, fade them in on hover or press (design: 0.25 -> 1).
local function microFade(btn, parts, dim)
	dim = dim or 0.72
	local hover, press = false, false
	local function apply()
		local target = (hover or press) and 0 or dim
		for _, p in ipairs(parts) do tween(p, { BackgroundTransparency = target }) end
	end
	listen(btn.MouseEnter, function() hover = true; apply() end)
	listen(btn.MouseLeave, function() hover = false; apply() end)
	listen(btn.InputBegan, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then press = true; apply() end
	end)
	listen(UserInputService.InputEnded, function(i)
		if (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) and press then press = false; apply() end
	end)
	apply()
end

-- Config plumbing. autosaveCb wraps the user's callback so any UI change marks the window
-- dirty (debounced auto-save). bindFlag exposes the value under its Flag/Title key so
-- SaveConfig/LoadConfig can round-trip it.
local function autosaveCb(win, cfg)
	local userCb = cfg.Callback
	cfg.Callback = function(...) if userCb then userCb(...) end; win:_dirty() end
end
local function bindFlag(win, cfg, get, set)
	local key = cfg.Flag or cfg.Title
	if key then win._flags[key] = { get = get, set = set } end
end

------------------------------------------------------------------- ELEMENTS
-- Shared row: left (label/badge/desc) grows, control sits right.
-- ⭐ LUCIDE ICONS (lucide.dev, via latte-soft/lucide-roblox; icon names are Lucide 0.363, so
-- `home` rather than the later `house`). Entries are SPRITESHEET cutouts, not one asset per icon:
--     name = { assetId, rectX, rectY }   with a fixed 48x48 rect.
-- A curated 45 rather than all 1395: the full 48px set embeds to ~49KB against a library that is
-- 88KB, and runtime-fetching the 157KB bundle would add a second network dependency with its own
-- failure mode. Anything outside this set still works - pass a raw "rbxassetid://..." instead.
local LUCIDE = {
	home={16898613509,820,147},car={16898612819,918,147},sprout={16898613777,918,306},
	fish={16898613353,869,147},shield={16898613777,869,0},settings={16898613777,771,257},
	coins={16898613044,869,612},banknote={16898612629,453,967},zap={16898613869,918,906},
	timer={16898613869,918,0},bell={16898612819,820,257},search={16898613699,918,857},
	play={16898613699,918,257},square={16898613777,869,710},["refresh-cw"]={16898613699,404,869},
	bot={16898612819,869,98},crosshair={16898613044,453,869},swords={16898613777,967,759},
	lock={16898613509,918,857},unlock={16898613869,771,710},gauge={16898613353,771,955},
	anchor={16898612629,306,869},waves={16898613869,820,808},wheat={16898613869,453,967},
	truck={16898613869,771,196},bike={16898612819,771,563},package={16898613613,918,196},
	hammer={16898613509,306,820},["trash-2"]={16898613869,257,918},download={16898613044,820,906},
	upload={16898613869,612,869},eye={16898613353,771,563},["eye-off"]={16898613353,820,514},
	check={16898612819,710,869},x={16898613869,869,906},["chevron-down"]={16898612819,196,918},
	plus={16898613699,257,918},minus={16898613613,771,196},info={16898613509,612,869},
	star={16898613777,967,147},key={16898613509,869,404},user={16898613869,661,869},users={16898613869,967,98},
	clock={16898613044,771,661},activity={16898612629,514,771},["sliders-horizontal"]={16898613777,820,355}
}

-- Accepts a Lucide name, a "rbxassetid://123" string, or a bare number. Returns nil for anything
-- unrecognised so a typo drops the icon instead of rendering a broken-image square.
local function iconProps(spec)
	if type(spec) == "number" then return { Image = "rbxassetid://" .. spec } end
	if type(spec) ~= "string" or spec == "" then return nil end
	local e = LUCIDE[spec]
	if e then
		return { Image = "rbxassetid://" .. e[1], ImageRectSize = Vector2.new(48, 48),
			ImageRectOffset = Vector2.new(e[2], e[3]) }
	end
	if string.match(spec, "^rbxassetid://%d+$") then return { Image = spec } end
	if string.match(spec, "^%d+$") then return { Image = "rbxassetid://" .. spec } end
	return nil
end

-- Lucide glyphs are white masks meant to be tinted; anything else (a game's own item art) keeps its colours.
local function isLucide(spec) return type(spec) == "string" and LUCIDE[spec] ~= nil end

local function makeIcon(parent, spec, size, order, colour)
	local p = iconProps(spec)
	if not p then return nil end
	p.Parent, p.BackgroundTransparency = parent, 1
	p.Size = UDim2.fromOffset(size, size)
	p.ImageColor3 = isLucide(spec) and (colour or INK) or Color3.new(1, 1, 1)
	p.LayoutOrder = order or 0
	return new("ImageLabel", p)
end

-- ⭐ ROWS ARE CARDS (2026-09-22, user mockup). Each row is its own rounded card with a gap
-- between, and an optional large icon TILE on the left, centred against the whole card. The old 1px
-- top divider is gone: the gap does that job now and keeping both read as a seam.
-- Takes cfg because the tile is a sibling of the text column — a tile centred against the CARD cannot
-- live inside the title's wrapping row, which is where the inline icon used to go.
-- ⭐ FLAT PAGES (2026-09-23). A page registered here builds its rows WITHOUT their own card: no
-- background, no side gutter, tighter padding. Used by Toggle's expandable settings panel, where a
-- stack of full cards inside another card is exactly the "kaku" look the user objected to -- the
-- panel supplies the surface, the rows just sit on it. Weak-keyed so a rebuilt page is not retained.
local FLAT = {}

-- the row a control builder is building, for rowState below. A SINK per builder call, and only the FIRST row
-- lands in it: ToggleGroup builds its own row and THEN its panel's rows, which must not overwrite it.
local ROW_SINK

-- RESPONSIVE STATE (2026-12-27): on a small screen (or a panel shrunk with the grip) the text keeps its size and the
-- LAYOUT gives way instead: descriptions hide, paddings tighten, the panel narrows, a control that no longer fits
-- wraps under its title. One window per library load, so one table is enough. Plain tables ON PURPOSE:
-- a weak table forgets an Instance key as soon as no Lua variable holds it, even while the element is on screen (measured
-- 2026-12-27: 200 live objects, 0 entries left after 6 s). CreateWindow clears them; destroyed rows are dropped in autofit.
local RESP = { compact = false, narrow = false,
	descs = {}, rows = {},
	left = {},    -- text column -> its row's refs (addDesc only gets the column)
	panels = {},  -- accordion page -> { row = parent row, set = open/close }
	section = {}, -- page -> the section its next rows belong to
	boxes = {}, -- a section's own frame -> the page it sits on
	lists = {}, -- the list layouts that follow the page rhythm
	heads = {}, -- section headings
	grids = {}, -- stats strips: a narrow panel shows them two by two
	searching = false }
-- a row is on screen when the app wants it (api:SetVisible) AND the search, if one is running, matched it
local function rowVis(row, r) row.Visible = r.app ~= false and (not RESP.searching or r.show == true) end
-- above the heading: the page's own top pad when it opens the page, else the space under its divider. Below it: the list
-- gap, topped up to the same number.
local function respHead(h)
	h.pad.PaddingTop = UDim.new(0, h.first and 0 or RESP.compact and 8 or 12)
	h.pad.PaddingBottom = UDim.new(0, 2) -- 2 + gap 6 = 8 small, 2 + gap 10 = 12 large
end
local function respGrid(g)
	local two = RESP.narrow and #g.cells > 2
	g.list.Wraps = two
	for _, d in ipairs(g.lines) do d.Visible = not two end
	for _, c in ipairs(g.cells) do
		c.Size = two and UDim2.new(0.5, 0, 0, 0) or UDim2.new(1 / #g.cells, -(#g.cells - 1) / #g.cells, 0, 0)
	end
end
local function rowDesc(r)
	-- on a small screen a description shows when it is asked for (the info icon), never as a side effect of opening a panel
	if r.desc then r.desc.Visible = not RESP.compact or r.peek == true end
	if r.info then r.info.Visible = RESP.compact end
end
local function respDesc(d) RESP.descs[d] = true; d.Visible = not RESP.compact end
local function respRow(row, r)
	local c, n = RESP.compact, RESP.narrow
	local v, h = r.flat and 10 or 14, r.flat and 14 or 16
	if c then v, h = r.flat and 5 or 8, r.flat and 8 or 12 end
	r.pad.PaddingTop, r.pad.PaddingBottom = UDim.new(0, v), UDim.new(0, v)
	r.pad.PaddingLeft, r.pad.PaddingRight = UDim.new(0, h), UDim.new(0, h)
	r.pad.Parent.Size = UDim2.new(1, 0, 0, 34 + v * 2) -- as tall as a control: a switch row matches a dropdown row
	local g = r.flat and 0 or (c and 12 or 24)
	r.gutter.PaddingLeft, r.gutter.PaddingRight = UDim.new(0, g), UDim.new(0, g)
	if r.tile then
		r.tile.Visible = not n
		r.tile.Size = UDim2.fromOffset(c and 34 or 40, c and 34 or 40)
	end
	-- flex: 1 1 <title width> + wrap. Without a basis the Fill column is 0 wide and nothing would ever wrap.
	r.list.Wraps = n
	r.list.Padding = UDim.new(0, n and 8 or 16)
	-- the title's width in the language on screen, estimated (bold caps ~12px): only the wrap decision depends on it
	local t = tr(r.title)
	r.left.Size = UDim2.fromOffset(n and math.min((utf8.len(t) or #t) * 12 + (r.info and 24 or 0), 280) or 0, 0)
	rowDesc(r)
end

local function makeRow(page, cfg)
	cfg = cfg or {}
	local flat = FLAT[page] and true or false
	local row = new("Frame", { Parent = page, BackgroundTransparency = 1, LayoutOrder = cfg.Order or 0,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	if ROW_SINK and not ROW_SINK.row then ROW_SINK.row = row end
	local gutter = pad(row, 0, flat and 0 or 24, 0, flat and 0 or 24) -- side gutter only; the page's list gap spaces the cards
	local card = new("Frame", { Parent = row, BackgroundColor3 = INK,
		BackgroundTransparency = flat and 1 or 0.93,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	corner(card, 10)
	local content = new("Frame", { Parent = card, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	local cpad = pad(content, flat and 10 or 14, flat and 14 or 16, flat and 10 or 14, flat and 14 or 16)
	local clist = hlist(content, 16)
	local tile

	if iconProps(cfg.Icon) then
		tile = new("Frame", { Parent = content, LayoutOrder = 0, BackgroundColor3 = INK,
			BackgroundTransparency = 0.88, BorderSizePixel = 0, Size = UDim2.fromOffset(40, 40) })
		corner(tile, 9)
		local ic = makeIcon(tile, cfg.Icon, 20, 1)
		if ic and cfg.IconMask then ic.ImageColor3 = INK end -- game art that is a white mask: inked like a glyph
		if ic then ic.AnchorPoint = Vector2.new(0.5, 0.5); ic.Position = UDim2.fromScale(0.5, 0.5) end
	end

	-- The text column is a BUTTON (2026-12-27): tapping a title opens a group's panel, or on a small screen shows the
	-- hidden description. It never flips a switch -- a stray tap must not start something.
	local left = new("TextButton", { Parent = content, BackgroundTransparency = 1, LayoutOrder = 1, Text = "",
		AutoButtonColor = false, ClipsDescendants = true,
		AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(0, 0, 0, 0) })
	new("UIFlexItem", { Parent = left, FlexMode = Enum.UIFlexMode.Fill })
	vlist(left, 5)

	local top = new("Frame", { Parent = left, BackgroundTransparency = 1, LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(0, 0, 0, 0) })
	local tl = hlist(top, 11); tl.VerticalAlignment = Enum.VerticalAlignment.Center; tl.Wraps = true
	local ctrl = new("Frame", { Parent = content, BackgroundTransparency = 1, LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(0, 0, 0, 0) })
	local refs = { flat = flat, pad = cpad, gutter = gutter, list = clist, tile = tile, left = left,
		top = top, page = page, cfg = cfg, section = RESP.section[page],
		title = tostring(cfg.Title or ""), hint = tostring(cfg.Desc or ""), words = low(tostring(cfg.Keywords or "")) }
	RESP.rows[row] = refs
	RESP.left[left] = refs
	listen(left.MouseButton1Click, function()
		local win = RESP.win
		if win and win._closePopup then win._closePopup(); win._openDropdown = nil; win._closePopup = nil end
		if refs.toggle then refs.toggle()
		elseif refs.desc and RESP.compact then refs.peek = not refs.peek; rowDesc(refs) end
	end)
	respRow(row, refs)
	return row, left, top, ctrl
end

local function addLabelAndBadge(top, cfg)
	-- ⭐ the icon now lives in makeRow, as a TILE centred against the whole card (2026-09-22).
	if cfg.Feature then
		local box = new("TextLabel", { Parent = top, LayoutOrder = 1, BackgroundColor3 = INK,
			AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0),
			TextColor3 = ACCENT, FontFace = bodyFont(Enum.FontWeight.ExtraBold), TextSize = 16 })
		say(box, cfg.Title, true)
		pad(box, 2, 10, 3, 10); corner(box, 3)
	else
		local l = say(label(top, "", 16, Enum.FontWeight.ExtraBold, INK), cfg.Title, true)
		l.LayoutOrder = 1
	end
	if cfg.Badge then
		local filled = cfg.Badge == "SIGNATURE" or cfg.Badge == "SPICY"
		local b = new("TextLabel", { Parent = top, LayoutOrder = 2,
			BackgroundColor3 = INK, BackgroundTransparency = filled and 0 or 1,
			AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0),
			Text = string.upper(cfg.Badge), TextColor3 = filled and ACCENT or INK,
			FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 9 })
		pad(b, 3, 7, 3, 7); corner(b, 3)
		if not filled then stroke(b, 1, INK) end
	end
end

local function addDesc(left, cfg)
	if not cfg.Desc then return end
	local d = say(label(left, "", 11, Enum.FontWeight.Medium, INK), cfg.Desc, true)
	d.LayoutOrder = 2; d.TextTransparency = 0.3 -- 5.7:1 on the card; 0.47 was 3.5:1, under the 4.5:1 small text needs
	-- wraps to the column instead of being cut at the control (measured 2026-12-27: resolves fine beside a flex Fill)
	d.AutomaticSize = Enum.AutomaticSize.Y; d.Size = UDim2.new(1, 0, 0, 0); d.TextWrapped = true
	local refs = RESP.left[left]
	refs.desc = d
	refs.info = new("TextButton", { Parent = refs.top, LayoutOrder = 9, Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(20, 16) })
	local ii = makeIcon(refs.info, "info", 13)
	ii.AnchorPoint, ii.Position, ii.ImageTransparency = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), 0.45
	-- ⭐ the description used to appear and vanish on the spot (2026-12-28, user "nunjukin informasi setting
	-- dengan memencet i itu keknya bisa di improve lagi"). It fades in now, and the icon itself lights up in the
	-- accent colour while a row is open, so you can see at a glance which ones you expanded.
	listen(refs.info.MouseButton1Click, function()
		refs.peek = not refs.peek
		rowDesc(refs)
		if refs.desc and refs.desc.Visible then
			refs.desc.TextTransparency = 1
			tween(refs.desc, { TextTransparency = 0.3 }, REVEAL)
		end
		if ii then
			ii.ImageColor3 = refs.peek and ACCENT or INK
			tween(ii, { ImageTransparency = refs.peek and 0.05 or 0.45 }, REVEAL)
		end
	end)
	rowDesc(refs)
	return d -- so a row can update its own sub-caption later (see Button's SetDesc)
end

------------------------------------------------------------------- library core
local NEON = {}
NEON.__index = NEON
function NEON.SetErrorHandler(fn) OnError.fn = fn end

function NEON:CreateWindow(cfg)
	cfg = cfg or {}
	local gui = mountRoot()
	-- the user's look: colour, size, menu key, menu button. Kept in its own file, applied before anything is drawn.
	local prefs = {}
	pcall(function()
		local path = cfg.PrefsFile or "NEON_ui.json"
		if isfile(path) then
			local t = game:GetService("HttpService"):JSONDecode(readfile(path))
			if type(t) == "table" then prefs = t end
		end
	end)
	pcall(function()
		local hex = prefs.accent or cfg.Accent
		if hex then ACCENT, INK, DANGER = palette(Color3.fromHex(hex)) end
	end)
	local win = setmetatable({ _prefs = prefs, _prefsFile = cfg.PrefsFile or "NEON_ui.json", _zoom = tonumber(prefs.zoom), _gui = gui, _tabs = {}, _toggleStates = {}, _openDropdown = nil,
		_flags = {}, _configName = cfg.ConfigName }, NEON)

	local W, LIST_H = 772, 352
	local panel = new("Frame", { Parent = gui, BackgroundColor3 = ACCENT, BorderSizePixel = 0,
		Position = UDim2.fromOffset(60, 60), Size = UDim2.new(0, W, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, ClipsDescendants = true, Active = true })
	win._panelCorner = corner(panel, 4) -- kept: the morph rounds it up to the button's radius and back
	vlist(panel, 0)
	win._panel = panel
	RESP.win, RESP.searching = win, false
	for _, t in ipairs({ RESP.rows, RESP.descs, RESP.left, RESP.panels, RESP.section, RAW, FLAT, RESP.boxes, RESP.lists, RESP.grids, RESP.heads, TEXTS, RELANG }) do table.clear(t) end -- a rebuilt menu starts clean
	TR = nil
	-- responsive zoom: the resize grip drives this, scaling all content (fonts, spacing, controls)
	win._scale = new("UIScale", { Parent = panel, Scale = cfg.Scale or 1 })
	-- RESPONSIVE FIT. Big screen: uniform scale, exactly as before. Once that would push the text under 90%, switch to
	-- the compact layout: text stays at full size, the panel narrows and the list takes the height that is left.
	-- FILL = the most of a small screen's width the panel may take; NOTCH = the same for the minimised pill.
	-- Both are ON-SCREEN fractions (2026-12-28); without them compact mode took every pixel it was offered.
	local COMPACT_AT, MIN_W, EDGE, FILL, NOTCH = 0.9, 380, 12, 0.84, 0.46
	win._w, win._minW, win._searchW = W, 392, 210
	local function autofit(gripping)
		local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
		if vp.X < 50 or vp.Y < 50 or not win._footer then return end
		-- a notched phone's safe area is smaller than its viewport. AbsoluteSize lags a resize, so it is also listened to.
		local safe = gui.AbsoluteSize
		if safe.X > 50 and safe.Y > 50 then vp = Vector2.new(math.min(vp.X, safe.X), math.min(vp.Y, safe.Y)) end
		local base, zoom = cfg.Scale or 1, win._zoom -- zoom = the grip's wanted width, as a factor of W
		local fit = math.min(base, (vp.X - 84) / W, (vp.Y - 84) / 660)
		local compact = math.min(fit, zoom or fit) < COMPACT_AT * base
		local scale, w, listH = zoom or fit, W, LIST_H
		if compact then
			local room = vp.X - EDGE * 2
			-- ⭐ A COMPACT PANEL MUST NOT EAT THE SCREEN (2026-12-28, a customer: "Why we made it so big? It's
			-- like my full screen"). `room` is everything the viewport has, so the panel asked for ALL of it:
			-- on a 700-wide window w came out 676 = 96% of the screen. Ask for FILL of the width instead.
			-- MIN_W still wins on a truly narrow phone, and the scale line below still measures against the
			-- REAL room, so a panel can never overflow -- it just stops claiming the whole display.
			local want = math.max(math.min(room, vp.X * FILL), MIN_W)
			-- ⭐ `target` is the ON-SCREEN width being asked for, and the `target / w` term is what makes a grip
			-- or Size row below 100% actually shrink the panel (2026-12-28, user "di mobile udah di 60% ga bisa
			-- ngecilin lagi"). MIN_W is a LAYOUT floor -- w may not go under it or the rows break -- so once the
			-- asked width falls below it the SCALE has to carry the rest. Without this term w stopped at MIN_W
			-- with scale pinned at 1, so on a 640-wide phone the panel bottomed out at 380px = 59% of the screen
			-- and every lower setting did nothing. For an unzoomed panel target == w, so the term is a no-op and
			-- the automatic sizing above is untouched.
			local target = math.min(W * (zoom or base), want)
			scale = math.max(base, zoom or base)
			w = math.clamp(target / scale, MIN_W, W)
			scale = math.min(scale, room / w, target / w) -- under MIN_W: only now does the text shrink
			listH = math.clamp((vp.Y - EDGE * 2) / scale - 154, 96, LIST_H) -- 154 = compact nav + status + tabs + footer
		end
		w = math.floor(w)
		win._w, win._scrollMaxH = w, math.floor(listH)
		-- ⭐ the pill is sized in PANEL space but drawn at `scale`, so its cap has to be an ON-SCREEN one: a flat
		-- 392 was 56% of a 700-wide screen (user 2026-12-28 "notch di atas pas minimize, di screen kecil gede
		-- banget"). 240 is the floor -- the header row (menu, title, search) still fits at that width.
		win._minW = math.floor(math.clamp(math.min(392, vp.X * NOTCH / scale, (vp.X - EDGE * 2) / scale), 240, 392))
		RESP.compact, RESP.narrow = compact, compact and w < 600
		win._scale.Scale = scale
		for _, t in ipairs({ RESP.rows, RESP.descs, RESP.left, RESP.panels, RESP.boxes, RESP.lists, TEXTS }) do -- forget what the caller destroyed
			for o in pairs(t) do if not o:IsDescendantOf(gui) then t[o] = nil end end
		end
		for d in pairs(RESP.descs) do d.Visible = not compact end
		for row, refs in pairs(RESP.rows) do respRow(row, refs) end
		for _, g in ipairs(RESP.grids) do respGrid(g) end
		for _, h in ipairs(RESP.heads) do respHead(h) end
		win:_respChrome()
		win._bodyH = nil -- re-measured on the next expand
		if not gripping then
			if not win._dragged then
				win._restorePos = compact and UDim2.fromOffset(math.max(0, math.floor((vp.X - w * scale) / 2)), EDGE)
					or UDim2.fromOffset(60, 60)
			elseif compact then -- a dragged panel must stay reachable after the window shrinks
				local pos = win._restorePos
				win._restorePos = UDim2.fromOffset(math.clamp(pos.X.Offset, 0, math.max(0, vp.X - w * scale)),
					math.clamp(pos.Y.Offset, 0, math.max(0, vp.Y - 64)))
			end
		end
		if not win._accordion then
			panel.Size = UDim2.new(0, win._min and win._minW or w, 0, 0)
			if not win._min and not gripping then tween(panel, { Position = win._restorePos }, TweenInfo.new(0)) end
		end
	end
	-- the minimised pill stays centred when the viewport or zoom changes (window resized / restored): its
	-- spot used to be an absolute offset computed once. Drag is off while minimised, so centring is always right.
	local function centerMin()
		if not win._min or win._accordion then return end
		-- the VIEWPORT width, not the ScreenGui's AbsoluteSize: that one lags the resize (measured: still 800
		-- with the viewport already 1920, so the pill centred on the old width). The gui ignores the inset,
		-- so its width IS the viewport's.
		local cam = workspace.CurrentCamera
		local w = (cam and cam.ViewportSize.X) or 0
		if w <= 0 then w = (panel.Parent and panel.Parent.AbsoluteSize.X) or 1280 end
		panel.Position = UDim2.fromOffset(math.floor((w - win._minW * win._scale.Scale) / 2), 20)
	end
	listen(win._scale:GetPropertyChangedSignal("Scale"), centerMin)
	if workspace.CurrentCamera then
		local vpc = listen(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), function()
			autofit()
			centerMin()
		end)
		listen(gui.Destroying, function() vpc:Disconnect() end)
		listen(gui:GetPropertyChangedSignal("AbsoluteSize"), function() autofit(); centerMin() end)
	end

	-- soft drop shadow behind the panel (9-slice); low intensity for a gentle blur
	local shadow = new("ImageLabel", { Parent = gui, BackgroundTransparency = 1, ZIndex = 0,
		Image = "rbxassetid://6014261993", ImageColor3 = Color3.new(0, 0, 0), ImageTransparency = 0.84,
		ScaleType = Enum.ScaleType.Slice, SliceCenter = Rect.new(49, 49, 450, 450) })

	-- MOVE + RESIZE handles float from the ScreenGui, NOT the panel — the panel's vertical
	-- UIListLayout would otherwise capture them and stack them (the glitch). Floating here also
	-- lets them hide with the panel and on minimise, and never get clipped.
	local moveH = new("TextButton", { Parent = gui, BackgroundTransparency = 1, Text = "", ZIndex = 45,
		AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(70, 22), AutoButtonColor = false })
	local mhFrame = new("Frame", { Parent = moveH, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	local mh = vlist(mhFrame, 3)
	mh.HorizontalAlignment = Enum.HorizontalAlignment.Center; mh.VerticalAlignment = Enum.VerticalAlignment.Center
	local gripBars = {}
	for i = 1, 2 do
		gripBars[i] = new("Frame", { Parent = mhFrame, LayoutOrder = i, BackgroundColor3 = INK,
			BorderSizePixel = 0, Size = UDim2.fromOffset(i == 1 and 42 or 26, 4) })
		corner(gripBars[i], 2)
	end
	-- resize grip: two nested diagonal strokes, matching the design's corner SVG (not a filled ◢)
	local resizeH = new("TextButton", { Parent = gui, BackgroundTransparency = 1, Text = "", ZIndex = 45,
		AnchorPoint = Vector2.new(1, 1), Size = UDim2.fromOffset(26, 26), AutoButtonColor = false })
	local rGrip = new("Frame", { Parent = resizeH, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -5, 1, -5), Size = UDim2.fromOffset(13, 13) })
	local rl1 = new("Frame", { Parent = rGrip, BackgroundColor3 = INK, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(16, 1.6), Rotation = -45 })
	local rl2 = new("Frame", { Parent = rGrip, BackgroundColor3 = INK, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(9.25 / 13, 9.25 / 13), Size = UDim2.fromOffset(8, 1.6), Rotation = -45 })
	microFade(moveH, gripBars)
	microFade(resizeH, { rl1, rl2 })

	-- Heartbeat (not changed-signals): AutomaticSize shifts AbsolutePosition a frame late, so a
	-- signal-based follow lags. One cheap per-frame follow keeps shadow + handles exactly pinned.
	-- ⭐ DIRECTIONAL, not a halo (2026-09-21). This spread SH=34 evenly on all four sides with no
	-- vertical offset, which is what made it read as a glow rather than a cast shadow. Same shape as the
	-- dropdown menu's fix, scaled to the panel: less bleed above than below, plus a small drop.
	local SH, SH_TOP, SH_BOT, SH_DROP = 20, 12, 30, 6
	local uiConn = listen(RunService.Heartbeat, function()
		if not panel.Parent then return end
		local px, py = panel.Position.X.Offset, panel.Position.Y.Offset
		local s = panel.AbsoluteSize
		shadow.Position = UDim2.fromOffset(px - SH, py - SH_TOP + SH_DROP)
		shadow.Size = UDim2.fromOffset(s.X + SH * 2, s.Y + SH_TOP + SH_BOT)
		shadow.Visible = panel.Visible
		local show = panel.Visible and not win._min and not win._morphing
		moveH.Visible = show; resizeH.Visible = show
		moveH.Position = UDim2.fromOffset(px + s.X / 2, py + s.Y - 7)
		resizeH.Position = UDim2.fromOffset(px + s.X, py + s.Y)
		-- when maximized and not mid-accordion: the body must auto-size so it shrinks with the
		-- list. Force it back if an interrupted accordion left it fixed (the stuck-tall-height /
		-- footer-gap bug), then keep the list height matched to the active tab's content.
		if not win._min and not win._accordion then
			local b = win._body
			-- AutomaticSize treats Size.Offset as a MINIMUM, so the accordion's leftover fixed
			-- height pins the body tall. Clear it so the body shrinks to its content.
			if b and (b.AutomaticSize ~= Enum.AutomaticSize.Y or b.Size.Y.Offset ~= 0) then
				b.AutomaticSize = Enum.AutomaticSize.Y
				b.Size = UDim2.new(1, 0, 0, 0)
				b.ClipsDescendants = false
			end
			if win._fitScroll then win._fitScroll() end
		end
	end)
	listen(gui.Destroying, function() uiConn:Disconnect() end)

	-- NAVBAR ---------------------------------------------------------------
	local nav = new("Frame", { Parent = panel, LayoutOrder = 1, BackgroundColor3 = ACCENT,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 64), Active = true })
	corner(nav, 4)   -- rounds the panel's TOP corners even if ClipsDescendants doesn't round
	local navL = new("Frame", { Parent = nav, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 36, 0.5, 0), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0,0) })
	hlist(navL, 16).VerticalAlignment = Enum.VerticalAlignment.Center
	-- hamburger / minimize glyph
	local burger = new("TextButton", { Parent = navL, LayoutOrder = 1, BackgroundTransparency = 1,
		Text = "", Size = UDim2.fromOffset(28, 24), AutoButtonColor = false })
	local bcol = new("Frame", { Parent = burger, BackgroundTransparency = 1, Size = UDim2.fromScale(1,1) })
	local bl = vlist(bcol, 5); bl.HorizontalAlignment = Enum.HorizontalAlignment.Left
	bl.VerticalAlignment = Enum.VerticalAlignment.Center
	for i = 1, 3 do
		new("Frame", { Parent = bcol, LayoutOrder = i, BackgroundColor3 = INK, BorderSizePixel = 0,
			Size = UDim2.fromOffset(i == 3 and 16 or 24, 2.5) })
	end
	-- optional logo/icon (image) before the title; set Title="" for an icon-only header
	if cfg.Icon then
		local icon = new("ImageLabel", { Parent = navL, LayoutOrder = 2, BackgroundTransparency = 1,
			Image = cfg.Icon, Size = UDim2.fromOffset(cfg.IconSize or 30, cfg.IconSize or 30),
			ScaleType = Enum.ScaleType.Fit })
		if cfg.IconCorner ~= false then corner(icon, cfg.IconCorner or 8) end
		win._icon = icon
	end
	local titleWrap = new("Frame", { Parent = navL, LayoutOrder = 3, BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0,0) })
	local t = label(titleWrap, string.upper(tostring(cfg.Title or "MODKIT")), cfg.TitleSize or 26, Enum.FontWeight.Heavy, INK)
	t.FontFace = bodyFont(Enum.FontWeight.Heavy)
	titleWrap.Visible = (t.Text ~= "")
	win._title = t
	-- SEARCH over every tab; the matches are the REAL rows, usable in place, not copies. At rest it is only the icon (a
	-- field sitting in the header all the time is too heavy); it slides open on a tap or Ctrl+F and folds away when empty.
	if cfg.Search ~= false then
		local sb = new("Frame", { Parent = nav, BackgroundColor3 = INK, BackgroundTransparency = 1, BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0), Size = UDim2.fromOffset(32, 32),
			ClipsDescendants = true, Visible = not cfg.Minimized })
		corner(sb, 6)
		local mag = new("TextButton", { Parent = sb, BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
			Size = UDim2.fromOffset(32, 32), ZIndex = 2 })
		local mi = makeIcon(mag, "search", 16)
		mi.AnchorPoint = Vector2.new(0.5, 0.5); mi.Position = UDim2.fromScale(0.5, 0.5)
		local box = new("TextBox", { Parent = sb, BackgroundTransparency = 1, Position = UDim2.fromOffset(32, 0), Visible = false,
			Size = UDim2.new(1, -62, 1, 0), Text = "", TextColor3 = INK,
			PlaceholderColor3 = INK:Lerp(ACCENT, 0.3), FontFace = bodyFont(Enum.FontWeight.Medium), TextSize = 12,
			ClearTextOnFocus = false, ClipsDescendants = true, TextXAlignment = Enum.TextXAlignment.Left })
		say(box, cfg.SearchText or "Search", false, "PlaceholderText")
		local clear = new("TextButton", { Parent = sb, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Text = "",
			Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(30, 32), AutoButtonColor = false, Visible = false })
		local cx = makeIcon(clear, "x", 13)
		cx.AnchorPoint = Vector2.new(0.5, 0.5); cx.Position = UDim2.fromScale(0.5, 0.5)
		local isOpen = false
		function win._openSearch(v, focus)
			if v ~= isOpen then
				isOpen = v
				win._searchOpen = v
				box.Visible, clear.Visible = v, v
				tween(sb, { Size = UDim2.fromOffset(v and win._searchW or 32, 32), BackgroundTransparency = v and 0.92 or 1 },
					TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out))
			end
			if v and focus then box:CaptureFocus() end
		end
		listen(mag.MouseButton1Click, function() win._openSearch(true, true) end)
		listen(mag.MouseEnter, function() if not isOpen then tween(sb, { BackgroundTransparency = 0.9 }) end end)
		listen(mag.MouseLeave, function() if not isOpen then tween(sb, { BackgroundTransparency = 1 }) end end)
		listen(clear.MouseButton1Click, function() box.Text = ""; win._openSearch(false) end)
		listen(box.FocusLost, function() if box.Text == "" then win._openSearch(false) end end)
		local ticket = 0
		listen(box:GetPropertyChangedSignal("Text"), function()
			if box.Text ~= "" then win._openSearch(true) elseif not box:IsFocused() then win._openSearch(false) end
			ticket += 1
			local mine = ticket
			task.delay(0.1, function() if mine == ticket and gui.Parent then win:_runSearch() end end) -- once per pause, not per key
		end)
		win._searchWrap, win._searchBox = sb, box
	end

	-- SESSION SUBSTRIP -----------------------------------------------------
	local sub = new("Frame", { Parent = panel, LayoutOrder = 2, BackgroundColor3 = ACCENT,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 48) })
	local subTopB = new("Frame", { Parent = sub, BackgroundColor3 = INK, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1.5), Position = UDim2.fromScale(0, 0) })
	local subBotB = new("Frame", { Parent = sub, BackgroundColor3 = INK, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1.5), Position = UDim2.new(0, 0, 1, -1.5) })
	-- Minimised, the whole strip opens the menu. Open, only the gear at its end is a control: the menu's own settings.
	local stripBtn = new("TextButton", { Parent = sub, BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1), ZIndex = 5, Visible = false })
	local subL = new("Frame", { Parent = sub, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(20, 0), Size = UDim2.new(1, -90, 1, 0) })
	hlist(subL, 12).VerticalAlignment = Enum.VerticalAlignment.Center
	local avatar
	if cfg.Avatar then   -- customizable image slot
		avatar = new("ImageLabel", { Parent = subL, LayoutOrder = 1, BackgroundTransparency = 1,
			Image = cfg.Avatar, Size = UDim2.fromOffset(26, 26), ScaleType = Enum.ScaleType.Crop })
	else
		avatar = new("TextLabel", { Parent = subL, LayoutOrder = 1, BackgroundTransparency = 1,
			Size = UDim2.fromOffset(26, 26), Text = cfg.AvatarText or "W", TextColor3 = INK, FontFace = bodyFont(), TextSize = 12 })
	end
	local avatarStroke = stroke(avatar, 1.5, INK); corner(avatar, 6)
	win._avatar = avatar
	avatar.Visible = cfg.ShowAvatar ~= false   -- ShowAvatar = false hides the "W"/image slot
	local sesWrap = new("Frame", { Parent = subL, LayoutOrder = 2, BackgroundTransparency = 1, Size = UDim2.new(0, 0, 1, 0) })
	new("UIFlexItem", { Parent = sesWrap, FlexMode = Enum.UIFlexMode.Fill })
	local dot = new("Frame", { Parent = sesWrap, BackgroundColor3 = INK, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(7, 7) })
	tween(dot, { BackgroundTransparency = 0.7 },
		TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true))
	local ses = label(sesWrap, "", 11, Enum.FontWeight.Medium, INK)
	ses.AutomaticSize = Enum.AutomaticSize.None -- fills the strip up to the gear and ends in "..." instead of running under it
	ses.Position, ses.Size, ses.TextTruncate = UDim2.fromOffset(14, 0), UDim2.new(1, -14, 1, 0), Enum.TextTruncate.AtEnd
	win._ses = ses
	win:SetSubTitle(cfg.SubTitle or "Session Active · Wanderer")
	local gear = new("TextButton", { Parent = sub, BackgroundColor3 = INK, BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
		BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 60, 1, 0), ZIndex = 6,
		Visible = cfg.Settings ~= false })
	local gi = makeIcon(gear, "sliders-horizontal", 16)
	gi.AnchorPoint = Vector2.new(0.5, 0.5); gi.Position = UDim2.fromScale(0.5, 0.5)
	local subArrow = makeIcon(sub, "chevron-down", 16)
	subArrow.AnchorPoint = Vector2.new(1, 0.5); subArrow.Position = UDim2.new(1, -22, 0.5, 0); subArrow.Visible = false
	win._subL, win._subArrow, win._stripBtn, win._gear, win._gearIcon = subL, subArrow, stripBtn, gear, gi
	win._gearOn = cfg.Settings ~= false
	listen(stripBtn.MouseButton1Click, function() if win._min then win:_toggleMin() end end)
	listen(gear.MouseButton1Click, function() win:_toggleSettings() end)
	listen(gear.MouseEnter, function() win._gearHover = true; win:_gearStyle() end)
	listen(gear.MouseLeave, function() win._gearHover = false; win:_gearStyle() end)
	-- refs for the minimise animation: navbar shrinks, substrip inverts to ink bg / aqua ink
	win._nav, win._navL, win._sub = nav, navL, sub
	win._subBorders = { subTopB, subBotB }
	win._subInkText = { ses }
	if avatar:IsA("TextLabel") then table.insert(win._subInkText, avatar) end
	win._subInkFill = { dot }
	win._avatarStroke = avatarStroke

	-- BODY (collapses on minimize) ----------------------------------------
	-- ⭐ TRANSPARENT, NOT ACCENT-PAINTED (2026-09-23, user "roundednya yg atas doang yg bawahnya engga").
	-- MEASURED: panel is 772x558 with corner=4 and ClipsDescendants, but Roblox clips to the RECTANGLE --
	-- UICorner only rounds an element's OWN background, it does not clip children to that shape. This body
	-- reaches the panel's bottom edge (bottomGap=0) and was painted opaque with corner=NONE, so its square
	-- corners covered the panel's rounded ones. The header survived only because it carries a corner itself.
	-- It is the SAME colour as the panel, so dropping its fill changes nothing visible and lets the panel's
	-- own rounding show on all four corners.
	local body = new("Frame", { Parent = panel, LayoutOrder = 3, BackgroundTransparency = 1,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	vlist(body, 0)
	win._body = body

	-- TAB BAR. The bottom border must live OUTSIDE the tab row's layout — a full-width border
	-- inside the horizontal layout counts as a layout item and pushes every tab off the edge.
	local tabBar = new("Frame", { Parent = body, LayoutOrder = 1, BackgroundColor3 = ACCENT,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 46) })
	new("Frame", { Parent = tabBar, BackgroundColor3 = INK, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1.5), Position = UDim2.new(0, 0, 1, -1.5) })
	-- leave the bottom 1.5px free so the tab buttons don't cover the border line
	local tabsRow = new("Frame", { Parent = tabBar, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -1.5) })
	-- the block marking the open tab SLIDES between tabs; the tabs themselves are placed by _layoutTabs
	local tabMark = new("Frame", { Parent = tabsRow, BackgroundColor3 = INK, BackgroundTransparency = 1, BorderSizePixel = 0 })
	win._tabBar, win._tabStrip, win._tabMark = tabsRow, tabBar, tabMark

	-- ⭐ PAGE HEADER, OPT-IN PER TAB (2026-09-22, user "header tetep ada untuk config"). Removed
	-- wholesale on 2026-09-21 because it restated the highlighted tab button on every page and ate
	-- ~110px above the first control — which still holds for most tabs. Config wants it as a title
	-- block, so it is back as CreateTab{ Header = true } and hidden everywhere else. The three label
	-- writers stay nil-safe, so a build that never opts in still runs.
	local header = new("Frame", { Parent = body, LayoutOrder = 2, BackgroundTransparency = 1, Visible = false,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	pad(header, 8, 24, 6, 24)
	local hrow = hlist(header, 12); hrow.VerticalAlignment = Enum.VerticalAlignment.Bottom
	local hL = new("Frame", { Parent = header, LayoutOrder = 1, BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(0, 0, 0, 0) })
	new("UIFlexItem", { Parent = hL, FlexMode = Enum.UIFlexMode.Fill })
	vlist(hL, 2)
	local cat = label(hL, "CATEGORY — EDITING", 10, Enum.FontWeight.Medium, INK)
	cat.LayoutOrder = 1; cat.TextTransparency = 0.47
	-- Crop the Anton em-box's empty bottom (descender space): top-align + a box shorter than the
	-- font size so the caps hug the box, with no wasted vertical padding under the title.
	local bigTitle = new("TextLabel", { Parent = hL, LayoutOrder = 2, BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 0, 66), Text = "",
		TextColor3 = INK, FontFace = displayFont(), TextSize = 80, ClipsDescendants = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top })
	local hR = new("Frame", { Parent = header, LayoutOrder = 2, BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0,0) })
	local hRl = vlist(hR, 5); hRl.HorizontalAlignment = Enum.HorizontalAlignment.Right
	local countLbl = new("TextLabel", { Parent = hR, LayoutOrder = 1, BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0,0), Text = "✳ 0 ACTIVE",
		TextColor3 = INK, FontFace = displayFont(), TextSize = 15, TextXAlignment = Enum.TextXAlignment.Right })
	local sub2 = label(hR, "TOGGLES ENABLED", 9.5, Enum.FontWeight.Medium, INK)
	sub2.LayoutOrder = 2; sub2.TextTransparency = 0.53; sub2.TextXAlignment = Enum.TextXAlignment.Right
	win._catLbl, win._bigTitle, win._countLbl, win._header = cat, bigTitle, countLbl, header
	-- accent bar (indented under the title); hidden with the header it belongs to
	local barWrap = new("Frame", { Parent = body, LayoutOrder = 3, BackgroundTransparency = 1, Visible = false,
		Size = UDim2.new(1, 0, 0, 8) })
	new("Frame", { Parent = barWrap, BackgroundColor3 = INK, BorderSizePixel = 0,
		Size = UDim2.new(0, 200, 0, 2.5), Position = UDim2.fromOffset(24, 2) })
	win._headerBar = barWrap
	-- LIST (scrolling; holds one page per tab)
	local scroll = new("ScrollingFrame", { Parent = body, LayoutOrder = 4, BackgroundTransparency = 1,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6,
		ScrollBarImageColor3 = INK, ScrollBarImageTransparency = 0.6,
		ScrollingDirection = Enum.ScrollingDirection.Y })
	local scrollLayout = vlist(scroll, 0)
	win._scroll = scroll
	win._scrollMaxH = LIST_H
	-- Frame height = min(content, max): a short tab hugs its content (no empty gap above the
	-- footer); a tall tab caps at max and scrolls. ScrollingFrame's own AutomaticSize ignores
	-- UISizeConstraint, so we size the frame from the layout's content size ourselves.
	-- what a search with no match shows
	win._empty = new("TextLabel", { Parent = scroll, LayoutOrder = 9999, BackgroundTransparency = 1, Visible = false,
		Size = UDim2.new(1, 0, 0, 96), Text = "", TextColor3 = INK, TextTransparency = 0.25, TextWrapped = true,
		FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 13 })
	local function fitScroll()
		-- AbsoluteContentSize is screen pixels (scaled by the panel UIScale); scroll.Size.Offset is
		-- LOCAL/unscaled. De-scale it, else the frame is over-sized after a zoom and leaves a gap
		-- above the footer when a short tab follows a tall one.
		local contentH = scrollLayout.AbsoluteContentSize.Y / math.max(win._scale.Scale, 0.01)
		-- _holdH: while searching the panel keeps the height it had, so it does not jump with every letter
		scroll.Size = UDim2.new(1, 0, 0, math.min(math.max(contentH, win._holdH or 0), win._scrollMaxH))
	end
	listen(scrollLayout:GetPropertyChangedSignal("AbsoluteContentSize"), fitScroll)
	win._fitScroll = fitScroll
	task.defer(fitScroll)

	-- FOOTER (static height, not AutomaticSize)
	local footer = new("Frame", { Parent = body, LayoutOrder = 5, BackgroundColor3 = ACCENT,
		BackgroundTransparency = 0, Size = UDim2.new(1, 0, 0, 48) })
	corner(footer, 4)   -- rounds the panel's BOTTOM corners (top corners hidden behind the list)
	new("Frame", { Parent = footer, BackgroundColor3 = INK, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1.5), Position = UDim2.fromScale(0, 0) })
	local footerText = cfg.Footer or ("BUILD " .. (cfg.Build or "1.0") .. " · STANDALONE")
	local fL = label(footer, tostring(footerText), 10, Enum.FontWeight.Medium, INK)
	fL.AnchorPoint = Vector2.new(0, 0.5); fL.Position = UDim2.new(0, 24, 0.5, 0); fL.TextTransparency = 0.35
	win._footer, win._footerL = footer, fL
	-- keyboard hint removed; only shows a right-side footer if you explicitly pass FooterRight
	if cfg.FooterRight then
		local fR = label(footer, tostring(cfg.FooterRight), 10, Enum.FontWeight.Medium, INK)
		fR.AnchorPoint = Vector2.new(1, 0.5); fR.Position = UDim2.new(1, -24, 0.5, 0); fR.TextXAlignment = Enum.TextXAlignment.Right
		win._footerR = fR
	end

	-- interactions ---------------------------------------------------------
	bindDrag(nav, panel, "move", function(startPos, d)
		if win._min then return end
		panel.Position = UDim2.fromOffset(startPos.X + d.X, startPos.Y + d.Y)
		win._restorePos = panel.Position; win._dragged = true
	end)
	bindDrag(moveH, panel, "move", function(startPos, d)
		if win._min then return end
		panel.Position = UDim2.fromOffset(startPos.X + d.X, startPos.Y + d.Y)
		win._restorePos = panel.Position; win._dragged = true
	end)
	-- Resize: capture the LIVE width + list height at grab time. Using the constant LIST_H as
	-- the baseline made a second drag snap the list back to 352 (the "footer expands" jump).
	do
		local startInput, startScale
		local function move(i)
			local d = i.Position - startInput
			win._zoom = math.clamp(startScale + (d.X + d.Y) / 1500, ZOOM_MIN, 1.8) -- zooms; under 0.9 it narrows, then scales
			autofit(true)
		end
		listen(resizeH.InputBegan, function(i)
			if win._min then return end
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				startInput = i.Position; startScale = win._scale.Scale * win._w / W
				dragTrack(resizeH, move)
				onRelease(i, function()
					dragTrack(resizeH, nil)
					if not win._zoom then return end -- pressed without dragging: still on automatic size
					win._zoom = math.floor(win._zoom * 20 + 0.5) / 20 -- the Size row's steps
					autofit(true)
					win:_pref("zoom", win._zoom)
					if win._sizeRow then win._sizeRow:Set(math.floor(win._zoom * 100 + 0.5)) end
				end)
			end
		end)
	end
	listen(burger.MouseButton1Click, function()
		if win._useFab then win:SetOpen(false) else win:_toggleMin() end
	end)

	-- MENU BUTTON: what the closed menu becomes when the user prefers it over the pill. Drag to place, tap to open.
	local fab = new("TextButton", { Parent = gui, ZIndex = 46, Visible = false, Text = "", AutoButtonColor = false,
		BackgroundColor3 = INK, BorderSizePixel = 0, Size = UDim2.fromOffset(48, 48) })
	-- ⭐ the button was a flat square with a hairline (2026-12-28, user "small buttonnya bs ga ya di perbarui lagi
	-- supaya keliatan lebih menarik"). It gets the panel's own soft shadow, a vertical sheen, and it answers the
	-- pointer: UIScale is free here because, unlike the panel, nothing else scales this object.
	-- ⭐ A CIRCLE, NOT A ROUNDED SQUARE (2026-12-28, second pass: user "bisa di improve lagi ini"). A 48px square
	-- at radius 16 reads as a cropped tile over the game world; at 24 it is a true circle and looks placed rather
	-- than left over. The halo is a bigger circle sitting BEHIND the glyph (ZIndex 0 against its default 1) and
	-- outside the button's own bounds -- a TextButton does not clip, so it spills as a soft accent ring. It also
	-- flashes once when the panel lands in the button, which is what points the eye at where the menu went.
	corner(fab, 24)
	local fabStroke = stroke(fab, 1.5, ACCENT, 0.4)
	new("UIGradient", { Parent = fab, Rotation = 90,
		Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(206, 206, 206)) })
	-- the ring is a STROKE on an empty frame, not a filled circle: ZIndexBehavior here is Sibling, so a child
	-- draws over its parent -- a filled halo would wash 12% accent across the whole button and the glyph with it.
	local fabHalo = new("Frame", { Parent = fab, ZIndex = 0, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 14, 1, 14) })
	corner(fabHalo, 32)
	local fabRing = stroke(fabHalo, 2, ACCENT, 0.72)
	local fabScale = new("UIScale", { Parent = fab, Scale = 1 })
	win._fabHalo = fabRing
	local fabShadow = new("ImageLabel", { Parent = gui, ZIndex = 45, BackgroundTransparency = 1, Visible = false,
		Image = "rbxassetid://6014261993", ImageColor3 = Color3.new(0, 0, 0), ImageTransparency = 0.8,
		ScaleType = Enum.ScaleType.Slice, SliceCenter = Rect.new(49, 49, 450, 450) })
	win._fabScale, win._fabShadow, win._fabStroke = fabScale, fabShadow, fabStroke
	local function fabState(hover, press)
		tween(fabScale, { Scale = press and 0.9 or (hover and 1.08 or 1) }, POP)
		tween(fabStroke, { Transparency = (hover or press) and 0 or 0.4 }, REVEAL)
		tween(fabRing, { Transparency = (hover or press) and 0.35 or 0.72 }, REVEAL)
	end
	win._fabState = fabState
	listen(fab.MouseEnter, function() fabState(true, false) end)
	listen(fab.MouseLeave, function() fabState(false, false) end)
	if cfg.Icon then
		local fi = makeIcon(fab, cfg.Icon, 28)
		if fi then fi.AnchorPoint = Vector2.new(0.5, 0.5); fi.Position = UDim2.fromScale(0.5, 0.5) end
	else
		new("TextLabel", { Parent = fab, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), TextColor3 = ACCENT, ZIndex = 2,
			Text = string.upper(string.sub(tostring(cfg.Title or "N"), 1, 1)), FontFace = bodyFont(Enum.FontWeight.Heavy), TextSize = 24 })
	end
	win._fab, win._useFab = fab, prefs.button == true or (prefs.button == nil and cfg.MenuButton == true)
	function win._placeFab(x, y)
		local safe = gui.AbsoluteSize
		x = math.clamp(x or (tonumber(prefs.bx) or 0) * safe.X, 8, math.max(8, safe.X - 56))
		y = math.clamp(y or (tonumber(prefs.by) or 0.3) * safe.Y, 8, math.max(8, safe.Y - 56))
		fab.Position = UDim2.fromOffset(x, y)
		fabShadow.Position = UDim2.fromOffset(x - 14, y - 8)
		fabShadow.Size = UDim2.fromOffset(48 + 28, 48 + 30)
		fabShadow.Visible = fab.Visible
		return x / math.max(safe.X, 1), y / math.max(safe.Y, 1)
	end
	listen(fab.InputBegan, function(i)
		if i.UserInputType ~= Enum.UserInputType.MouseButton1 and i.UserInputType ~= Enum.UserInputType.Touch then return end
		local from, at, moved = i.Position, fab.Position, false
		fabState(false, true)   -- presses in, springs back on release (POP overshoots, so it reads as a button)
		dragTrack(fab, function(m)
			local d = m.Position - from
			if not moved and math.abs(d.X) + math.abs(d.Y) < 8 then return end -- a shaky tap is still a tap
			moved = true
			prefs.bx, prefs.by = win._placeFab(at.X.Offset + d.X, at.Y.Offset + d.Y)
		end)
		onRelease(i, function()
			dragTrack(fab, nil)
			fabState(false, false)
			if moved then win:_pref("bx", prefs.bx) else win:SetOpen(true) end
		end)
	end)
	listen(gui:GetPropertyChangedSignal("AbsoluteSize"), function() win._placeFab() end)

	-- toggle-menu hotkey
	win._key = cfg.ToggleKey or Enum.KeyCode.F4
	pcall(function() if prefs.key then win._key = Enum.KeyCode[prefs.key] end end)
	listen(UserInputService.InputBegan, function(i, gpe)
		if gpe or win._capturing then return end -- _capturing: a Keybind row is listening, this press is for it
		if i.KeyCode == Enum.KeyCode.F and win._searchBox and panel.Visible and not win._min
			and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
			task.defer(win._openSearch, true, true) -- deferred, or the F itself is typed into the box
			return
		end
		if i.KeyCode == win._key then
			if win._useFab then win:SetOpen(not win:IsOpen()); return end
			panel.Visible = not panel.Visible
			if not panel.Visible and win._closePopup then win._closePopup(); win._openDropdown = nil; win._closePopup = nil end
		end
	end)

	-- initial state (Minimized = true starts collapsed) + slide-down entry with ease-out --------
	win._restorePos = UDim2.fromOffset(60, 60)   -- where the maximized panel rests
	win._autofit = autofit
	-- LANGUAGE: the user's pick, else the player's region, else English. The region is a web call: the menu opens with
	-- last time's answer and switches in place if a new one comes back.
	win._strings, win._languages, win._langRows = cfg.Strings, cfg.Languages, {}
	if cfg.Strings then
		win._lang, win._autoLang = prefs.lang or "auto", prefs.region or "en"
		win:_applyLanguage()
		task.spawn(function()
			local ok, region = pcall(function() return game:GetService("LocalizationService"):GetCountryRegionForPlayerAsync(Players.LocalPlayer) end)
			if not ok or type(region) ~= "string" or not gui.Parent then return end
			local lang = REGIONS[region]
			win._autoLang = lang and cfg.Strings[lang] and lang or "en"
			if prefs.region ~= win._autoLang then win:_pref("region", win._autoLang) end
			win:_applyLanguage()
		end)
	end
	autofit() -- every part exists now
	local restPos = win._restorePos
	if cfg.Minimized then
		win._min = true
		body.Visible = false
		body.AutomaticSize = Enum.AutomaticSize.None
		body.Size = UDim2.new(1, 0, 0, 0)
		panel.Size = UDim2.new(0, win._minW, 0, 0)
		win:_setMinStyle(true, TweenInfo.new(0))   -- apply minimized styling instantly
		-- fab.Visible has to be set BEFORE _placeFab, which reads it to match the shadow
		if win._useFab then panel.Visible = false; fab.Visible = true; win._placeFab() end
		local vpx = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.X) or 1280
		restPos = UDim2.fromOffset(math.floor((vpx - win._minW * win._scale.Scale) / 2), 20)   -- the on-screen (scaled) width
	end
	panel.Position = UDim2.fromOffset(restPos.X.Offset, restPos.Y.Offset - 64)   -- start above the rest spot
	tween(panel, { Position = restPos }, TweenInfo.new(0.55, Enum.EasingStyle.Quint, Enum.EasingDirection.Out))

	return win
end

-- the window parts that are not rows: bar heights, tabs, page rhythm
function NEON:_respChrome()
	local c = RESP.compact
	if not self._min then
		self._nav.Size = UDim2.new(1, 0, 0, c and 48 or 64)
		self._navL.Position = UDim2.new(0, c and 20 or 36, 0.5, 0)
		self._sub.Size = UDim2.new(1, 0, 0, c and 36 or 48)
	end
	self._tabStrip.Size = UDim2.new(1, 0, 0, c and 40 or 46)
	if self._searchWrap then
		local used = self._navL.Position.X.Offset + self._navL.AbsoluteSize.X / math.max(self._scale.Scale, 0.01)
		self._searchW = math.clamp(self._w - used - 30, 90, 210)
		if self._searchOpen then self._searchWrap.Size = UDim2.fromOffset(self._searchW, 32) end
	end
	self._footer.Size = UDim2.new(1, 0, 0, c and 30 or 48)
	local function rhythm(tb)
		tb._list.Padding = UDim.new(0, c and 6 or 10)
		tb._pad.PaddingTop, tb._pad.PaddingBottom = UDim.new(0, c and 8 or 12), UDim.new(0, c and 8 or 12)
	end
	if self._setTab then rhythm(self._setTab) end
	for l in pairs(RESP.lists) do l.Padding = UDim.new(0, c and 6 or 10) end
	for _, tb in ipairs(self._tabs) do
		rhythm(tb)
	end
	self:_layoutTabs(true)
	if self._activeTab then self:_showHeader() end
end

-- TABS NEVER GET SQUEEZED (2026-12-27). While every name fits, they share the row evenly. Once one would not, only the
-- open tab keeps its name and the rest fold to their icons -- so a new tab costs an icon's width, not everyone's.
function NEON:_layoutTabs(instant)
	local n = #self._tabs
	if n == 0 then return end
	local w, need = self._w, 0
	local function natural(tb) local t = tr(tb._title); return (utf8.len(t) or #t) * 8 + (tb._icon and 22 or 0) + 18 end -- bold caps at 12px, about 8px each
	for _, tb in ipairs(self._tabs) do need = math.max(need, natural(tb)) end
	local fold = w / n < need
	local open = not RESP.searching and table.find(self._tabs, self._activeTab) and self._activeTab or nil
	local openW = open and fold and math.min(natural(open) + 18, w - (n - 1) * 34) or 0
	local rest = (w - openW) / (openW > 0 and n - 1 or n)
	local ti = TweenInfo.new(instant and 0 or 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local x = 0
	for _, tb in ipairs(self._tabs) do
		local tw = (tb == open and openW > 0) and openW or rest
		local place = { Position = UDim2.fromOffset(math.floor(x + 0.5), 0),
			Size = UDim2.new(0, math.floor(x + tw + 0.5) - math.floor(x + 0.5), 1, 0) }
		tween(tb._btn, place, ti)
		if tb == open then
			-- coming from "nothing open" it appears in place instead of flying in from the last tab
			if self._tabMark.BackgroundTransparency > 0.5 then self._tabMark.Position, self._tabMark.Size = place.Position, place.Size end
			place.BackgroundTransparency = 0
			tween(self._tabMark, place, ti)
		end
		-- a tab without an icon keeps its first letters when folded
		tb._lbl.Visible = not fold or tb == open or not tb._icon
		tb._lbl.Text = (fold and tb ~= open and not tb._icon) and string.upper(string.sub(tb._title, 1, 3)) or caps(tr(tb._title))
		x += tw
	end
	if not open then tween(self._tabMark, { BackgroundTransparency = 1 }, ti) end
	self._tabFold = fold
end
function NEON:_showHeader()
	local want = self._activeTab._header == true and not RESP.compact and not RESP.searching
	if self._header then self._header.Visible = want end
	if self._headerBar then self._headerBar.Visible = want end
end

function NEON:_setMinStyle(min, ti)
	if self._searchWrap then self._searchWrap.Visible = not min end
	local c = RESP.compact
	local ink = min and ACCENT or INK   -- substrip text/fill flips ink <-> aqua
	tween(self._nav, { Size = UDim2.new(1, 0, 0, (min or c) and 48 or 64) }, ti)          -- title padding shrinks
	tween(self._navL, { Position = UDim2.new(0, min and 22 or c and 20 or 36, 0.5, 0) }, ti)
	self._stripBtn.Visible, self._subArrow.Visible, self._gear.Visible = min, min, self._gearOn and not min
	tween(self._subArrow, { ImageColor3 = ink }, ti)
	tween(self._sub, { BackgroundColor3 = min and INK or ACCENT,
		Size = UDim2.new(1, 0, 0, min and 40 or c and 36 or 48) }, ti)                         -- substrip inverts colour
	for _, b in ipairs(self._subBorders) do tween(b, { BackgroundTransparency = min and 1 or 0 }, ti) end
	for _, e in ipairs(self._subInkText) do tween(e, { TextColor3 = ink }, ti) end
	for _, e in ipairs(self._subInkFill) do tween(e, { BackgroundColor3 = ink }, ti) end
	tween(self._avatarStroke, { Color = ink }, ti)
end

function NEON:_toggleMin()
	local panel, body = self._panel, self._body
	if self._closePopup then self._closePopup(); self._openDropdown = nil; self._closePopup = nil end
	self._accordion = true   -- suppress the Heartbeat's body auto-size restore while animating
	self._min = not self._min
	local DUR = 0.34
	local EASE = TweenInfo.new(DUR, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
	self:_setMinStyle(self._min, EASE)
	if self._min then
		-- accordion: freeze the body's live height, then tween it shut (panel auto-follows)
		self._bodyH = body.AbsoluteSize.Y
		body.AutomaticSize = Enum.AutomaticSize.None
		body.ClipsDescendants = true
		body.Size = UDim2.new(1, 0, 0, self._bodyH)
		tween(body, { Size = UDim2.new(1, 0, 0, 0) }, EASE)
		local w = self._minW
		self._restorePos = self._restorePos or panel.Position
		local dispW = w * self._scale.Scale   -- centred using the on-screen (scaled) width
		tween(panel, { Size = UDim2.new(0, w, 0, 0),
			Position = UDim2.fromOffset(math.floor((((workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.X) or panel.Parent.AbsoluteSize.X) - dispW) / 2), 20) }, EASE)
		task.delay(DUR, function() if self._min then body.Visible = false end; self._accordion = false end)
	else
		body.ClipsDescendants = true
		local targetH = self._bodyH
		if not targetH or targetH <= 0 then   -- never captured (e.g. started minimized): measure it
			body.AutomaticSize = Enum.AutomaticSize.Y
			body.Size = UDim2.new(1, 0, 0, 0)
			task.wait()
			targetH = body.AbsoluteSize.Y
		end
		body.AutomaticSize = Enum.AutomaticSize.None
		body.Size = UDim2.new(1, 0, 0, 0)
		body.Visible = true
		self._bodyH = targetH
		tween(body, { Size = UDim2.new(1, 0, 0, targetH) }, EASE)  -- accordion open
		tween(panel, { Size = UDim2.new(0, self._w, 0, 0), Position = self._restorePos }, EASE)
		task.delay(DUR, function()
			if not self._min then body.AutomaticSize = Enum.AutomaticSize.Y; body.Size = UDim2.new(1, 0, 0, 0); body.ClipsDescendants = false end
			self._accordion = false
		end)
	end
end

function NEON:_refreshCount()
	local n = 0
	for _, on in pairs(self._toggleStates) do if on then n += 1 end end
	if not self._countLbl then return end -- no header (see CreateWindow)
	self._countLbl.Text = "✳ " .. n .. " ACTIVE"
end

-- Which rows match: every word must appear, and at least one of them in the row's own text or its section title.
-- A tab name only narrows ("fishing webhook"), otherwise typing "fish" would list the whole Fishing tab.
-- Dropdown options count only when nothing else matched ("omega" finds the vehicle picker).
local function searchMatch(words, r, tabTitle, withOptions)
	local own = both(r.title) .. " " .. both(r.hint) .. " " .. r.words
	if r.section then own = own .. " " .. both(r.section.title) end
	if withOptions and type(r.cfg.Options) == "table" then
		for _, o in ipairs(r.cfg.Options) do own = own .. " " .. both(tostring(o)) end
	end
	local any = false
	for _, w in ipairs(words) do
		if string.find(own, w, 1, true) then any = true
		elseif not string.find(tabTitle, w, 1, true) then return false end
	end
	return any
end

function NEON:_closeAnyPopup()
	if self._closePopup then self._closePopup() end
	self._openDropdown, self._closePopup = nil, nil
end

function NEON:_runSearch()
	local words = {}
	for w in string.gmatch(low(self._searchBox.Text), "%S+") do words[#words + 1] = w end
	if #words == 0 then
		if RESP.searching then self:_endSearch(); self:_selectTab(self._activeTab) end
		return
	end
	self:_closeAnyPopup()
	if not RESP.searching then
		RESP.searching = true
		if self._activeTab then self._activeTab._y = self._scroll.CanvasPosition.Y end
		self._holdH = self._scroll.Size.Y.Offset
		self._hid, self._opened = {}, {}
	end
	local pages, tabOf = self:_pages(), {}
	self:_gearStyle()
	for _, tb in ipairs(pages) do tabOf[tb._page] = tb end
	-- a row inside a group's panel belongs to that group's row, and so on up to the tab's page
	local function pageOf(r) local p = r.page; while RESP.boxes[p] do p = RESP.boxes[p] end return p end -- out of its section
	local function parentOf(r) local p = RESP.panels[pageOf(r)]; return p and p.row and RESP.rows[p.row], p end
	local function rootTab(r)
		local up = parentOf(r)
		while up do r = up; up = parentOf(r) end
		return tabOf[pageOf(r)]
	end
	local live, n = {}, 0
	for row, r in pairs(RESP.rows) do
		if row.Parent then live[row] = r; r.tab = rootTab(r) end
	end
	local function pass(withOptions)
		n = 0
		for _, r in pairs(live) do
			r.hit, r.path = false, false
			local up, on = r, r.tab ~= nil
			while up and on do on = up.app ~= false; up = parentOf(up) end -- hidden by the app, itself or its group
			if on and searchMatch(words, r, both(r.tab._title), withOptions) then r.hit = true; n += 1 end
		end
	end
	pass(false)
	if n == 0 then pass(true) end
	for _, r in pairs(live) do
		if r.hit then
			local up = parentOf(r)
			while up do up.path = true; up = parentOf(up) end
		end
	end
	local tabHit, secHit = {}, {}
	for row, r in pairs(live) do
		r.show = r.hit or r.path
		local up = parentOf(r)
		while up and not r.show do r.show = up.hit; up = parentOf(up) end -- the group itself matched: all of its rows
		rowVis(row, r)
		if r.show and r.tab then
			tabHit[r.tab] = true
			if r.section then secHit[r.section.frame] = true end
		end
	end
	-- a match inside a closed panel: open it (and close it again when the search ends)
	for page, p in pairs(RESP.panels) do
		local r = page.Parent and p.row and live[p.row]
		if r then
			if r.path and not p.isOpen() then p.set(true); self._opened[p] = true
			elseif not r.path and p.isOpen() and self._opened[p] then p.set(false); self._opened[p] = nil end
		end
	end
	for _, tb in ipairs(pages) do
		if not tb._cap then
			-- the tab's name over its matches; tapping it goes to that tab, at the first match
			local cap = new("TextButton", { Parent = tb._page, LayoutOrder = -1, Text = "", AutoButtonColor = false,
				BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24) })
			pad(cap, 0, 24, 0, 24); hlist(cap, 8)
			local cl = say(label(cap, "", 12, Enum.FontWeight.ExtraBold, INK), tb._title, true); cl.LayoutOrder = 1
			local ca = label(cap, "→", 14, Enum.FontWeight.Bold, INK); ca.LayoutOrder = 2
			listen(cap.MouseButton1Click, function() self:_openFromSearch(tb) end)
			tb._cap = cap
		end
		tb._cap.Visible = true
		tb._page.Visible = tabHit[tb] == true
		-- strips and headings are not rows: a heading stays with its matches, the rest steps aside
		for _, c in ipairs(tb._page:GetChildren()) do
			if c:IsA("GuiObject") and c ~= tb._cap and not RESP.rows[c] then
				if self._hid[c] == nil then self._hid[c] = c.Visible end
				c.Visible = self._hid[c] and secHit[c] == true
			end
		end
		if tb._refresh then tb._refresh() end
	end
	self:_layoutTabs()
	self._empty.Visible = n == 0
	self._empty.Text = tr("Nothing found for") .. " \"" .. self._searchBox.Text .. "\""
	self._scroll.CanvasPosition = Vector2.zero
	self:_showHeader()
	if self._fitScroll then task.defer(self._fitScroll) end
end

-- put everything back the way it was; the caller selects a tab afterwards
function NEON:_endSearch()
	RESP.searching = false
	self._holdH = nil
	for row, r in pairs(RESP.rows) do r.show = nil; if row.Parent then rowVis(row, r) end end
	for c, was in pairs(self._hid or {}) do if c.Parent then c.Visible = was end end
	for p in pairs(self._opened or {}) do p.set(false) end
	for _, tb in ipairs(self:_pages()) do if tb._cap then tb._cap.Visible = false end end
	self._hid, self._opened, self._empty.Visible = nil, nil, false
	if self._searchBox.Text ~= "" then self._searchBox.Text = "" end
end

function NEON:_openFromSearch(tab)
	local first
	for row, r in pairs(RESP.rows) do
		if r.tab == tab and r.show and not RESP.panels[r.page] and (not first or row.AbsolutePosition.Y < first.AbsolutePosition.Y) then first = row end
	end
	if tab == self._setTab and self._activeTab ~= tab then self._prevTab = self._activeTab end
	self:_selectTab(tab)
	if not first then return end
	task.delay(0.1, function() -- after the full tab has laid out
		if self._activeTab ~= tab or RESP.searching or not first.Parent then return end
		local s = self._scroll
		s.CanvasPosition = Vector2.new(0, math.max(0, s.CanvasPosition.Y + first.AbsolutePosition.Y - s.AbsolutePosition.Y - 8))
	end)
end

-- MENU SETTINGS: a page of its own behind the gear, not a tab. The same gear, or any tab, leaves it.
function NEON:_buildSettings()
	if not self._setTab then
		local page = new("Frame", { Parent = self._scroll, BackgroundTransparency = 1, Visible = false,
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
		local pp, pl = pad(page, 12, 0, 12, 0), vlist(page, 10)
		self._setTab = setmetatable({ _win = self, _page = page, _title = "Menu Settings", _pad = pp, _list = pl }, NEON._TabClass)
		self._setTab:_menuSettings()
		self:_respChrome()
	end
end
-- every page a search looks through: the tabs, and the menu's own settings
function NEON:_pages()
	local t = table.clone(self._tabs)
	if self._gearOn then self:_buildSettings(); t[#t + 1] = self._setTab end
	return t
end
function NEON:_toggleSettings()
	self:_buildSettings()
	if self._activeTab == self._setTab and not RESP.searching then self:_selectTab(self._prevTab)
	else
		if self._activeTab ~= self._setTab then self._prevTab = self._activeTab end
		self:_selectTab(self._setTab)
	end
end
function NEON:_gearStyle()
	local open = self._setTab ~= nil and self._activeTab == self._setTab and not RESP.searching
	tween(self._gear, { BackgroundTransparency = open and 0 or self._gearHover and 0.9 or 1 })
	tween(self._gearIcon, { ImageColor3 = open and ACCENT or INK })
end

-- LOOK ------------------------------------------------------------------------
function NEON:_pref(key, value)
	self._prefs[key] = value
	if self._prefSaving then return end
	self._prefSaving = true
	task.delay(0.6, function() -- one write per burst (a colour drag changes it 20 times a second)
		self._prefSaving = false
		pcall(function()
			local dir = string.match(self._prefsFile, "^(.*)/[^/]+$")
			if dir and not isfolder(dir) then makefolder(dir) end
			writefile(self._prefsFile, game:GetService("HttpService"):JSONEncode(self._prefs))
		end)
	end)
end
-- accent: Color3 or "RRGGBB". Repaints everything live; the ink is worked out from it.
function NEON:SetAccent(accent)
	if type(accent) == "string" then accent = Color3.fromHex(accent) end
	repaint(self._gui, accent)
	for _, tb in ipairs(self._tabs) do if tb._refresh then tb._refresh() end end
	self:_pref("accent", accent:ToHex())
end
function NEON:SetSize(factor) -- 1 = automatic
	-- ⭐ FLOOR 0.35, was 0.6 (2026-12-28). A phone's screen is ~640 wide while `zoom` is a factor of W (772), so
	-- the old minimum still drew a 463px panel -- 72% of that phone -- and the Size row simply stopped there.
	self._zoom = factor ~= 1 and math.clamp(factor, ZOOM_MIN, 1.8) or nil
	self._autofit()
	self:_pref("zoom", self._zoom)
end
-- "auto" or a language code. The caller ships CreateWindow{ Strings = { id = {...} }, Languages = { { "en", "English" }, ... } }.
function NEON:SetLanguage(code)
	self._lang = code
	self:_pref("lang", code)
	self:_applyLanguage()
	for _, sync in ipairs(self._langRows) do sync() end
end
function NEON:_applyLanguage()
	local code = self._lang == "auto" and self._autoLang or self._lang
	local want = self._strings and self._strings[code] or nil
	if want == TR then return end
	TR = want
	for o, t in pairs(TEXTS) do
		if o:IsDescendantOf(self._gui) then o[t.prop] = t.caps and caps(tr(t.src)) or tr(t.src) else TEXTS[o] = nil end
	end
	for _, f in ipairs(RELANG) do f() end
	for row, refs in pairs(RESP.rows) do respRow(row, refs) end
	self:_nameTab()
	self:_layoutTabs(true)
end
function NEON:SetToggleKey(key) self._key = key; self:_pref("key", key.Name) end
-- true: the closed menu is one small draggable button; false: it is the status pill
function NEON:SetMenuButton(on) self._useFab = on and true or false; self:_pref("button", self._useFab) end
-- for rows a caller draws itself: the colours of the moment (a later theme change repaints what was made from them), and
-- captions that follow the language like the library's own
function NEON:Palette() return INK, ACCENT, INK:Lerp(ACCENT, 0.45), DANGER end
function NEON:Say(label, text, upper) return say(label, text, upper) end
function NEON:Tr(text) return tr(text) end
function NEON:IsOpen() return self._panel.Visible and not self._min end
-- ⭐ THE PANEL MORPHS INTO THE BUTTON AND BACK (2026-12-28, user "transisi dari menu kalau misal dengan small
-- button di improve lagi dong ... tambahin semacam transisi morph juga"). This used to be a bare Visible swap:
-- the window blinked out and the button blinked in somewhere else, with nothing saying they were the same thing.
-- Three details make it work. The panel ALREADY clips its descendants, so the rows are covered by the shrinking
-- box instead of squashing. AutomaticSize must be off for the height to tween at all (the same freeze _toggleMin
-- does) and goes back on at the end. And the rest height is only knowable while the panel is open, so it is
-- captured on the way IN and replayed on the way OUT -- a first-ever open with nothing captured just shows.
-- A token guards against a spammed toggle: a stale tween's finish must not restore over a newer one.
-- The shadow and the drag handles ride the panel from the Heartbeat loop, so the shadow shrinks along for free
-- and `_morphing` is what stops the handles sliding into the button with it.
function NEON:SetOpen(open)
	if self._closePopup then self:_closeAnyPopup() end
	local panel, fab = self._panel, self._fab
	self._morphTok = (self._morphTok or 0) + 1
	local tok, scale = self._morphTok, math.max(self._scale.Scale, 0.01)
	local box = UDim2.fromOffset(48 / scale, 48 / scale)
	-- ⭐ SELF-HEALING (caught by the spam-toggle test, 2026-12-28). Bumping the token above makes every tween
	-- already in flight return without finishing, so whatever it was going to put back -- AutomaticSize, the
	-- size, the corner, the _morphing flag -- never gets put back. Toggling fast enough then left the panel
	-- frozen at a fixed height with the drag handles hidden for good. Any path that does NOT start its own
	-- morph has to undo that itself, so both early exits below go through here first.
	-- ⛔ IT MUST GO THROUGH tween(), NOT PLAIN ASSIGNMENT (2026-12-28, user "tadi sempet ngebug begini" with a
	-- shot of the panel stuck at button size). tween() only cancels an earlier tween when it is called AGAIN for
	-- the same object, so writing Size directly left the shrink still running: it kept driving the panel down to
	-- the 48px box over the next quarter second and won. What you saw was not the button but the PANEL frozen at
	-- the button's rect -- light background, 16px corner, clipped to the top-left of its own navbar. A zero-length
	-- tween cancels the one in flight and applies the value in the same call.
	-- ⚠ ONE call for the panel, never two: tween() keys its cancel on the OBJECT, so a second call here would
	-- cancel the first before a zero-length tween had a frame to apply it. Size and Position travel together.
	local INSTANT = TweenInfo.new(0)
	local function settle(pos)
		self._morphing = false
		panel.AutomaticSize = Enum.AutomaticSize.Y
		local props = { Size = UDim2.new(0, self._min and self._minW or self._w, 0, 0) }
		if pos then props.Position = pos end
		tween(panel, props, INSTANT)
		tween(self._panelCorner, { CornerRadius = UDim.new(0, 4) }, INSTANT)
	end
	if open then
		-- read the minimised state BEFORE _toggleMin clears it: an expand tweens the body while the morph
		-- tweens the panel, and with AutomaticSize off the panel would stop following the body. One or the
		-- other, never both -- coming back from minimised just expands, as it always did.
		local wasMin = self._min
		if self._min and not self._accordion then self:_toggleMin() end
		local grow = fab.Visible and self._morphH and not wasMin
		fab.Visible = false; self._fabShadow.Visible = false
		self._fabScale.Scale = 1
		panel.Visible = true
		if not grow then settle(self._restorePos or panel.Position); return end
		self._morphing = true
		panel.AutomaticSize = Enum.AutomaticSize.None
		panel.Position, panel.Size = fab.Position, box
		self._panelCorner.CornerRadius = UDim.new(0, 16)
		tween(self._panelCorner, { CornerRadius = UDim.new(0, 4) }, MORPH)
		tween(panel, { Size = UDim2.new(0, self._w, 0, self._morphH),
			Position = self._restorePos or panel.Position }, MORPH)
		task.delay(MORPH.Time, function()
			if self._morphTok ~= tok then return end
			self._morphing = false
			panel.AutomaticSize = Enum.AutomaticSize.Y
			panel.Size = UDim2.new(0, self._w, 0, 0)
		end)
	elseif self._useFab then
		self._placeFab()  -- the button's spot is the morph target, so settle it first
		if self._min or self._accordion then   -- minimised: no body to shrink, just swap
			settle()
			panel.Visible = false; fab.Visible = true; self._fabShadow.Visible = true
			return
		end
		self._morphing = true
		self._morphH = panel.AbsoluteSize.Y / scale
		self._restorePos = panel.Position
		panel.AutomaticSize = Enum.AutomaticSize.None
		panel.Size = UDim2.new(0, self._w, 0, self._morphH)
		tween(self._panelCorner, { CornerRadius = UDim.new(0, 16) }, MORPH)
		tween(panel, { Size = box, Position = fab.Position }, MORPH)
		task.delay(MORPH.Time, function()
			if self._morphTok ~= tok then return end
			self._morphing = false
			panel.Visible = false
			panel.AutomaticSize = Enum.AutomaticSize.Y
			panel.Size = UDim2.new(0, self._w, 0, 0)
			panel.Position = self._restorePos
			self._panelCorner.CornerRadius = UDim.new(0, 4)
			fab.Visible = true; self._fabShadow.Visible = true
			self._fabScale.Scale = 0.4
			tween(self._fabScale, { Scale = 1 }, POP)
			if self._fabHalo then     -- one flash, so the eye follows the panel into the button
				self._fabHalo.Transparency = 0.1
				tween(self._fabHalo, { Transparency = 0.72 }, TweenInfo.new(0.45,
					Enum.EasingStyle.Quad, Enum.EasingDirection.Out))
			end
		end)
	elseif not self._min then self:_toggleMin() end
end

function NEON:_nameTab() -- the opt-in page header
	local t = self._activeTab and caps(tr(self._activeTab._title)) or ""
	if self._bigTitle then self._bigTitle.Text = t end
	if self._catLbl then self._catLbl.Text = "CATEGORY — " .. t end
end

function NEON:_selectTab(tab)
	if RESP.searching then self:_endSearch()
	elseif self._activeTab then self._activeTab._y = self._scroll.CanvasPosition.Y end
	self._activeTab = tab
	if self._openDropdown then
		if self._closePopup then self._closePopup() else self._openDropdown.Visible = false end
		self._openDropdown = nil; self._closePopup = nil
	end
	if self._setTab then self._setTab._page.Visible = self._setTab == tab end
	self:_gearStyle()
	self:_layoutTabs()
	for _, tb in ipairs(self._tabs) do
		tb._page.Visible = (tb == tab)
		if tb._refresh then tb._refresh() end
	end
	self:_showHeader()
	self:_nameTab()
	if self._fitScroll then task.defer(self._fitScroll) end
	-- each tab keeps its own scroll position; they share one frame, so a new tab used to open mid-list
	self._scroll.CanvasPosition = Vector2.zero
	if (tab._y or 0) > 0 then
		task.delay(0.05, function()
			if self._activeTab == tab and not RESP.searching then self._scroll.CanvasPosition = Vector2.new(0, tab._y) end
		end)
	end
end

-- Runtime customisation ------------------------------------------------------
function NEON:SetTitle(text)
	if self._title then self._title.Text = string.upper(tostring(text)); self._title.Parent.Visible = (self._title.Text ~= "") end
end
function NEON:SetSubTitle(text) if self._ses then self._ses.Text = string.upper(tostring(text)) end end
function NEON:SetFooter(text) if self._footerL then self._footerL.Text = tostring(text) end end
-- Live-updatable right footer (e.g. a countdown). Created lazily if it wasn't passed at build time.
function NEON:SetFooterRight(text)
	if self._footerR then
		self._footerR.Text = tostring(text)
	elseif self._footer then
		local fR = label(self._footer, tostring(text), 10, Enum.FontWeight.Medium, INK)
		fR.AnchorPoint = Vector2.new(1, 0.5); fR.Position = UDim2.new(1, -24, 0.5, 0)
		fR.TextXAlignment = Enum.TextXAlignment.Right
		self._footerR = fR
	end
end
function NEON:SetIcon(image) if self._icon then self._icon.Image = image end end
function NEON:SetAvatarImage(image) if self._avatar and self._avatar:IsA("ImageLabel") then self._avatar.Image = image end end
function NEON:SetAvatarVisible(v) if self._avatar then self._avatar.Visible = v and true or false end end

-- Config save/load (executor filesystem) -------------------------------------
function NEON:_cfgPath(name) return "NEON_" .. tostring(name or self._configName or "default") .. ".json" end
function NEON:SaveConfig(name)
	local HttpService = game:GetService("HttpService")
	local data = {}
	for k, f in pairs(self._flags) do local ok, v = pcall(f.get); if ok then data[k] = v end end
	return pcall(function() writefile(self:_cfgPath(name), HttpService:JSONEncode(data)) end)
end
function NEON:LoadConfig(name)
	local HttpService = game:GetService("HttpService")
	local path = self:_cfgPath(name)
	local ok, data = pcall(function() if isfile and isfile(path) then return HttpService:JSONDecode(readfile(path)) end end)
	if ok and type(data) == "table" then
		self._loading = true
		for k, v in pairs(data) do local f = self._flags[k]; if f then pcall(f.set, v) end end
		self._loading = false
		return true
	end
	return false
end
function NEON:_dirty()
	if not self._configName or self._loading then return end
	self._pendingSave = true
	if self._saving then return end
	self._saving = true
	task.delay(0.4, function()
		self._saving = false
		if self._pendingSave then self._pendingSave = false; self:SaveConfig() end
	end)
end

------------------------------------------------------------------- Tab
local tooltip -- defined with the controls below
local Tab = {}
Tab.__index = Tab
NEON._TabClass = Tab -- the settings page is a Tab without a button

function NEON:CreateTab(cfg)
	cfg = cfg or {}
	local win = self
	local page = new("Frame", { Parent = win._scroll, BackgroundTransparency = 1, Visible = false,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	-- ⭐ TOP/BOTTOM BREATHING ROOM ON THE PAGE, not on the row (2026-09-22, user "vehicle kaya ga ada
	-- padding atas bawahnya, begitu juga protect"). The card layout puts its gap on the row's BOTTOM only,
	-- so a tab opening on a Section looked right (Section has its own top padding) while one opening
	-- straight onto a row sat flush against the tab bar — which is Vehicle and Protect exactly, the only
	-- two that start with a Toggle. Fixing it here covers every tab whatever it starts with, and leaves
	-- the spacing between cards alone.
	-- ⭐ THE PAGE OWNS THE WHOLE VERTICAL RHYTHM (2026-09-22). Adding page padding on top of elements
	-- that already had their own gave three different leading gaps depending on what opened the tab:
	--   page 12 + Section 15 = 27   page 12 + Stats 14 = 26   page 12 + row 0 = 12
	-- Now nothing else contributes vertical space: 12 above the first element, 10 between every pair,
	-- 12 below the last. If you add a top-level element, give it NO vertical padding.
	local pagePad = pad(page, 12, 0, 12, 0)
	local pageList = vlist(page, 10)
	local btn = new("TextButton", { Parent = win._tabBar, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 2,
		Text = "", Size = UDim2.new(0, 0, 1, 0), AutoButtonColor = false, ClipsDescendants = true })
	local fill = new("Frame", { Parent = btn, BackgroundColor3 = INK, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) })
	local wrap = new("Frame", { Parent = btn, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X,
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(0, 0, 1, 0), ZIndex = 2 })
	hlist(wrap, 7)
	local tabIcon = iconProps(cfg.Icon) and makeIcon(wrap, cfg.Icon, 16, 1) or nil
	local lbl = label(wrap, caps(tr(cfg.Title or "TAB")), 12, Enum.FontWeight.ExtraBold, INK)
	lbl.LayoutOrder = 2
	tooltip(win, btn, function() return win._tabFold and not lbl.Visible and caps(tr(cfg.Title or "TAB")) or nil end)

	local tab = setmetatable({ _win = win, _page = page, _btn = btn, _lbl = lbl, _title = cfg.Title or "TAB",
		_header = cfg.Header == true, _icon = tabIcon, _pad = pagePad, _list = pageList }, Tab)
	-- Single source of truth for the tab colour so hover + select never fight each other.
	-- Cancel the in-flight tween first, else a hover tween can override the select colour.
	local function refresh()
		local active = win._activeTab == tab and not RESP.searching
		tween(fill, { BackgroundTransparency = (tab._hover and not active) and 0.9 or 1 })
		tween(lbl, { TextColor3 = active and ACCENT or INK })
		if tabIcon and isLucide(cfg.Icon) then tween(tabIcon, { ImageColor3 = active and ACCENT or INK }) end -- follow the label (game art keeps its colours)
	end
	tab._refresh = refresh
	listen(btn.MouseButton1Click, function() win:_selectTab(tab) end)
	listen(btn.MouseEnter, function() tab._hover = true; refresh() end)
	listen(btn.MouseLeave, function() tab._hover = false; refresh() end)
	table.insert(win._tabs, tab)
	if #win._tabs == 1 then win:_selectTab(tab) end
	win:_respChrome()
	return tab
end
NEON.Tab = NEON.CreateTab

------------------------------------------------------------------- controls
-- ⭐ EXTRACTED so Toggle and ToggleGroup share ONE implementation (2026-09-23). Same reason
-- dropdownControl was split out earlier: the moment a second element needs the control, duplicating
-- the body is how the two silently drift apart.
local function toggleControl(win, ctrl, cfg)
	local id = cfg.Title
	local on = cfg.Default and true or false
	win._toggleStates[id] = on
	local track = new("TextButton", { Parent = ctrl, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
		Size = UDim2.fromOffset(46, 26), BackgroundColor3 = INK, BackgroundTransparency = on and 0 or 0.7 })
	corner(track, 999)
	local knob = new("Frame", { Parent = track, BorderSizePixel = 0, Size = UDim2.fromOffset(20, 20),
		Position = UDim2.fromOffset(on and 23 or 3, 3), BackgroundColor3 = ACCENT })
	corner(knob, 999)
	local function render()
		tween(track, { BackgroundTransparency = on and 0 or 0.7 })
		tween(knob, { Position = UDim2.fromOffset(on and 23 or 3, 3) })
		win._toggleStates[id] = on; win:_refreshCount()
	end
	local hit = new("TextButton", { Parent = track, Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 12, 1, 18) })
	listen(hit.MouseButton1Click, function()
		on = not on; render()
		if cfg.Callback then task.spawn(cfg.Callback, on) end
	end)
	win:_refreshCount()
	return { Set = function(_, v) on = v and true or false; render() end, Get = function() return on end }
end

function Tab:Toggle(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local api = toggleControl(win, ctrl, cfg)
	bindFlag(win, cfg, function() return api:Get() end, function(v) api:Set(v) end)
	return api
end

-- the ACCORDION PANEL shared by ToggleGroup and Group (extracted 2026-11-25): `ctrl` (the row's right-hand control)
-- gains the chevron, the card gains the clipped panel, and cfg.Settings(sub) builds its rows into it.
local function attachPanel(self, win, cfg, ctrl)
	-- THE PANEL LIVES INSIDE THE CARD: one outer shape, so there is no seam between two rounded
	-- containers — the thing that made the old sibling panel always read as a second card.
	local content = ctrl.Parent
	local card = content and content.Parent
	local cardPad
	if card then
		content.LayoutOrder = 1
		vlist(card, 0).HorizontalAlignment = Enum.HorizontalAlignment.Center
		-- ⭐ the card's bottom margin EXISTS ONLY WHILE OPEN (user "componentnya ga ngeshell isinya").
		-- MEASURED: card bottom - wrap bottom = 0, so the panel ran flush into the card's edge and the card
		-- framed it on three sides only. A constant bottom pad is what made a COLLAPSED row 10px taller than
		-- every other row, so it is animated with the accordion instead of set once.
		cardPad = pad(card, 0, 0, 0, 0)
	end
	-- ⭐ NO CARD PADDING (user "bawahnya kek lebar gitu"): a bottom pad on the card applied whether or not
	-- the panel was open, so a COLLAPSED row sat 10px taller than every other row. The breathing room now
	-- lives in the panel's own bottom padding, inside the clipped region, so a closed row measures exactly
	-- like a plain toggle.
	-- Lighter than the card (0.93 -> 0.965) so it reads as an INSET surface. ClipsDescendants is what makes
	-- the accordion possible: the height is animated while the content stays put and is cut off.
	local wrap = new("Frame", { Parent = card or self._page, LayoutOrder = 2, BackgroundColor3 = INK,
		BackgroundTransparency = 0.965, BorderSizePixel = 0, ClipsDescendants = true,
		Size = UDim2.new(1, -20, 0, 0) })
	corner(wrap, 8)
	local panel = new("Frame", { Parent = wrap, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	-- ⭐ ARGUMENT ORDER IS (top, RIGHT, bottom, LEFT) -- pad(parent, t, r, b, l). This read 4, 6, 4, 16,
	-- which I wrote meaning "16 of bottom margin" but which actually set LEFT to 16 against RIGHT's 6:
	-- lopsided sides, and a bottom of only 4, so the last row sat hard against the shaded edge
	-- (user "pas di bawah ga kewrap penuh"). MEASURED on the live panel: padTop=4 padBottom=4, which is
	-- what gave it away. Symmetric now, with a real bottom margin. Sides stay modest: the wrap's 10 off
	-- the card, plus this 8, plus the flat row's own 14 = 32 a side.
	pad(panel, 6, 8, 6, 8) -- symmetric: bottom was 10 against top's 6, which read as a dead strip
	vlist(panel, 2) -- a LIST of full-width rows; a grid here halved every control's width
	FLAT[panel] = true -- rows build without their own card; the panel is the surface
	if type(cfg.Settings) == "function" then
		pcall(cfg.Settings, setmetatable({ _win = win, _page = panel }, Tab))
	end

	-- ctrl was built for a SINGLE child, so it needs a layout once the chevron joins the toggle;
	-- without one both were parked at (0,0) and the chevron drew underneath the track.
	hlist(ctrl, 10).VerticalAlignment = Enum.VerticalAlignment.Center
	local exp = new("TextButton", { Parent = ctrl, LayoutOrder = 9, Text = "", AutoButtonColor = false,
		BackgroundTransparency = 1, Size = UDim2.fromOffset(28, 28) })
	local ic = makeIcon(exp, "chevron-down", 18, 1)
	if ic then ic.AnchorPoint = Vector2.new(0.5, 0.5); ic.Position = UDim2.fromScale(0.5, 0.5) end
	-- ⭐ ACCORDION, NOT A FADE (user "animasinya accordion dong/kaya animasi turun gitu, jangan fade").
	-- The panel keeps its natural layout and the WRAP's height is tweened from 0, with ClipsDescendants
	-- cutting the content off mid-slide -- which is what reads as sliding down rather than appearing.
	-- The height is read at CLICK time, not at build time: on the first frame the layout has not run yet
	-- and panel.AbsoluteSize.Y is still 0.
	local open = false
	local row = card and card.Parent
	local refs = row and RESP.rows[row]
	local function setOpen(v)
		open = v
		if ic then tween(ic, { Rotation = open and 180 or 0 }) end
		if cardPad then tween(cardPad, { PaddingBottom = UDim.new(0, open and 10 or 0) }) end
		if open then
			-- animate to a MEASURED height, then hand the wrap over to AutomaticSize so it tracks the
			-- content from there. ⭐ The snapshot alone was the bug (user "bawahnya kok begini"): the height
			-- was frozen at whatever the panel measured on the click, so a row that later shrank -- a
			-- dropdown closing, a re-layout -- left the wrap tall and a dead strip under the last row.
			-- AutomaticSize cannot go stale, and a listener patching the size after the fact cannot beat it.
			wrap.AutomaticSize = Enum.AutomaticSize.None
			local t = tween(wrap, { Size = UDim2.new(1, -20, 0, panel.AbsoluteSize.Y / math.max(win._scale.Scale, 0.01)) })
			listen(t.Completed, function()
				if not open then return end
				-- the offset must go back to 0: AutomaticSize treats it as a MINIMUM, so the height animated to would stay as
				-- empty space when rows leave the panel (a search, or a row that depends on another)
				wrap.AutomaticSize = Enum.AutomaticSize.Y
				wrap.Size = UDim2.new(1, -20, 0, 0)
			end)
		else
			-- ⭐ CLOSE A DROPDOWN THAT BELONGS TO THIS PANEL (user "kalau framenya ditutup dropdownnya otomatis
			-- ketutup juga"). A popup left open while its panel collapses is clipped away or left hanging over
			-- the rows below it, and clicking it then edits a setting the user can no longer see.
			-- Scoped by _openBtn, not by closing whatever is open: only ONE dropdown can be open per window,
			-- so an unscoped close would also dismiss a dropdown belonging to some other row entirely.
			if win._closePopup and win._openBtn and win._openBtn:IsDescendantOf(panel) then
				pcall(win._closePopup)
				win._openDropdown, win._closePopup, win._openBtn = nil, nil, nil
			end
			-- pin the height AutomaticSize was holding before animating it away, or the tween starts from 0
			wrap.AutomaticSize = Enum.AutomaticSize.None
			wrap.Size = UDim2.new(1, -20, 0, wrap.AbsoluteSize.Y / math.max(win._scale.Scale, 0.01))
			tween(wrap, { Size = UDim2.new(1, -20, 0, 0) })
		end
	end
	RESP.panels[panel] = { row = row, set = setOpen, isOpen = function() return open end }
	if cfg.Open then -- before the first layout there is no height to animate to: just be open
		open = true
		wrap.AutomaticSize = Enum.AutomaticSize.Y
		if ic then ic.Rotation = 180 end
		if cardPad then cardPad.PaddingBottom = UDim.new(0, 10) end
	end
	listen(exp.MouseButton1Click, function() setOpen(not open) end)
	if refs then
		refs.toggle = function() setOpen(not open) end
	end
	return function(v) if v ~= open then setOpen(v) end end
end

-- ⭐ TOGGLE GROUP: a toggle that OWNS a panel of sub-settings (2026-09-23, user "kenapa ga di buat
-- jadi component berbeda aja" — and they were right). Its own component precisely BECAUSE the previous
-- bolt-on kept post-editing a card makeRow had already laid out: reaching through ctrl.Parent.Parent,
-- adding a column to a frame built without one, and fighting that structure every revision. Here the
-- card is set up for a column from the first line, and Tab:Toggle goes back to being untouched.
--     ToggleGroup{ Title = ..., Settings = function(sub) sub:Dropdown{...}; sub:Slider{...} end }
-- `sub` is an ordinary Tab whose page is the panel, so every existing builder works inside it.
function Tab:ToggleGroup(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local api = toggleControl(win, ctrl, cfg)

	attachPanel(self, win, cfg, ctrl)

	bindFlag(win, cfg, function() return api:Get() end, function(v) api:Set(v) end)
	return api
end

-- ⭐ GROUP: ToggleGroup's accordion WITHOUT the switch (2026-11-25, user: a panel that only expands). Same card, same
-- panel; the chevron is the whole control. Nothing to Set/Get; SetVisible/SetDisabled come from the row wrapper.
--     Group{ Title = ..., Desc = ..., Settings = function(sub) sub:Input{...}; sub:Button{...} end }
function Tab:Group(cfg)
	local win = self._win
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local set = attachPanel(self, win, cfg, ctrl)
	return { SetOpen = function(_, v) set(v and true or false) end }
end

function Tab:Checkbox(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local on = cfg.Default and true or false
	local box = new("TextButton", { Parent = ctrl, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
		BackgroundColor3 = INK, Size = UDim2.fromOffset(26, 26) })
	corner(box, CTRL_R)
	local tick = makeIcon(box, "check", 16)
	tick.AnchorPoint, tick.Position, tick.ImageColor3 = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), ACCENT
	local function render() box.BackgroundTransparency = on and 0 or 0.8; tick.Visible = on end
	render()
	listen(box.MouseButton1Click, function()
		on = not on; render()
		if cfg.Callback then task.spawn(cfg.Callback, on) end
	end)
	local api = { Set = function(_, v) on = v and true or false; render() end, Get = function() return on end }
	bindFlag(win, cfg, function() return on end, function(v) api:Set(v) end)
	return api
end

function Tab:Slider(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local min, max, step = cfg.Min or 0, cfg.Max or 100, cfg.Step or 1
	local value = math.clamp(cfg.Default or min, min, max)
	local holder = new("Frame", { Parent = ctrl, BackgroundTransparency = 1, Size = UDim2.fromOffset(250, 24) })
	hlist(holder, 14).VerticalAlignment = Enum.VerticalAlignment.Center
	local track = new("TextButton", { Parent = holder, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
		BackgroundColor3 = INK, BackgroundTransparency = 0.8, Size = UDim2.new(1, -68, 0, 6) })
	new("UIFlexItem", { Parent = track, FlexMode = Enum.UIFlexMode.Fill }); corner(track, 999)
	local hit = new("TextButton", { Parent = track, Text = "", AutoButtonColor = false, BackgroundTransparency = 1, ZIndex = 3,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 20, 0, 36) })
	local fill = new("Frame", { Parent = track, BackgroundColor3 = INK, BorderSizePixel = 0,
		Size = UDim2.new((value - min) / (max - min), 0, 1, 0) }); corner(fill, 999)
	local knob = new("Frame", { Parent = track, AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0,
		Position = UDim2.new((value - min) / (max - min), 0, 0.5, 0), Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = INK }); corner(knob, 999); stroke(knob, 3, ACCENT)
	local valLbl = new("TextLabel", { Parent = holder, BackgroundTransparency = 1, Size = UDim2.fromOffset(54, 20),
		Text = value .. (cfg.Unit or ""), TextColor3 = INK, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Right })
	local dec = #(tostring(step):match("%.(%d+)$") or "") -- 0.1 steps read 0.3, not 0.30000000000000004
	local function apply(v)
		v = math.clamp(math.floor((v - min) / step + 0.5) * step + min, min, max)
		v = tonumber(string.format("%." .. dec .. "f", v))
		local same = v == value
		value = v
		local f = (value - min) / (max - min)
		fill.Size = UDim2.new(f, 0, 1, 0); knob.Position = UDim2.new(f, 0, 0.5, 0)
		valLbl.Text = value .. (cfg.Unit or "")
		if cfg.Callback and not same then task.spawn(cfg.Callback, value) end -- a drag inside one step is not a change
	end
	local function fromX(x) apply(min + (max - min) * math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)) end
	-- ⭐ this element is why the count scaled: it held a permanent InputChanged AND a permanent
	-- InputEnded, so every slider on the panel cost two global listeners that ran on every mouse move.
	local function move(i) fromX(i.Position.X) end
	listen(hit.InputBegan, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			fromX(i.Position.X)
			dragTrack(track, move)
			onRelease(i, function() dragTrack(track, nil) end)
		end
	end)
	local api = { Set = function(_, v) apply(v) end, Get = function() return value end }
	bindFlag(win, cfg, function() return value end, function(v) api:Set(v) end)
	return api
end

-- ⭐ NUMBER STEPPER (2026-09-23, user "buat komponen lagi buat number input tapi bukan slider").
-- The mockup's [-] 5 [+] control. A stepper rather than a slider for settings where the EXACT value
-- matters and the range is small: a slider makes you hunt for 10 minutes, two clicks land on it.
--   Number{ Title, Desc, Min, Max, Step, Default, Suffix, ZeroLabel, Callback }
-- ZeroLabel exists because 0 usually means OFF for these (no timer, no limit), and "0 min" reads like
-- a setting rather than a disabled one.
function Tab:Number(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local minV = tonumber(cfg.Min) or 0
	local maxV = tonumber(cfg.Max) or 100
	local step = tonumber(cfg.Step) or 1
	if step <= 0 then step = 1 end
	-- decimals of the step ("0.5" -> 1): values round to that many places and render with them. The old whole-number
	-- rounding sent a 0.5 step straight back (1 - 0.5 = 0.5 -> 1), so the minus button "did nothing"; this also keeps
	-- 0.1 steps from showing 0.30000000000000004. No grid snap: a typed 12 in a 5-step box stays 12, and 12 - 5 = 7.
	local dec = #(tostring(step):match("%.(%d+)$") or "")
	local function places(v) return tonumber(string.format("%." .. dec .. "f", v)) end
	local val = math.clamp(places(tonumber(cfg.Default) or minV), minV, maxV)

	local box = new("Frame", { Parent = ctrl, BackgroundColor3 = INK, BackgroundTransparency = CTRL_REST,
		BorderSizePixel = 0, Size = UDim2.fromOffset(0, CTRL_H), AutomaticSize = Enum.AutomaticSize.X })
	corner(box, CTRL_R); hlist(box, 0)
	local function stepBtn(icon, order)
		local sb = new("TextButton", { Parent = box, LayoutOrder = order, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
			BackgroundColor3 = INK, BackgroundTransparency = 1, Size = UDim2.fromOffset(CTRL_H, CTRL_H) })
		corner(sb, CTRL_R)
		local ic = makeIcon(sb, icon, 14)
		ic.AnchorPoint, ic.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		listen(sb.MouseEnter, function() tween(sb, { BackgroundTransparency = CTRL_REST }) end)
		listen(sb.MouseLeave, function() tween(sb, { BackgroundTransparency = 1 }) end)
		return sb, ic
	end
	local minus, minusIc = stepBtn("minus", 1)
	-- ⭐ THE NUMBER IS TYPEABLE, THE UNIT STAYS (2026-10-07, user "angkanya bisa kita edit, min di belakangnya bisa
	-- kita set"). The value is a TextBox and cfg.Suffix its own label beside it, so typing never has to step around
	-- " min" and the unit cannot be typed away. Both size to their text: a 10-digit value fits without a fixed width.
	local mid = new("Frame", { Parent = box, LayoutOrder = 2, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(0, CTRL_H), AutomaticSize = Enum.AutomaticSize.X })
	pad(mid, 0, 4, 0, 4)
	local ml = hlist(mid, cfg.Suffix == "%" and 1 or 4); ml.VerticalAlignment = Enum.VerticalAlignment.Center
	new("UISizeConstraint", { Parent = mid, MinSize = Vector2.new(58, CTRL_H) })
	ml.HorizontalAlignment = Enum.HorizontalAlignment.Center
	-- cfg.Prefix: a fixed label BEFORE the value ("$" for money), the mirror of Suffix
	local pre = cfg.Prefix and new("TextLabel", { Parent = mid, LayoutOrder = 0, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(0, CTRL_H), AutomaticSize = Enum.AutomaticSize.X, Text = tostring(cfg.Prefix),
		TextColor3 = INK, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 14 }) or nil
	-- MIN WIDTH 24 (2026-10-08, user "number input menit ga bisa di custom"): with a 0 base width the box was exactly as
	-- wide as its text -- 4.8px for "5", 0px once cleared -- so there was nothing to click to type into. The offset is
	-- the floor, AutomaticSize still grows it for long values.
	-- The digits hug their label (right-aligned against a Suffix, left against a Prefix) so the floor does not open a
	-- gap between "5" and "min".
	local entry = new("TextBox", { Parent = mid, LayoutOrder = 1, BackgroundTransparency = 1, ClearTextOnFocus = false,
		Size = UDim2.fromOffset(24, CTRL_H), AutomaticSize = Enum.AutomaticSize.X, Text = "", TextColor3 = INK,
		TextXAlignment = (cfg.Suffix and Enum.TextXAlignment.Right) or (cfg.Prefix and Enum.TextXAlignment.Left)
			or Enum.TextXAlignment.Center,
		FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 14 })
	local unit = cfg.Suffix and new("TextLabel", { Parent = mid, LayoutOrder = 2, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(0, CTRL_H), AutomaticSize = Enum.AutomaticSize.X, Text = tostring(cfg.Suffix),
		TextColor3 = INK, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 14 }) or nil
	local plus, plusIc = stepBtn("plus", 3)

	local function render()
		if val == 0 and cfg.ZeroLabel then
			entry.Text = tr(tostring(cfg.ZeroLabel))
			if unit then unit.Visible = false end
			if pre then pre.Visible = false end
		else
			entry.Text = (dec > 0) and string.format("%." .. dec .. "f", val) or tostring(val)
			if unit then unit.Visible = true end
			if pre then pre.Visible = true end
		end
		-- a step that cannot move is DIMMED, not removed, so the control never changes width mid-use
		minusIc.ImageTransparency = (val <= minV) and 0.65 or 0
		plusIc.ImageTransparency = (val >= maxV) and 0.65 or 0
	end
	local function set(v, fire)
		v = math.clamp(places(v), minV, maxV) -- the step's decimals, not whole numbers (see dec above)
		if v == val then return end
		val = v; render()
		if fire and cfg.Callback then task.spawn(cfg.Callback, val) end
	end
	listen(minus.MouseButton1Click, function() set(val - step, true) end)
	listen(plus.MouseButton1Click, function() set(val + step, true) end)
	-- typed value: digits only (commas, spaces, "$" and the like are dropped), clamped like a step; junk restores
	listen(entry.FocusLost, function()
		local n = tonumber((entry.Text:gsub("[^%d%.%-]", "")))
		if n then set(n, true) end
		render() -- always: shows the clamped value, or puts the old one back
	end)
	render()
	RELANG[#RELANG + 1] = render
	if unit then say(unit, cfg.Suffix) end

	local api = { Set = function(_, v) set(v, false) end, Get = function() return val end }
	bindFlag(win, cfg, function() return val end, function(v) api:Set(v) end)
	return api
end

function Tab:Input(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local box = new("TextBox", { Parent = ctrl, Size = UDim2.fromOffset(210, CTRL_H), BackgroundColor3 = INK, BackgroundTransparency = CTRL_REST,
		BorderSizePixel = 0, ClipsDescendants = true,
		Text = string.upper(tostring(cfg.Default or "")), 
		TextColor3 = INK, PlaceholderColor3 = INK, ClearTextOnFocus = false, FontFace = bodyFont(),
		TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left })
	corner(box, CTRL_R); pad(box, 0, 12, 0, 12); say(box, cfg.Placeholder, true, "PlaceholderText")
	listen(box.FocusLost, function()
		box.Text = string.upper(box.Text)
		if cfg.Callback then task.spawn(cfg.Callback, box.Text) end
	end)
	local api = { Set = function(_, v) box.Text = string.upper(tostring(v)) end, Get = function() return box.Text end }
	bindFlag(win, cfg, function() return box.Text end, function(v) api:Set(v) end)
	return api
end

function Tab:Keybind(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local key = tostring(cfg.Default or "NONE")
	local btn = new("TextButton", { Parent = ctrl, AutoButtonColor = false, BackgroundColor3 = INK, BorderSizePixel = 0,
		Size = UDim2.fromOffset(0, CTRL_H), AutomaticSize = Enum.AutomaticSize.X, Text = "",
		TextColor3 = INK, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 13 })
	corner(btn, CTRL_R); pad(btn, 0, 16, 0, 16)
	local capturing
	local function render()
		-- "RightShift" -> "Right Shift"; while listening the key is solid ink, like everything that is "on"
		btn.Text = capturing and tr("Press a key") or (string.gsub(key, "(%l)(%u)", "%1 %2"))
		btn.BackgroundTransparency = capturing and 0 or CTRL_REST
		btn.TextColor3 = capturing and ACCENT or INK
	end
	render()
	listen(btn.MouseEnter, function() if not capturing then tween(btn, { BackgroundTransparency = CTRL_HOVER }) end end)
	listen(btn.MouseLeave, function() if not capturing then tween(btn, { BackgroundTransparency = CTRL_REST }) end end)
	listen(btn.MouseButton1Click, function() capturing = true; win._capturing = true; render() end)
	listen(UserInputService.InputBegan, function(i, gpe)
		if not capturing or gpe or i.KeyCode == Enum.KeyCode.Unknown then return end
		task.defer(function() win._capturing = false end)
		capturing = false
		local picked = i.KeyCode ~= Enum.KeyCode.Escape -- Escape cancels and keeps the old key
		if picked then key = i.KeyCode.Name end
		render()
		if picked and cfg.Callback then task.spawn(cfg.Callback, i.KeyCode) end
	end)
	local function setKey(v) key = tostring(v); render() end
	RELANG[#RELANG + 1] = render
	local api = { Set = function(_, v) setKey(v) end, Get = function() return key end }
	bindFlag(win, cfg, function() return key end, function(v) setKey(v) end)
	return api
end

function Tab:Segmented(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local value = cfg.Default or (cfg.Options and cfg.Options[1])
	local group = new("Frame", { Parent = ctrl, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, CTRL_H), BackgroundColor3 = INK, BorderSizePixel = 0 })
	group.BackgroundTransparency = CTRL_REST; corner(group, CTRL_R); hlist(group, 0)
	local buttons = {}
	local function render()
		for opt, b in pairs(buttons) do
			local a = opt == value
			b.bg.BackgroundColor3 = INK; b.bg.BackgroundTransparency = a and 0 or 1
			b.lbl.TextColor3 = a and ACCENT or INK
		end
	end
	for i, opt in ipairs(cfg.Options or {}) do
		local b = new("TextButton", { Parent = group, LayoutOrder = i, AutoButtonColor = false, BorderSizePixel = 0,
			BackgroundColor3 = INK, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.new(0, 0, 1, 0), Text = "" })
		corner(b, CTRL_R)
		local l = new("TextLabel", { Parent = b, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.new(0, 0, 1, 0), TextColor3 = INK,
			FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 12 })
		say(l, opt, true); pad(l, 0, 14, 0, 14)
		buttons[opt] = { bg = b, lbl = l }
		listen(b.MouseButton1Click, function()
			value = opt; render()
			if cfg.Callback then task.spawn(cfg.Callback, opt) end
		end)
	end
	render()
	if type(cfg.Settings) == "function" then attachPanel(self, win, cfg, ctrl) end
	local api = { Set = function(_, v) value = v; render() end, Get = function() return value end }
	bindFlag(win, cfg, function() return value end, function(v) api:Set(v) end)
	return api
end

-- floating tooltip shown while hovering `target`; getText() returns the text (nil/"" = no tip).
-- Parented to the ScreenGui (not clipped), positioned just above the target, follows the panel.
function tooltip(win, target, getText)
	local tip = new("Frame", { Parent = win._gui, Visible = false, ZIndex = 300, BackgroundColor3 = INK,
		BorderSizePixel = 0, AutomaticSize = Enum.AutomaticSize.XY, AnchorPoint = Vector2.new(0.5, 1) })
	corner(tip, 4); pad(tip, 6, 9, 6, 9)
	new("TextLabel", { Parent = tip, Name = "T", BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY,
		Text = "", TextColor3 = ACCENT, FontFace = bodyFont(Enum.FontWeight.SemiBold), TextSize = 11 })
	local conn
	local function place()
		if not (win._panel and target.Parent) then return end
		local p = win._panel
		tip.Position = UDim2.fromOffset(
			p.Position.X.Offset + (target.AbsolutePosition.X - p.AbsolutePosition.X) + target.AbsoluteSize.X / 2,
			p.Position.Y.Offset + (target.AbsolutePosition.Y - p.AbsolutePosition.Y) - 6)
	end
	listen(target.MouseEnter, function()
		local t = getText and getText()
		if not t or t == "" then return end
		tip.T.Text = t; tip.Visible = true; place(); task.defer(place)
		if conn then conn:Disconnect() end
		conn = listen(RunService.RenderStepped, place)
	end)
	listen(target.MouseLeave, function() tip.Visible = false; if conn then conn:Disconnect(); conn = nil end end)
	listen(win._gui.Destroying, function() if conn then conn:Disconnect() end end)
end

-- Dropdown: single-select, or Multi = true for checkbox multi-select.
-- Search = true adds a filter box; it also turns itself on once the list is long enough to need one.
-- Rows are built ONCE here and never rebuilt - filtering and selection only touch .Visible / a fill's
-- .Visible. (WindUI rebuilds every row on each :Select(); that is the trap this avoids.)
-- ⭐ THE CONTROL, SPLIT FROM THE ROW (2026-09-22) so Tab:Button can host one beside its button.
-- Of this function's 260 lines exactly four built the row; the rest — popup, search, option rows,
-- outside-click, positioning — is control. A second copy inside Button would have duplicated all of it.
-- `ctrl` is the container to build into; the body touches no `self`, which is what makes this mechanical.
local function dropdownControl(win, ctrl, cfg)
	local multi = cfg.Multi or false                          -- checkbox multi-select variant
	local value = (not multi) and (cfg.Default or (cfg.Options and cfg.Options[1])) or nil
	local selSet, cbFills = {}, {}
	if multi and type(cfg.Default) == "table" then for _, v in ipairs(cfg.Default) do selSet[v] = true end end
	local function selectedList()
		local t = {}
		for _, o in ipairs(cfg.Options or {}) do if selSet[o] then t[#t + 1] = o end end
		return t
	end

	-- button: no outline, subtle fill + hover tint
	local btn = new("TextButton", { Parent = ctrl, AutoButtonColor = false, BorderSizePixel = 0,
		Size = UDim2.fromOffset(190, CTRL_H), Text = "", BackgroundColor3 = INK, BackgroundTransparency = CTRL_REST })
	corner(btn, CTRL_R)
	local vlbl = new("TextLabel", { Parent = btn, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0), Size = UDim2.new(1, -34, 1, 0), Text = caps(tr(value or "")), TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = INK, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left })
	local arrow = makeIcon(btn, "chevron-down", 14)
	arrow.AnchorPoint, arrow.Position = Vector2.new(0.5, 0.5), UDim2.new(1, -16, 0.5, 0)

	-- ⭐ OPTION ICONS (2026-10-24): cfg.Icons = { [option] = icon } (Lucide name, "rbxassetid://..." or a number).
	-- Rows get the icon left of a left-aligned label; a single-select button shows the picked option's icon.
	-- Game art keeps its own colours (makeIcon). Options with no entry still line up with the ones that have one.
	local icons = type(cfg.Icons) == "table" and cfg.Icons or nil
	-- ⭐ OPTION COLOURS (2026-11-07): cfg.Colors = { [option] = Color3 } tints that option's label in the list and, on a
	-- single-select, the button text while it is the pick. Options with no entry keep INK.
	local colors = type(cfg.Colors) == "table" and cfg.Colors or nil
	local function inkOf(o) return (colors and o ~= nil and colors[o] and readable(colors[o])) or INK end
	if not multi then vlbl.TextColor3 = inkOf(value) end
	local hIcon
	if icons and not multi then
		hIcon = new("ImageLabel", { Parent = btn, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0), Size = UDim2.fromOffset(16, 16), Visible = false })
		vlbl.Position = UDim2.new(0, 32, 0.5, 0); vlbl.Size = UDim2.new(1, -54, 1, 0); vlbl.TextTruncate = Enum.TextTruncate.AtEnd
	end
	local function setHeaderIcon(v)
		if not hIcon then return end
		local p = v ~= nil and iconProps(icons[v]) or nil
		hIcon.Visible = p ~= nil
		-- no icon for this pick: the text goes back to the plain button's inset instead of leaving a hole
		vlbl.Position = UDim2.new(0, p and 32 or 12, 0.5, 0); vlbl.Size = UDim2.new(1, p and -54 or -34, 1, 0)
		if not p then return end
		hIcon.Image = p.Image
		hIcon.ImageRectSize = p.ImageRectSize or Vector2.zero
		hIcon.ImageRectOffset = p.ImageRectOffset or Vector2.zero
		hIcon.ImageColor3 = (cfg.IconMask or isLucide(icons[v])) and INK or Color3.new(1, 1, 1)
	end
	setHeaderIcon(value)

	-- preview text: single = the value; multi = joined selection, or "N SELECTED", or "NONE"
	local function previewText()
		if not multi then return caps(tr(value or "")) end
		local list = selectedList()
		if #list == 0 then return caps(tr(cfg.Placeholder or "None")) end
		if #list <= 2 then
			for i, o in ipairs(list) do list[i] = tr(o) end
			return caps(table.concat(list, ", "))
		end
		return #list .. " " .. caps(tr("selected"))
	end
	local function refreshPreview() vlbl.Text = previewText() end
	RELANG[#RELANG + 1] = refreshPreview
	local function refreshChecks() for o, f in pairs(cbFills) do f.Visible = selSet[o] == true end end
	refreshPreview()

	-- disabled: preview stays visible but dimmed, can't be opened; hover shows cfg.Tooltip
	local disabled = cfg.Disabled or false
	local function applyDisabled()
		vlbl.TextTransparency = disabled and 0.55 or 0
		arrow.ImageTransparency = disabled and 0.6 or 0
		btn.BackgroundTransparency = disabled and 0.94 or 0.9
	end
	tooltip(win, btn, function() return cfg.Tooltip end)

	local allOpts = cfg.Options or {}
	local searchOn = cfg.Search
	if searchOn == nil then searchOn = #allOpts >= (cfg.SearchAfter or 8) end -- long lists get one for free
	local OPT_H, SEARCH_H, PAD_Y = 30, 32, 8
	local maxDH = cfg.MaxHeight or 180
	local MENU_W = 190

	-- ⭐ SHADOW GEOMETRY. A bleed that is equal on all four sides with no vertical offset is a GLOW,
	-- not a shadow - it says the light has no direction, and that was the "aneh" look. Cascade's window
	-- shadow gets it right with spread AND a downward offset AND a slice rect heavier below; our asset
	-- is symmetric, so the bias has to come from the geometry: less bleed above than below.
	-- It is a SIBLING of the CanvasGroup on purpose. A CanvasGroup renders into a buffer clipped to its
	-- own rect, so a shadow parented inside one has its bleed cut off at the edge.
	local SH_X, SH_TOP, SH_BOT, SH_DROP = 11, 7, 17, 3
	local shadow = new("ImageLabel", { Parent = win._gui, Visible = false, ZIndex = 59, BackgroundTransparency = 1,
		Image = "rbxassetid://6014261993", ImageColor3 = Color3.new(0, 0, 0), ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Slice, SliceCenter = Rect.new(49, 49, 450, 450) })

	-- ⭐ ONE CanvasGroup around everything, so open/close is a SINGLE GroupTransparency tween however
	-- many options there are. The old code tweened every option label separately, on every open and
	-- every close.
	local root = new("CanvasGroup", { Parent = win._gui, Visible = false, ZIndex = 60, GroupTransparency = 1,
		BackgroundColor3 = ACCENT, BackgroundTransparency = 0, BorderSizePixel = 0,
		Size = UDim2.fromOffset(MENU_W, 0) })
	corner(root, 6)
	local scl = new("UIScale", { Parent = root, Scale = 0.96 })
	vlist(root, 0)

	local searchBox
	if searchOn then
		local wrap = new("Frame", { Parent = root, LayoutOrder = 0, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, SEARCH_H) })
		pad(wrap, 6, 8, 2, 8)
		searchBox = new("TextBox", { Parent = wrap, BackgroundColor3 = INK, BackgroundTransparency = 0.9,
			BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), Text = "", PlaceholderText = "SEARCH",
			TextColor3 = INK, PlaceholderColor3 = INK, FontFace = bodyFont(), TextSize = 11,
			ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left })
		corner(searchBox, 4); pad(searchBox, 0, 8, 0, 8)
	end

	local menu = new("ScrollingFrame", { Parent = root, LayoutOrder = 1, BackgroundTransparency = 1,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0), CanvasSize = UDim2.new(),
		ScrollBarThickness = 0, ScrollingEnabled = false, -- layout() turns both on only for a list that overflows
		ScrollBarImageColor3 = INK, ScrollBarImageTransparency = 0.5,
		ScrollingDirection = Enum.ScrollingDirection.Y, Active = true })
	vlist(menu, 0); pad(menu, 4, 0, 4, 0)

	local rows, isOpen, conns = {}, false, {}
	local T = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	-- how many rows are showing right now (search hides rows, it never destroys them)
	local function visibleCount()
		local n = 0
		for _, r in ipairs(rows) do if r.Visible then n = n + 1 end end
		return n
	end

	local function layout()
		local full = visibleCount() * OPT_H + PAD_Y
		local listH = math.min(full, maxDH)
		menu.Size = UDim2.new(1, 0, 0, listH)
		-- ⭐ EXPLICIT CANVAS + A SCROLLBAR ONLY WHEN IT OVERFLOWS (2026-10-24, user "munculin slidernya kek glitching").
		-- With AutomaticCanvasSize the canvas was exactly the frame's height, and the open tween's UIScale (0.96 -> 1)
		-- rounded the two apart for a few frames: a scrollbar flickered in and out on a list that fits.
		local over = full > maxDH
		menu.CanvasSize = UDim2.new(0, 0, 0, full)
		menu.ScrollBarThickness = over and 4 or 0
		menu.ScrollingEnabled = over
		if not over then menu.CanvasPosition = Vector2.zero end
		root.Size = UDim2.fromOffset(btn.Size.X.Offset, listH + (searchOn and SEARCH_H or 0))
	end

	-- ⭐ Position from SIGNALS, never per frame (this is what both reference libraries do).
	-- Clamped to the viewport with an edge buffer, and flipped above the button when it would not
	-- fit below - Cascade's math.clamp approach rather than WindUI's hard-coded topbar offset.
	local EDGE = 6
	local function positionAt()
		if not btn.Parent then return end
		local sf = win._scroll
		if isOpen and (btn.AbsolutePosition.Y + btn.AbsoluteSize.Y < sf.AbsolutePosition.Y
			or btn.AbsolutePosition.Y > sf.AbsolutePosition.Y + sf.AbsoluteSize.Y) then -- its row was scrolled away
			if win._closePopup then win:_closeAnyPopup() end
			return
		end
		local p = win._panel
		local sc = math.max(win._scale.Scale, 0.01)
		local bx = p.Position.X.Offset + (btn.AbsolutePosition.X - p.AbsolutePosition.X)
		local by = p.Position.Y.Offset + (btn.AbsolutePosition.Y - p.AbsolutePosition.Y)
		local onScreenH = root.Size.Y.Offset * sc
		local below = by + btn.AbsoluteSize.Y + 6
		local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
		-- not enough room under the button -> open upwards instead of running off the screen
		if below + onScreenH > vp.Y - EDGE then
			local above = by - onScreenH - 6
			if above >= EDGE then below = above end
		end
		root.Position = UDim2.fromOffset(bx, below)
		-- ⭐ size the shadow from the menu's OWN offsets scaled by the panel zoom. AbsoluteSize already
		-- includes the UIScale the shadow does not carry, which is why the old padding drifted on zoom.
		local w, h = root.Size.X.Offset * sc, onScreenH
		shadow.Position = UDim2.fromOffset(bx - SH_X, below - SH_TOP + SH_DROP)
		shadow.Size = UDim2.fromOffset(w + SH_X * 2, h + SH_TOP + SH_BOT)
	end

	local function close()
		if not isOpen then return end
		isOpen = false
		if win._openDropdown == root then win._openDropdown, win._closePopup = nil, nil end
		for _, c in ipairs(conns) do c:Disconnect() end
		conns = {}
		tween(root, { GroupTransparency = 1 }, T)
		tween(shadow, { ImageTransparency = 1 }, T)
		tween(scl, { Scale = win._scale.Scale * 0.96 }, T)
		tween(arrow, { Rotation = 0 }, T); tween(btn, { BackgroundTransparency = 0.9 }, T)
		task.delay(0.2, function() if not isOpen then root.Visible = false; shadow.Visible = false end end)
	end

	-- locked = shown greyed out and unclickable (api:SetLocked); dims = the parts that grey out per option
	local locked, dims, ticks = {}, {}, {}
	local function refreshTicks() for o, t in pairs(ticks) do t.Visible = o == value end end
	-- rows are (re)built from allOpts; api:SetOptions swaps the list in place (e.g. a live player list)
	local function buildRows()
	for _, r in ipairs(rows) do r:Destroy() end
	rows, dims, cbFills, ticks = {}, {}, {}, {}
	for i, opt in ipairs(allOpts) do
		local ob = new("TextButton", { Parent = menu, LayoutOrder = i, AutoButtonColor = false,
			BackgroundColor3 = INK, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, OPT_H),
			Text = "", TextColor3 = inkOf(opt), FontFace = bodyFont(), TextSize = 12 })
		if multi then   -- checkbox on the left + left-aligned label
			local cbx = new("Frame", { Parent = ob, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 11, 0.5, 0),
				Size = UDim2.fromOffset(15, 15), BackgroundColor3 = INK, BackgroundTransparency = 1 })
			corner(cbx, 3)
			local st = stroke(cbx, 1.5, INK)
			local fill = new("Frame", { Parent = cbx, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.6, 0.6), BackgroundColor3 = INK, BorderSizePixel = 0, Visible = selSet[opt] == true })
			corner(fill, 2)
			cbFills[opt] = fill
			local ic = icons and makeIcon(ob, icons[opt], 16, 0) or nil
			if ic and cfg.IconMask then ic.ImageColor3 = INK end
			if ic then ic.AnchorPoint = Vector2.new(0, 0.5); ic.Position = UDim2.new(0, 33, 0.5, 0) end
			local lx = icons and 55 or 34
			local lbl = new("TextLabel", { Parent = ob, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, lx, 0.5, 0), Size = UDim2.new(1, -(lx + 6), 1, 0), TextColor3 = inkOf(opt),
				FontFace = bodyFont(), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left })
			say(lbl, opt, true)
			dims[opt] = { lbl = lbl, st = st, ic = ic }
		else   -- optional icon, left-aligned label like the button above it, a tick on the pick
			local ic = icons and makeIcon(ob, icons[opt], 16, 0) or nil
			if ic and cfg.IconMask then ic.ImageColor3 = INK end
			if ic then ic.AnchorPoint = Vector2.new(0, 0.5); ic.Position = UDim2.new(0, 12, 0.5, 0) end
			local lbl = new("TextLabel", { Parent = ob, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, icons and 36 or 12, 0.5, 0), Size = UDim2.new(1, icons and -64 or -40, 1, 0), TextColor3 = inkOf(opt),
				FontFace = bodyFont(), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd })
			say(lbl, opt, true)
			local tick = makeIcon(ob, "check", 14)
			tick.AnchorPoint, tick.Position, tick.Visible = Vector2.new(0.5, 0.5), UDim2.new(1, -16, 0.5, 0), opt == value
			ticks[opt] = tick
			dims[opt] = { lbl = lbl, ic = ic }
		end
		rows[#rows + 1] = ob
		listen(ob.MouseEnter, function() if isOpen and not locked[opt] then tween(ob, { BackgroundTransparency = 0.85 }) end end)
		listen(ob.MouseLeave, function() tween(ob, { BackgroundTransparency = 1 }) end)
		listen(ob.MouseButton1Click, function()
			if locked[opt] then return end
			if multi then                      -- toggle, keep the menu open
				selSet[opt] = (not selSet[opt]) or nil
				cbFills[opt].Visible = selSet[opt] == true
				refreshPreview()
				if cfg.Callback then task.spawn(cfg.Callback, selectedList()) end
			else
				value = opt; vlbl.Text = caps(tr(opt)); vlbl.TextColor3 = inkOf(opt); setHeaderIcon(opt); refreshTicks(); close()
				if cfg.Callback then task.spawn(cfg.Callback, opt) end
			end
		end)
	end
	layout()
	end
	buildRows()

	-- ⭐ FILTER = .Visible only, and ONE re-measure per keystroke. WindUI does its two recalcs INSIDE
	-- the per-option loop, i.e. O(n) layout reads per keypress on a long list. Plain-text find (the
	-- `true` 4th arg) so a "(" or "%" typed into the box cannot blow up as a Lua pattern.
	-- hidden = options taken out by api:SetHidden (e.g. already picked in a sibling dropdown); search filters the rest
	local hidden = {}
	local function applyFilter()
		local q = searchBox and low(searchBox.Text) or ""
		for k, r in ipairs(rows) do
			r.Visible = not hidden[allOpts[k]] and ((q == "") or (string.find(both(allOpts[k]), q, 1, true) ~= nil))
		end
		layout(); positionAt()
	end
	if searchBox then
		listen(searchBox:GetPropertyChangedSignal("Text"), applyFilter)
	end

	local function open()
		isOpen = true
		local vs = win._scale.Scale            -- match the panel's responsive zoom
		scl.Scale = vs * 0.96
		root.Visible = true; shadow.Visible = true
		layout(); positionAt(); task.defer(positionAt)  -- one deferred pass so layout has settled
		tween(root, { GroupTransparency = 0 }, T)
		tween(shadow, { ImageTransparency = 0.74 }, T)
		tween(scl, { Scale = vs }, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
		tween(arrow, { Rotation = 180 }, T); tween(btn, { BackgroundTransparency = 0.82 }, T)
		-- follow the button/panel through SIGNALS rather than a RenderStepped poll
		conns[#conns + 1] = listen(btn:GetPropertyChangedSignal("AbsolutePosition"), positionAt)
		conns[#conns + 1] = listen(win._panel:GetPropertyChangedSignal("AbsolutePosition"), positionAt)
		conns[#conns + 1] = listen(win._panel:GetPropertyChangedSignal("AbsoluteSize"), positionAt)
		win._openDropdown = root; win._closePopup = close; win._openBtn = btn
	end

	listen(btn.MouseEnter, function() if not isOpen and not disabled then tween(btn, { BackgroundTransparency = 0.82 }) end end)
	listen(btn.MouseLeave, function() if not isOpen and not disabled then tween(btn, { BackgroundTransparency = 0.9 }) end end)
	listen(btn.MouseButton1Click, function()
		if disabled then return end
		if win._closePopup and win._openDropdown ~= root then win._closePopup(); win._openDropdown = nil; win._closePopup = nil end
		if isOpen then close() else open() end
	end)
	applyDisabled()

	-- ⭐ CLOSE ON AN OUTSIDE CLICK. Nothing did this before - the menu only closed when another
	-- dropdown opened or the tab changed, so clicking empty panel space left it hanging. ONE listener
	-- per WINDOW, shared by every dropdown in it: both reference libraries connect one InputBegan per
	-- DROPDOWN, which is the single place neither of them scales.
	if not win._outsideConn then
		win._outsideConn = listen(UserInputService.InputBegan, function(i, gpe)
			if gpe then return end
			if i.UserInputType ~= Enum.UserInputType.MouseButton1 and i.UserInputType ~= Enum.UserInputType.Touch then return end
			local pop = win._openDropdown
			if not (pop and pop.Visible and win._closePopup) then return end
			local m = i.Position -- same space as AbsolutePosition; GetMouseLocation adds the top-bar inset
			local function inside(o)
				local ap, as = o.AbsolutePosition, o.AbsoluteSize
				return m.X >= ap.X and m.X <= ap.X + as.X and m.Y >= ap.Y and m.Y <= ap.Y + as.Y
			end
			-- the button itself is excluded by its own click handler, which toggles; this only has to
			-- avoid stealing a click that landed in the open menu.
			if inside(pop) then return end
			if win._openBtn and inside(win._openBtn) then return end
			win._closePopup(); win._openDropdown = nil; win._closePopup = nil
		end)
	end

	local api = {
		Get = function() return multi and selectedList() or value end,
		Set = function(_, v)
			if multi then
				selSet = {}
				if type(v) == "table" then for _, o in ipairs(v) do selSet[o] = true end end
				refreshChecks(); refreshPreview()
			else
				value = v; vlbl.Text = caps(tr(v)); vlbl.TextColor3 = inkOf(v); setHeaderIcon(v); refreshTicks()
			end
		end,
		SetDisabled = function(_, v) disabled = v and true or false; if disabled and isOpen then close() end; applyDisabled() end,
		-- replace the option list (rebuilds the rows); the current pick and hidden/locked sets are kept
		SetOptions = function(self, list)
			allOpts = type(list) == "table" and list or {}
			cfg.Options = allOpts
			buildRows()
			local l = {}
			for o in pairs(locked) do l[#l + 1] = o end
			if #l > 0 then self:SetLocked(l) end
			if multi then refreshPreview() end
			applyFilter()
		end,
		-- hide these options (a list of names); a hidden option that was selected is deselected and Callback fires
		SetHidden = function(_, list)
			hidden = {}
			for _, o in ipairs(type(list) == "table" and list or {}) do hidden[o] = true end
			if multi then
				local dropped = false
				for o in pairs(hidden) do if selSet[o] then selSet[o] = nil; dropped = true end end
				if dropped then
					refreshChecks(); refreshPreview()
					if cfg.Callback then task.spawn(cfg.Callback, selectedList()) end
				end
			end
			applyFilter()
		end,
		-- grey these options out (a list of names): still listed, not clickable; a locked pick is deselected
		SetLocked = function(_, list)
			locked = {}
			for _, o in ipairs(type(list) == "table" and list or {}) do locked[o] = true end
			for o, d in pairs(dims) do
				local t = locked[o] and 0.6 or 0
				if d.lbl then d.lbl.TextTransparency = t end
				if d.st then d.st.Transparency = t end
				if d.btn then d.btn.TextTransparency = t end
				if d.ic then d.ic.ImageTransparency = t end
			end
			if multi then
				local dropped = false
				for o in pairs(locked) do if selSet[o] then selSet[o] = nil; dropped = true end end
				if dropped then
					refreshChecks(); refreshPreview()
					if cfg.Callback then task.spawn(cfg.Callback, selectedList()) end
				end
			end
		end,
	}
	bindFlag(win, cfg, function() return multi and selectedList() or value end, function(v) api:Set(v) end)
	return api
end

-- A dropdown as its own row.
function Tab:Dropdown(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	return dropdownControl(win, ctrl, cfg)
end

-- ⭐ DROPDOWN GROUP: a Dropdown that owns a panel, like ToggleGroup owns one (2026-12-16, user: "Vehicle Type" heads its
-- Vehicle + Auto Repair rows). Same row, same accordion; the chevron sits right of the dropdown button.
--     DropdownGroup{ Title = ..., Options = {...}, Default = ..., Callback = function(v) end,
--                    Settings = function(sub) sub:Dropdown{...}; sub:Toggle{...} end }
function Tab:DropdownGroup(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local api = dropdownControl(win, ctrl, cfg)
	attachPanel(self, win, cfg, ctrl)
	return api
end
-- (after dropdownControl: it is a local defined above Tab:Dropdown, so an earlier definition saw nil)

-- Colour picker: pick from preset swatches. Override the set with Swatches = { "RRGGBB", ... }.
function Tab:Colorpicker(cfg)
	local win = self._win
	autosaveCb(win, cfg)
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); addDesc(left, cfg)
	local swatches = cfg.Swatches or { "A8D8EA", "EAA8D8", "C9A8EA", "A8EAB6", "EAD8A8" }
	local value = cfg.Default or swatches[1]
	local row = new("Frame", { Parent = ctrl, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 30) })
	hlist(row, 6).VerticalAlignment = Enum.VerticalAlignment.Center
	local btns = {}
	local function render()
		for hex, b in pairs(btns) do
			local a = hex == value
			b.stroke.Transparency = a and 0 or 1
			b.tick.Visible = a
			tween(b.dot, { Size = UDim2.fromOffset(a and 22 or 24, a and 22 or 24) })
		end
	end
	for i, hex in ipairs(swatches) do
		local c = Color3.fromHex(hex)
		local b = new("TextButton", { Parent = row, LayoutOrder = i, AutoButtonColor = false, Text = "", BackgroundTransparency = 1,
			Size = UDim2.fromOffset(30, 30) })
		corner(b, 999)
		local st = stroke(b, 2, INK, 1)
		local dot = new("Frame", { Parent = b, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(24, 24), BackgroundColor3 = c, BorderSizePixel = 0 })
		corner(dot, 999); stroke(dot, 1, INK, 0.75)
		local tick = makeIcon(dot, "check", 14)
		tick.AnchorPoint, tick.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		tick.ImageColor3 = contrast(c, INK_DARK) >= contrast(c, INK_LIGHT) and INK_DARK or INK_LIGHT
		RAW[dot], RAW[tick] = true, true -- their colour is the choice, not the theme
		btns[hex] = { btn = b, stroke = st, dot = dot, tick = tick }
		listen(b.MouseEnter, function() if hex ~= value then tween(dot, { Size = UDim2.fromOffset(27, 27) }) end end)
		listen(b.MouseLeave, function() if hex ~= value then tween(dot, { Size = UDim2.fromOffset(24, 24) }) end end)
		listen(b.MouseButton1Click, function()
			value = hex; render()
			if cfg.Callback then task.spawn(cfg.Callback, Color3.fromHex(hex)) end
		end)
	end
	render()
	local api = {
		Set = function(_, c) value = (typeof(c) == "Color3") and c:ToHex() or tostring(c); render() end,
		Get = function() return Color3.fromHex(value) end,
	}
	bindFlag(win, cfg, function() return value end, function(hex) value = tostring(hex); render() end)
	return api
end

-- the language picker, for any page: every copy shows the same choice (the menu settings carry one already)
function Tab:Language()
	local win = self._win
	if not win._languages then return end
	local names, codes, nameOf = { "Auto" }, { Auto = "auto" }, { auto = "Auto" }
	for _, l in ipairs(win._languages) do
		names[#names + 1] = l[2]; codes[l[2]] = l[1]; nameOf[l[1]] = l[2]
	end
	local row = self:Dropdown{ Title = "Language", Desc = "Auto follows your region", Keywords = "bahasa idioma",
		Options = names, Default = nameOf[win._lang] or "Auto", Callback = function(name) win:SetLanguage(codes[name] or "auto") end }
	win._langRows[#win._langRows + 1] = function() row:Set(nameOf[win._lang] or "Auto") end
	return row
end

-- the menu's own settings (behind the gear); saved by the window
function Tab:_menuSettings()
	local win = self._win
	self:Section{ Title = "Menu Settings", Icon = "sliders-horizontal" }
	self:Colorpicker{ Title = "Theme", Swatches = THEMES, Default = string.upper(ACCENT:ToHex()),
		Callback = function(c) win:SetAccent(c) end }
	self:Language()
	win._sizeRow = self:Number{ Title = "Size", Min = math.floor(ZOOM_MIN * 100 + 0.5), Max = 180, Step = 5, Suffix = "%",
		Default = math.floor((win._zoom or 1) * 100 + 0.5), Callback = function(n) win:SetSize(n / 100) end }
	self:Toggle{ Title = "Floating Button", Desc = "Close the menu into a small button", Default = win._useFab,
		Callback = function(on) win:SetMenuButton(on) end }
	self:Keybind{ Title = "Menu Key", Default = win._key.Name, Callback = function(k) win:SetToggleKey(k) end }
end

-- Button. Options beyond the usual Title/Desc/Icon:
--   Text        the label on the button itself (default "Run")
--   ButtonIcon  a Lucide name drawn inside the button, left of the label
--   Danger      red fill + red text, for destructive actions
--   Placeholder adds a TextBox beside the button; its text is passed to Callback
--   Options     adds a Dropdown beside the button; the selection is passed to Callback
-- Callback(inputText, selectedOption) — each nil unless the matching option was given.
-- ⭐ This used to render "EXECUTE →" for every button in the library, so a row titled "Save Config
-- to Workspace" got a button labelled EXECUTE with an arrow (2026-09-22, user "execute jelek banget").
function Tab:Button(cfg)
	local win = self._win
	local _, left, top, ctrl = makeRow(self._page, cfg)
	addLabelAndBadge(top, cfg); local descLbl = addDesc(left, cfg)
	hlist(ctrl, 10).VerticalAlignment = Enum.VerticalAlignment.Center

	-- ⭐ optional read-only CELLS to the LEFT of the button (mockup: "Players 6/28 | Uptime 0h 55m"
	-- sitting beside Refresh). Same visual language as Tab:Stats — caption over value, hairline
	-- dividers, rounded outline — but compact and INSIDE the row, so one row can carry live numbers
	-- without a separate full-width strip above it.
	-- cfg.Cells = { { Title = "Players", Value = "6/28" }, ... }; update later with row:SetCells{...}.
	local cellLabels
	if type(cfg.Cells) == "table" and #cfg.Cells > 0 then
		cellLabels = {}
		-- ⭐ NO FIXED HEIGHTS ANYWHERE (2026-09-23, user "kurang rapih paddingnya"). The first cut pinned
		-- the box and each cell to 46px and padded 6/6 inside that, so the text sat wherever the leftover
		-- space fell and the top/bottom gaps did not match. Letting AutomaticSize derive the height from
		-- the content means the symmetric padding below IS the padding you see -- it cannot go lopsided.
		-- The divider keeps a pixel height on purpose: a scale-height child inside an AutomaticSize parent
		-- resolves against a 0 base and collapses (the same trap addDesc documents).
		local box = new("Frame", { Parent = ctrl, LayoutOrder = 0, BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0) })
		corner(box, 8); stroke(box, 1, INK, 0.82)
		hlist(box, 0)
		for i, it in ipairs(cfg.Cells) do
			if i > 1 then
				new("Frame", { Parent = box, LayoutOrder = i * 2 - 1, BackgroundColor3 = INK,
					BackgroundTransparency = 0.86, BorderSizePixel = 0, Size = UDim2.fromOffset(1, 26) })
			end
			local cell = new("Frame", { Parent = box, LayoutOrder = i * 2, BackgroundTransparency = 1,
				AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0) })
			-- ⭐ (t, r, b, l). Written 16, 9, 16, 9 this was 16 of VERTICAL padding on a two-line cell and
			-- only 9 at the sides -- the opposite of what a short, wide stat cell wants. Same slot mix-up
			-- as the settings panel above; found by auditing every pad() call after that one.
			pad(cell, 6, 14, 6, 14)
			vlist(cell, 2)
			-- label() is already AutomaticSize.XY, so these size to their own text: no wrapping-to-zero
			-- of the kind addDesc warns about, and the box grows to fit whatever the values become.
			local cap = say(label(cell, "", 10, Enum.FontWeight.Medium, INK), it.Title, true)
			cap.LayoutOrder = 1; cap.TextTransparency = 0.45
			local val = label(cell, tostring(it.Value or ""), 14, Enum.FontWeight.Bold, INK)
			val.LayoutOrder = 2
			cellLabels[i] = val
		end
	end

	-- optional text box to the LEFT of the button (mockup: "Config name..." beside Save)
	local box
	if cfg.Placeholder then
		box = new("TextBox", { Parent = ctrl, LayoutOrder = 1, BackgroundColor3 = INK, BackgroundTransparency = CTRL_REST,
			BorderSizePixel = 0, Size = UDim2.fromOffset(cfg.InputWidth or 190, CTRL_H), Text = "",
			-- ⭐ upper-cased like every other caption in a row (titles and descs both are), so a lone
			-- lower-case placeholder does not read as a different design. Only the PLACEHOLDER: what the
			-- user types is untouched, which matters because Tab:Input uppercasing real text is what
			-- destroyed webhook URLs and is why this box exists at all.
			TextColor3 = INK, PlaceholderColor3 = INK,
			FontFace = bodyFont(), TextSize = 12, ClearTextOnFocus = false,
			-- ⭐ clip and truncate: a long value (a webhook URL, a path) otherwise runs straight out of the
			-- box, which is a bug the caller then has to patch from outside.
			ClipsDescendants = true, TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left })
		corner(box, CTRL_R); pad(box, 0, 12, 0, 12); say(box, cfg.Placeholder, true, "PlaceholderText")
	end

	-- ⭐ optional dropdown to the LEFT of the button, sharing the control row. It reuses the same
	-- dropdownControl the Dropdown element uses, so popup, search and outside-click behave identically
	-- instead of being reimplemented here.
	local pick
	if type(cfg.Options) == "table" and #cfg.Options > 0 then
		local holder = new("Frame", { Parent = ctrl, LayoutOrder = 0, BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0) })
		pick = dropdownControl(win, holder, {
			Options = cfg.Options, Default = cfg.Default, Placeholder = cfg.OptionPlaceholder,
			MaxHeight = cfg.MaxHeight,
		})
	end

	local danger = cfg.Danger == true
	local fg = danger and DANGER or ACCENT
	local btn = new("TextButton", { Parent = ctrl, LayoutOrder = 2, AutoButtonColor = false,
		BackgroundColor3 = danger and DANGER or INK, BackgroundTransparency = danger and 0.88 or 0,
		BorderSizePixel = 0, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, CTRL_H), Text = "" })
	-- ⭐ CONTENT IN NORMAL FLOW, NOT A CENTRED OVERLAY (2026-09-22, user "button juga rusak").
	-- The label used to sit in a wrapper anchored (0.5,0.5) at Position fromScale(0.5,0.5), and
	-- AutomaticSize EXCLUDES scale-positioned children — the dependency is circular — so this button
	-- could never grow to fit. MEASURED: btn 97 vs content 122 for "Reset to Default", icon hanging
	-- 12px outside the fill, while short labels like "Save" (52) fit by luck. The flaw predates the
	-- redesign; "EXECUTE" was simply always short enough to hide it.
	-- (The TAB button's icon wrapper keeps that pattern on purpose: a tab is FIXED width, so centring
	-- a scale-positioned child in it is correct — nothing there depends on AutomaticSize.)
	-- Vertical padding is 0 on purpose: the height is fixed at CTRL_H and VerticalAlignment centres the row.
	corner(btn, CTRL_R); pad(btn, 0, 15, 0, 15)
	local bl = hlist(btn, 8)
	bl.VerticalAlignment = Enum.VerticalAlignment.Center
	bl.HorizontalAlignment = Enum.HorizontalAlignment.Center
	makeIcon(btn, cfg.ButtonIcon, 16, 1, fg)
	local l = say(label(btn, "", 13, Enum.FontWeight.ExtraBold, fg), cfg.Text or "Run"); l.LayoutOrder = 2

	local restT = danger and 0.88 or 0
	listen(btn.MouseEnter, function() tween(btn, { BackgroundTransparency = danger and 0.8 or 0.12 }) end)
	listen(btn.MouseLeave, function() tween(btn, { BackgroundTransparency = restT }) end)
	local armed = 0
	listen(btn.MouseButton1Click, function()
		if danger and cfg.Confirm ~= false then -- destructive: the first press asks, a second within 3 s does it
			if os.clock() > armed then
				armed = os.clock() + 3
				say(l, cfg.ConfirmText or "Press again")
				task.delay(3, function() if os.clock() >= armed then say(l, cfg.Text or "Run") end end)
				return
			end
			armed = 0; say(l, cfg.Text or "Run")
		end
		-- ⭐ NO AUTOMATIC TOAST (2026-09-22, user "jangan pakai toast yg dari lib"). Every button used to
		-- fire the library toast with its own title on click, which says nothing the user did not just do and
		-- pre-empts the caller's own message. Callers report their real outcome themselves — in this project
		-- through the Roblox notification (StarterGui SetCore SendNotification), not this library's.
		if cfg.Callback then task.spawn(cfg.Callback, box and box.Text or nil, pick and pick:Get() or nil) end
	end)
	return { Instance = btn, Input = box, Pick = pick,
		SetText = function(_, t) say(l, t) end, -- the label on the button itself
		-- live sub-caption: lets ONE row carry changing values (players, uptime) instead of needing a
		-- separate Stats strip beside it. Upper-cased to match addDesc, which builds it upper-cased.
		SetDesc = function(_, t) if descLbl then say(descLbl, t, true) end end,
		-- update the inline cells' VALUES in place (captions are fixed at build)
		SetCells = function(_, values)
			if not cellLabels then return end
			for i, v in ipairs(values or {}) do
				local l = cellLabels[i]
				if l then l.Text = tostring(v) end
			end
		end,
		GetText = function() return box and box.Text or "" end }
end

-- Stats strip: a row of read-only cells (caption / value / sub-caption) for the top of a tab.
-- cfg = { Items = { { Title = "Bank", Value = "$0", Desc = "Cash banked" }, ... } }
-- NOT uppercased on purpose - every control row here is UPPERCASE, so mixed case is what marks
-- this out as a readout rather than something you can click.
-- Cells split the width evenly MINUS the 1px dividers, so the row can never overflow the page.
function Tab:Stats(cfg)
	local items = (type(cfg) == "table" and cfg.Items) or {}
	local n = #items
	if n == 0 then return { Set = function() end, SetAll = function() end } end
	local outer = new("Frame", { Parent = self._page, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	-- ⭐ equal above and below (2026-09-21, user "padding atas dan bawah ga sama"). 16/6 was copied
	-- from Section, where the header leans into the rows under it; this is a card and wants symmetry.
	pad(outer, 0, 24, 0, 24) -- vertical rhythm belongs to the page (see CreateTab)
	local card = new("Frame", { Parent = outer, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	corner(card, 8); stroke(card, 1, INK, 0.82)
	local row = new("Frame", { Parent = card, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	local grid = { list = hlist(row, 0), cells = {}, lines = {} }
	RESP.grids[#RESP.grids + 1] = grid
	local cells = {}
	for i, it in ipairs(items) do
		if i > 1 then
			grid.lines[#grid.lines + 1] = new("Frame", { Parent = row, LayoutOrder = i * 2 - 1, BackgroundColor3 = INK,
				BackgroundTransparency = 0.86, BorderSizePixel = 0, Size = UDim2.fromOffset(1, 58) })
		end
		-- the -(n-1)/n offset is the dividers' 1px each, shared out so the cells still total 100%
		local cell = new("Frame", { Parent = row, LayoutOrder = i * 2, BackgroundTransparency = 1,
			Size = UDim2.new(1 / n, -(n - 1) / n, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
		grid.cells[i] = cell
		pad(cell, 14, 16, 14, 18)
		vlist(cell, 3)
		local function line(text, size, weight, trans, order)
			local l = label(cell, text, size, weight, INK)
			l.LayoutOrder = order; l.TextTransparency = trans
			-- wrap instead of AutomaticSize.X-ing past the cell edge on a narrow panel
			l.AutomaticSize = Enum.AutomaticSize.Y; l.Size = UDim2.new(1, 0, 0, 0); l.TextWrapped = true
			return l
		end
		-- optional per-tile icon left of the title (Lucide tinted, game art in its own colours)
		if iconProps(it.Icon) then
			local head = new("Frame", { Parent = cell, LayoutOrder = 1, BackgroundTransparency = 1,
				AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0) })
			hlist(head, 6).VerticalAlignment = Enum.VerticalAlignment.Center
			makeIcon(head, it.Icon, 16, 0)
			local t = say(label(head, "", 13, Enum.FontWeight.Medium, INK), it.Title)
			t.LayoutOrder = 1; t.TextTransparency = 0.3
		else
			say(line("", 13, Enum.FontWeight.Medium, 0.3, 1), it.Title)
		end
		cells[i] = line(tostring(it.Value or ""), 21, Enum.FontWeight.ExtraBold, 0, 2)
		respDesc(say(line("", 11, Enum.FontWeight.Medium, 0.45, 3), it.Desc))
	end
	respGrid(grid)
	local handle = {}
	function handle:Set(i, value)
		local l = cells[i]
		if l then l.Text = tostring(value) end
	end
	function handle:SetAll(values)
		for i, v in ipairs(values or {}) do self:Set(i, v) end
	end
	return handle
end

-- Section header: a divider line + small bar + uppercase label to group controls.
-- ⭐ ROW STATE on every control (2026-10-07, user "kaya html button, kalau di-disable ga bisa dipencet"; and rows
-- that show only for the picked mode). Every builder's api gains:
--   api:SetVisible(bool)   -- hide/show the whole row; the page's list closes the gap
--   api:SetDisabled(bool)  -- dim the row and swallow every click on it (an overlay over the card)
-- and cfg.Visible = false / cfg.Disabled = true apply them at build. One wrapper instead of a line in each builder,
-- so a builder added later only has to be listed here.
local function rowState(row, api)
	api = type(api) == "table" and api or {}
	local block
	function api:SetVisible(v)
		local r = RESP.rows[row]
		if r then r.app = v ~= false; rowVis(row, r) else row.Visible = v ~= false end
	end
	-- reason (optional string): why it is locked, written ON the overlay ("Money Merge is active"); the wash goes
	-- near-opaque so the line reads over the row's own text instead of mixing with it
	function api:SetDisabled(d, reason)
		d = d and true or false
		if d and not block then
			-- Active TextButton = sinks the input the controls under it would get; ACCENT at 0.4 = the panel
			-- colour washed over the card, which is what reads as greyed-out on this theme
			block = new("TextButton", { Parent = row, Text = "", AutoButtonColor = false, Active = true,
				BackgroundColor3 = ACCENT, BackgroundTransparency = 0.4, BorderSizePixel = 0,
				Size = UDim2.fromScale(1, 1), ZIndex = 50, TextColor3 = INK,
				FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 12, TextWrapped = true })
			corner(block, 10)
		end
		if block then
			local msg = d and type(reason) == "string" and reason ~= "" and reason or ""
			block.Text = tr(msg)
			block.BackgroundTransparency = msg ~= "" and 0.1 or 0.4
			block.Visible = d
		end
		api.Disabled = d
	end
	function api:IsDisabled() return api.Disabled == true end
	return api
end
for _, name in ipairs({ "Toggle", "ToggleGroup", "Group", "Checkbox", "Slider", "Number", "Input", "Keybind", "Segmented",
	"Dropdown", "DropdownGroup", "Colorpicker", "Button" }) do
	local build = Tab[name]
	if build then
		Tab[name] = function(self, cfg, ...)
			local prev, sink = ROW_SINK, {}
			ROW_SINK = sink
			local api = build(self, cfg, ...)
			ROW_SINK = prev
			if not sink.row then return api end
			api = rowState(sink.row, api)
			if type(cfg) == "table" then
				if cfg.Visible == false then api:SetVisible(false) end
				if cfg.Disabled then api:SetDisabled(true) end
			end
			return api
		end
	end
end

function Tab:Section(cfg)
	local title = (type(cfg) == "table" and (cfg.Title or "")) or tostring(cfg or "")
	-- ⭐ NO DIVIDER WHEN THIS SECTION OPENS THE PAGE (2026-09-22). The hairline separates a section
	-- from the content ABOVE it; as the first element there is nothing above, and it lands ~13px under
	-- the tab bar's own bottom border (MEASURED: tab bar bottom 159, page top 160, divider at page Y 12)
	-- — two parallel rules that read as a rendering mistake. Later sections keep it; that is its case.
	local firstOnPage = true
	for _, c in ipairs(self._page:GetChildren()) do
		if c:IsA("GuiObject") then firstOnPage = false; break end
	end
	-- A SECTION IS A PLACE (2026-12-27): it returns a Tab, so rows can be put INTO it from anywhere, in any order -- the page
	-- is laid out once, up front, wherever the code that owns a row happens to live. Rows added to the page itself still
	-- land under the last section, as before.
	local box = new("Frame", { Parent = self._page, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	local boxList = vlist(box, FLAT[self._page] and 2 or RESP.compact and 6 or 10)
	RESP.boxes[box] = self._page
	if FLAT[self._page] then FLAT[box] = true else RESP.lists[boxList] = true end
	local sec = new("Frame", { Parent = box, BackgroundTransparency = 1, LayoutOrder = -1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	vlist(sec, 0)
	new("Frame", { Parent = sec, LayoutOrder = 1, BackgroundColor3 = INK, BackgroundTransparency = 0.78,
		BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Visible = not firstOnPage })
	local inner = new("Frame", { Parent = sec, LayoutOrder = 2, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	-- ⭐ the top pad follows the DIVIDER (2026-09-22). With a divider the label needs room under it;
	-- without one (first on the page) it must be 0, or the label sits lower than any other opening
	-- element. Bottom 2 + the page's 10 list gap = 12 below, matching the 12 above.
	RESP.heads[#RESP.heads + 1] = { pad = pad(inner, 0, 24, 2, 24), first = firstOnPage }
	respHead(RESP.heads[#RESP.heads])
	hlist(inner, 9).VerticalAlignment = Enum.VerticalAlignment.Center
	-- ⭐ cfg.Icon (2026-12-16, user: "ganti ke logo tiap job") replaces the dash: a Lucide name or an asset id. Game art is
	-- a white mask, unreadable on this theme, so it is inked like the label.
	local ic = type(cfg) == "table" and cfg.Icon and makeIcon(inner, cfg.Icon, 16, 1) or nil
	if ic then ic.ImageColor3 = INK
	else new("Frame", { Parent = inner, LayoutOrder = 1, BackgroundColor3 = INK, BorderSizePixel = 0, Size = UDim2.fromOffset(16, 2.5) }) end
	local info = { frame = box, title = title }
	RESP.section[self._page], RESP.section[box] = info, info
	local l = say(label(inner, "", 11, Enum.FontWeight.ExtraBold, INK), title, true)
	l.LayoutOrder = 2; l.TextTransparency = 0.15
	return setmetatable({ _win = self._win, _page = box, _title = title, Frame = box }, Tab)
end

------------------------------------------------------------------- Notify / toast
function NEON:Notify(text)
	local gui = self._gui
	local toast = new("Frame", { Parent = self._panel.Parent, BackgroundColor3 = ACCENT, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -30, 1, -30), AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 0, 46), ZIndex = 200 })
	stroke(toast, 1.5, INK).ZIndex = 200; corner(toast, 10)
	local wrap = new("Frame", { Parent = toast, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, 0), ZIndex = 201 })
	hlist(wrap, 12).VerticalAlignment = Enum.VerticalAlignment.Center
	pad(wrap, 0, 20, 0, 20)
	local star = label(wrap, "✳", 16, Enum.FontWeight.ExtraBold, INK); star.LayoutOrder = 1; star.ZIndex = 201
	local l = label(wrap, string.upper(text), 13, Enum.FontWeight.ExtraBold, INK); l.LayoutOrder = 2; l.ZIndex = 201
	toast.Position = UDim2.new(1, -30, 1, -16)
	tween(toast, { Position = UDim2.new(1, -30, 1, -30) }, TweenInfo.new(0.18, Enum.EasingStyle.Back))
	task.delay(1.7, function()
		if toast and toast.Parent then
			tween(toast, { Position = UDim2.new(1, -30, 1, 0) }, TWEEN)
			task.wait(0.2); toast:Destroy()
		end
	end)
end

-- Key / login page: brand panel + license-key form + success overlay.
--   Callback(key) -> boolean   (validates the key; may block on an HttpGet)
--   OnSuccess()                (runs once the key is accepted — build your menu here)
function NEON:CreateKeyPage(cfg)
	cfg = cfg or {}
	local DARK, LIGHT = Color3.fromHex("0C0C0C"), Color3.fromHex("EDEDED")
	local RED, GRN = Color3.fromHex("EAA8A8"), Color3.fromHex("A8EAB6")
	local GREY = Color3.fromRGB(120, 120, 120)
	local gui = mountRoot()

	local hwid = cfg.HWID
	if not hwid then
		local ok, id = pcall(function() return (gethwid and gethwid()) or game:GetService("RbxAnalyticsService"):GetClientId() end)
		hwid = tostring((ok and id) or "UNKNOWN-HWID")
	end
	local function spacer(parent, h, lo) return new("Frame", { Parent = parent, LayoutOrder = lo, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h) }) end

	-- CanvasGroup lets the whole card (+ shadow) fade at once for the show/hide animation
	local root = new("CanvasGroup", { Parent = gui, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(960, 760), GroupTransparency = 1 })
	local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
	local fit = math.min(1, (vp.X - 40) / 760, (vp.Y - 40) / 560)
	local uiscale = new("UIScale", { Parent = root, Scale = fit * 0.9 })
	-- soft drop shadow — same 9-slice, margin (34/side) and intensity as the menu
	new("ImageLabel", { Parent = root, BackgroundTransparency = 1, ZIndex = 0, Image = "rbxassetid://6014261993",
		ImageColor3 = Color3.new(0, 0, 0), ImageTransparency = 0.84, ScaleType = Enum.ScaleType.Slice, SliceCenter = Rect.new(49, 49, 450, 450),
		-- ⭐ offset down + heavier below, so it casts instead of glowing (2026-09-21). 19 above / 49
		-- below means the centre sits (49-19)/2 + 8 = 23px lower than the card's.
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 15), Size = UDim2.fromOffset(760 + 40, 560 + 42) })
	local card = new("Frame", { Parent = root, BackgroundColor3 = DARK, ZIndex = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(760, 560), ClipsDescendants = true, Active = true })
	corner(card, 4)
	-- panels live in their own row; close button + overlay sit OUTSIDE this layout so they
	-- don't get counted as list items (which shifted the whole card right)
	local row = new("Frame", { Parent = card, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	hlist(row, 0)
	-- show: pop + fade in.  exit(cb): shrink + fade out, then cb()
	tween(uiscale, { Scale = fit }, TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
	tween(root, { GroupTransparency = 0 }, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out))
	local function exit(cb)
		tween(uiscale, { Scale = fit * 0.92 }, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In))
		tween(root, { GroupTransparency = 1 }, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In))
		task.delay(0.24, function() if cb then cb() end end)
	end

	-- LEFT brand panel ------------------------------------------------------
	local left = new("Frame", { Parent = row, LayoutOrder = 1, BackgroundColor3 = ACCENT, Size = UDim2.new(0, 290, 1, 0), ClipsDescendants = true })
	local ltop = new("Frame", { Parent = left, BackgroundTransparency = 1, ZIndex = 2, AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromOffset(30, 34), Size = UDim2.new(1, -60, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	vlist(ltop, 0)
	local logoRow = new("Frame", { Parent = ltop, LayoutOrder = 1, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	hlist(logoRow, 11).VerticalAlignment = Enum.VerticalAlignment.Center
	if cfg.ShowLogo ~= false then
		local lbox = new("TextLabel", { Parent = logoRow, LayoutOrder = 1, BackgroundColor3 = INK, Size = UDim2.fromOffset(34, 34),
			Text = string.sub(cfg.Brand or "MODKIT", 1, 1), TextColor3 = ACCENT, FontFace = displayFont(), TextSize = 19 })
		corner(lbox, 8)
	end
	local blab = label(logoRow, string.upper(cfg.Brand or "MODKIT"), 16, Enum.FontWeight.Heavy, INK); blab.LayoutOrder = 2
	spacer(ltop, 34, 2)
	new("TextLabel", { Parent = ltop, LayoutOrder = 3, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0), Text = string.upper(cfg.Title or "KEY\nSYSTEM"), FontFace = displayFont(), TextSize = 54,
		TextColor3 = INK, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top })
	spacer(ltop, 14, 4)
	local sub = label(ltop, string.upper(cfg.Subtitle or "Authenticate your license to unlock the loader."), 11, Enum.FontWeight.Bold, INK)
	sub.LayoutOrder = 5; sub.Size = UDim2.new(1, 0, 0, 0); sub.AutomaticSize = Enum.AutomaticSize.Y; sub.TextWrapped = true; sub.TextTransparency = 0.4
	local lbot = new("Frame", { Parent = left, BackgroundTransparency = 1, ZIndex = 2, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 30, 1, -34), Size = UDim2.new(1, -60, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	vlist(lbot, 10)
	new("Frame", { Parent = lbot, LayoutOrder = 1, BackgroundColor3 = INK, BackgroundTransparency = 0.8, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1) })
	local statusRow = new("Frame", { Parent = lbot, LayoutOrder = 2, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 14) })
	local srL = new("Frame", { Parent = statusRow, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0) })
	hlist(srL, 7).VerticalAlignment = Enum.VerticalAlignment.Center
	local sdot = new("Frame", { Parent = srL, LayoutOrder = 1, BackgroundColor3 = INK, BorderSizePixel = 0, Size = UDim2.fromOffset(7, 7) }); corner(sdot, 999)
	tween(sdot, { BackgroundTransparency = 0.7 }, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true))
	local sol = label(srL, "SERVERS ONLINE", 10, Enum.FontWeight.Bold, INK); sol.LayoutOrder = 2
	local ver = label(statusRow, cfg.Build or "v2.4.1", 10, Enum.FontWeight.ExtraBold, INK); ver.AnchorPoint = Vector2.new(1, 0.5); ver.Position = UDim2.new(1, 0, 0.5, 0)

	-- RIGHT form panel ------------------------------------------------------
	local form = new("Frame", { Parent = row, LayoutOrder = 2, BackgroundTransparency = 1, Size = UDim2.new(1, -290, 1, 0) })
	pad(form, 38, 40, 38, 40)
	local fcol = new("Frame", { Parent = form, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	vlist(fcol, 0)
	if cfg.Step ~= false then
		local step = label(fcol, cfg.Step or "STEP 01 — AUTHENTICATION", 10, Enum.FontWeight.Bold, ACCENT); step.LayoutOrder = 1; step.TextTransparency = 0.3
		spacer(fcol, 8, 2)
	end
	new("TextLabel", { Parent = fcol, LayoutOrder = 3, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0), Text = string.upper(cfg.Heading or "ENTER LICENSE KEY"), FontFace = displayFont(), TextSize = 36, TextColor3 = LIGHT, TextXAlignment = Enum.TextXAlignment.Left })
	spacer(fcol, 7, 4)
	local note = label(fcol, string.upper(cfg.Note or "Paste the key bound to your HWID below"), 12, Enum.FontWeight.SemiBold, LIGHT); note.LayoutOrder = 5; note.TextTransparency = 0.55
	spacer(fcol, 24, 6)

	local inputArea = new("Frame", { Parent = fcol, LayoutOrder = 7, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 74) })
	local inputBox = new("Frame", { Parent = inputArea, BackgroundColor3 = INK, Size = UDim2.new(1, 0, 0, 50) })
	corner(inputBox, 4); local inStroke = stroke(inputBox, 1.5, ACCENT, 0.65)
	hlist(inputBox, 0).VerticalAlignment = Enum.VerticalAlignment.Center
	-- ⌘ | divider | text | divider | PASTE — equal 15px padding on the outer sides (dividers are
	-- their own list items so the padding can't push them inward)
	local prefix = new("TextLabel", { Parent = inputBox, LayoutOrder = 1, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), Text = "⌘", TextColor3 = ACCENT, FontFace = bodyFont(Enum.FontWeight.ExtraBold), TextSize = 15 })
	pad(prefix, 0, 15, 0, 15)
	new("Frame", { Parent = inputBox, LayoutOrder = 2, BackgroundColor3 = ACCENT, BackgroundTransparency = 0.8, BorderSizePixel = 0, Size = UDim2.new(0, 1, 1, 0) })
	local box = new("TextBox", { Parent = inputBox, LayoutOrder = 3, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), Text = "", PlaceholderText = cfg.Placeholder or "MODKIT-XXXX-XXXX-XXXX", PlaceholderColor3 = GREY, TextColor3 = LIGHT, ClearTextOnFocus = false, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left })
	new("UIPadding", { Parent = box, PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }); new("UIFlexItem", { Parent = box, FlexMode = Enum.UIFlexMode.Fill })
	new("Frame", { Parent = inputBox, LayoutOrder = 4, BackgroundColor3 = ACCENT, BackgroundTransparency = 0.8, BorderSizePixel = 0, Size = UDim2.new(0, 1, 1, 0) })
	local pasteBtn = new("TextButton", { Parent = inputBox, LayoutOrder = 5, BackgroundTransparency = 1, AutoButtonColor = false, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), Text = "PASTE", TextColor3 = ACCENT, TextTransparency = 0.3, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 10 })
	pad(pasteBtn, 0, 15, 0, 15)
	local msgRow = new("Frame", { Parent = inputArea, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 0, 16) })
	hlist(msgRow, 7).VerticalAlignment = Enum.VerticalAlignment.Center
	local msgDot = new("Frame", { Parent = msgRow, LayoutOrder = 1, BackgroundColor3 = ACCENT, BorderSizePixel = 0, Size = UDim2.fromOffset(6, 6), Visible = false }); corner(msgDot, 999)
	local msgLbl = label(msgRow, "", 11, Enum.FontWeight.Bold, ACCENT); msgLbl.LayoutOrder = 2; msgLbl.Visible = false

	spacer(fcol, 10, 8)
	local authBtn = new("TextButton", { Parent = fcol, LayoutOrder = 9, AutoButtonColor = false, BackgroundColor3 = ACCENT, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 50), Text = "" })
	corner(authBtn, 4); stroke(authBtn, 1.5, ACCENT)
	local authWrap = new("Frame", { Parent = authBtn, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0) })
	hlist(authWrap, 11).VerticalAlignment = Enum.VerticalAlignment.Center
	local spin = new("Frame", { Parent = authWrap, LayoutOrder = 1, BackgroundTransparency = 1, Size = UDim2.fromOffset(16, 16), Visible = false })
	local ring = new("Frame", { Parent = spin, ZIndex = 1, BackgroundColor3 = ACCENT, Size = UDim2.fromScale(1, 1) }); corner(ring, 999)
	new("UIGradient", { Parent = ring, Rotation = 45,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 0.9) }) })  -- comet fade
	local hole = new("Frame", { Parent = spin, ZIndex = 2, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(9, 9), BackgroundColor3 = DARK, BorderSizePixel = 0 }); corner(hole, 999)
	local authLbl = label(authWrap, "AUTHENTICATE", 14, Enum.FontWeight.ExtraBold, ACCENT); authLbl.LayoutOrder = 2

	spacer(fcol, 22, 10)
	local linkRow = new("Frame", { Parent = fcol, LayoutOrder = 11, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40) })
	hlist(linkRow, 10)
	local getBtn = new("TextButton", { Parent = linkRow, LayoutOrder = 1, AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.new(0, 0, 1, 0), Text = "GET A KEY →", TextColor3 = ACCENT, TextTransparency = 0.15, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 11 })
	new("UIFlexItem", { Parent = getBtn, FlexMode = Enum.UIFlexMode.Fill }); corner(getBtn, 4); stroke(getBtn, 1, ACCENT, 0.72)
	local hwidBtn
	if cfg.ShowHWID ~= false then   -- Copy-HWID button is optional (getBtn fills the row when hidden)
		hwidBtn = new("TextButton", { Parent = linkRow, LayoutOrder = 2, AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.new(0, 0, 1, 0), Text = "COPY HWID", TextColor3 = ACCENT, TextTransparency = 0.15, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 11 })
		new("UIFlexItem", { Parent = hwidBtn, FlexMode = Enum.UIFlexMode.Fill }); corner(hwidBtn, 4); stroke(hwidBtn, 1, ACCENT, 0.72)
	end

	spacer(fcol, 16, 12)
	local metaRow = new("Frame", { Parent = fcol, LayoutOrder = 13, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28) })
	new("Frame", { Parent = metaRow, BackgroundColor3 = ACCENT, BackgroundTransparency = 0.9, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromScale(0, 0) })
	local metaL = label(metaRow, "HWID · " .. string.upper(string.sub(tostring(hwid), 1, 22)), 9.5, Enum.FontWeight.SemiBold, LIGHT); metaL.AnchorPoint = Vector2.new(0, 1); metaL.Position = UDim2.new(0, 0, 1, 0); metaL.TextTransparency = 0.7
	local discordUrl = cfg.DiscordUrl or ("https://discord.gg/" .. string.gsub(cfg.Discord or "modkit", "^%s*gg/%s*", ""))
	local metaR = new("TextButton", { Parent = metaRow, AutoButtonColor = false, BackgroundTransparency = 1, Text = "DISCORD · " .. string.upper(cfg.Discord or "gg/modkit"), TextColor3 = LIGHT, TextTransparency = 0.7, FontFace = bodyFont(Enum.FontWeight.Bold), TextSize = 10, AutomaticSize = Enum.AutomaticSize.XY, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, 0, 1, 0), Size = UDim2.fromOffset(0, 0) })
	listen(metaR.MouseButton1Click, function()
		pcall(function() if setclipboard then setclipboard(discordUrl) end end)
		pcall(function() game:GetService("GuiService"):OpenBrowserWindow(discordUrl) end)
	end)
	listen(metaR.MouseEnter, function() metaR.TextTransparency = 0.3 end)
	listen(metaR.MouseLeave, function() metaR.TextTransparency = 0.7 end)

	-- SUCCESS overlay -------------------------------------------------------
	local overlay = new("Frame", { Parent = card, BackgroundColor3 = ACCENT, Size = UDim2.fromScale(1, 1), ZIndex = 5, Visible = false, Active = true })
	local ocol = new("Frame", { Parent = overlay, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, 440, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 6 })
	local ocolScale = new("UIScale", { Parent = ocol, Scale = 1 })
	local ov = vlist(ocol, 16); ov.HorizontalAlignment = Enum.HorizontalAlignment.Center
	local check = new("TextLabel", { Parent = ocol, LayoutOrder = 1, BackgroundTransparency = 1, Size = UDim2.fromOffset(72, 72), Text = "✓", TextColor3 = INK, FontFace = bodyFont(Enum.FontWeight.ExtraBold), TextSize = 34, ZIndex = 6 }); corner(check, 999); stroke(check, 2.5, INK)
	new("TextLabel", { Parent = ocol, LayoutOrder = 2, BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0), Text = "ACCESS\nGRANTED", FontFace = displayFont(), TextSize = 46, TextColor3 = INK, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 6 })
	local launch = label(ocol, "LAUNCHING LOADER…", 11, Enum.FontWeight.Bold, INK); launch.LayoutOrder = 3; launch.TextTransparency = 0.4; launch.TextXAlignment = Enum.TextXAlignment.Center; launch.Size = UDim2.new(1, 0, 0, 0); launch.AutomaticSize = Enum.AutomaticSize.Y; launch.ZIndex = 6

	-- close button (top-right) + drag the page by the brand panel (holder) -----
	local closeBtn = new("TextButton", { Parent = card, ZIndex = 20, AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 14), Size = UDim2.fromOffset(26, 26), BackgroundColor3 = INK, BackgroundTransparency = 0.55,
		Text = "✕", TextColor3 = LIGHT, TextSize = 13, FontFace = bodyFont(Enum.FontWeight.Bold) })
	corner(closeBtn, 4)
	listen(closeBtn.MouseEnter, function() tween(closeBtn, { BackgroundTransparency = 0.25 }) end)
	listen(closeBtn.MouseLeave, function() tween(closeBtn, { BackgroundTransparency = 0.55 }) end)
	listen(closeBtn.MouseButton1Click, function() exit(function() if gui.Parent then gui:Destroy() end; if cfg.OnClose then task.spawn(cfg.OnClose) end end) end)
	do
		local startIn, startPos
		left.Active = true
		local function move(i)
			local d = i.Position - startIn
			root.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
		listen(left.InputBegan, function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				startIn = i.Position; startPos = root.Position
				dragTrack(left, move)
				onRelease(i, function() dragTrack(left, nil) end)
			end
		end)
	end

	-- logic -----------------------------------------------------------------
	local status, loading = "idle", false
	local function refresh()
		local erry = status == "bad" or status == "empty"
		local bc = erry and RED or (status == "ok" and GRN or ACCENT)
		tween(inStroke, { Color = bc, Transparency = (erry or status == "ok") and 0 or 0.65 })
		local show = status ~= "idle"
		msgDot.Visible = show; msgLbl.Visible = show
		local map = { empty = "KEY FIELD IS EMPTY", bad = "INVALID OR EXPIRED KEY", checking = "VERIFYING WITH SERVER…", ok = "KEY ACCEPTED" }
		msgLbl.Text = map[status] or ""; msgLbl.TextColor3 = bc; msgDot.BackgroundColor3 = bc
		spin.Visible = loading
		authLbl.Text = loading and "AUTHENTICATING" or (status == "ok" and "UNLOCKED ✓" or "AUTHENTICATE")
		authLbl.TextColor3 = (status == "ok") and INK or ACCENT
		authBtn.BackgroundTransparency = (status == "ok") and 0 or (loading and 0.86 or 1)
	end
	local function shake() for i, dx in ipairs({ 7, -7, 5, -5, 3, -3, 0 }) do task.delay((i - 1) * 0.045, function() inputBox.Position = UDim2.fromOffset(dx, 0) end) end end
	listen(box:GetPropertyChangedSignal("Text"), function()
		local up = string.upper(box.Text)
		if box.Text ~= up then box.Text = up; return end
		if status == "bad" or status == "empty" then status = "idle"; refresh() end
	end)
	local function submit()
		if loading then return end
		local key = string.gsub(string.upper(box.Text), "%s", "")
		if key == "" then status = "empty"; refresh(); shake(); return end
		loading = true; status = "checking"; refresh()
		task.spawn(function()
			local valid = false
			if cfg.Callback then local s, r = pcall(cfg.Callback, key); valid = s and r and true or false else valid = (key == "DEMO") end
			loading = false
			if valid then
				status = "ok"; refresh(); task.wait(0.2)   -- brief "key accepted", then straight out to the menu
				exit(function()
					if cfg.OnSuccess then task.spawn(cfg.OnSuccess) elseif gui.Parent then gui:Destroy() end
				end)
			else
				status = "bad"; refresh(); shake()
			end
		end)
	end
	listen(authBtn.MouseButton1Click, submit)
	listen(box.FocusLost, function(enter) if enter then submit() end end)
	listen(pasteBtn.MouseButton1Click, function()
		local ok, t = pcall(function() return getclipboard and getclipboard() end)
		box.Text = (ok and t and t ~= "" and string.upper(t)) or "MODKIT-7F3A-9K2P-XR41"
		status = "idle"; refresh()
	end)
	listen(getBtn.MouseButton1Click, function()
		local url = cfg.GetKeyUrl or "https://discord.gg"
		pcall(function() if setclipboard then setclipboard(url) end end)
		pcall(function() game:GetService("GuiService"):OpenBrowserWindow(url) end)
	end)
	if hwidBtn then
		listen(hwidBtn.MouseButton1Click, function()
			pcall(function() if setclipboard then setclipboard(tostring(hwid)) end end)
			hwidBtn.Text = "COPIED ✓"; task.delay(1.4, function() if hwidBtn.Parent then hwidBtn.Text = "COPY HWID" end end)
		end)
	end
	local spinConn
	spinConn = listen(RunService.RenderStepped, function()
		if not gui.Parent then spinConn:Disconnect(); return end
		if spin.Visible then spin.Rotation = (spin.Rotation + 9) % 360 end
	end)
	listen(gui.Destroying, function() if spinConn then spinConn:Disconnect() end end)

	refresh()
	return { Gui = gui, Destroy = function() exit(function() gui:Destroy() end) end, Unlock = function() status = "ok"; refresh(); overlay.Visible = true end }
end

return setmetatable({}, { __index = NEON, __call = function(_, cfg) return NEON:CreateWindow(cfg) end })
