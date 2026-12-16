# NEON UI — Documentation

A single-file WindUI-style mod-menu UI library for Roblox exploit executors.
Style: cyan `#A8D8EA` / ink `#0A0A0A` (MODKIT / NEON), Anton display + Montserrat body.

**Contents:** [Loading](#loading) · [Window](#window) · [Tabs](#tabs) · [Elements](#elements)
(Toggle · Checkbox · Slider · Input · Keybind · Dropdown · Segmented · Colorpicker · Button · Section)
· [Key / login page](#key--login-page) · [Config save/load](#config-saveload) · [Full example](#full-example)

---

## Loading

```lua
local NEON = loadstring(game:HttpGet("https://raw.githubusercontent.com/KhairiFadhil/NEON/main/main.lua"))()
```

> The `main` branch is CDN-cached ~5 min. To force the newest right after an update, add a
> cache-buster: `...main/main.lua?v="..tick()`. Re-running always removes the previous menu
> (no stacking).

---

## Window

```lua
local Window = NEON:CreateWindow({
    Title      = "MODKIT",              -- header text (uppercased). "" for icon-only
    TitleSize  = 26,                    -- optional
    Icon       = "rbxassetid://123",    -- optional logo image, shown before the title
    IconSize   = 30,                    -- optional (default 30)
    IconCorner = 8,                     -- optional corner radius, or false for square

    SubTitle   = "Session Active",      -- substrip text
    Avatar     = "rbxassetid://123",    -- image for the substrip slot...
    AvatarText = "W",                   -- ...or a letter if no Avatar image (default "W")
    ShowAvatar = true,                  -- false hides the avatar slot entirely

    Footer      = "BUILD 1.0",          -- footer left text
    FooterRight = nil,                  -- optional footer right text (hidden by default)

    ToggleKey  = Enum.KeyCode.RightShift, -- show/hide the whole menu
    ConfigName = "myscript",            -- enable auto-save to NEON_myscript.json (optional)
    Minimized  = false,                 -- true = open collapsed into the bar (default false)
    Scale      = 1,                     -- initial UI zoom (fonts/spacing/controls scale together)
})
```

> On first appearance the panel slides down into place with an ease-out. Set `Minimized = true`
> to start collapsed; the hamburger toggles minimize/maximize afterwards.

### Window methods

| Method | Description |
|---|---|
| `Window:CreateTab({ Title = "..." })` | Add a tab, returns a Tab |
| `Window:Notify("text")` | Toast (bottom-right, auto-dismiss) |
| `Window:SetTitle(text)` | Change the header title |
| `Window:SetSubTitle(text)` | Change the substrip text |
| `Window:SetFooter(text)` | Change the footer **left** text |
| `Window:SetFooterRight(text)` | Set/update the footer **right** text (lazy — good for a live countdown) |
| `Window:SetIcon(rbxassetid)` | Change the logo image |
| `Window:SetAvatarImage(rbxassetid)` | Change the substrip image |
| `Window:SetAvatarVisible(bool)` | Show/hide the avatar slot live |
| `Window:SaveConfig([name])` | Save all values to a JSON file |
| `Window:LoadConfig([name])` | Load values from a JSON file |

Behaviour: **auto-fits the player's screen** — on mobile / small viewports the whole menu scales
down so it never overflows or gets cut off (re-fits on rotation; stops once you manually resize).
Drag by the navbar or the bottom handle · **the corner grip resizes responsively — it zooms the
whole menu (fonts, spacing, controls) via a UIScale** · minimize via the hamburger (accordion) ·
`ToggleKey` shows/hides · the list caps and scrolls when a tab overflows (short tabs shrink to
fit). `Scale` sets the max zoom (auto-fit only ever scales *down* from it).

---

## Tabs

```lua
local Tab = Window:CreateTab({ Title = "Main" })
```

Elements are added to a Tab. Every element shares these common config keys:

| Key | Meaning |
|---|---|
| `Title` | Label (also the default config key) |
| `Desc` | Small description line under the label |
| `Badge` | Chip: `"SIGNATURE"` / `"SPICY"` = filled, anything else = outline |
| `Feature` | Renders the label as a filled box (highlight) |
| `Default` | Starting value |
| `Callback` | `function(value)` fired on change |
| `Flag` | Config key override (defaults to `Title`) |

Most elements return `{ Set, Get }` — see each below.

Every row element (Toggle, ToggleGroup, Checkbox, Slider, Number, Input, Keybind, Segmented, Dropdown,
Colorpicker, Button) also gets:
```lua
el:SetVisible(false)   -- hide the whole row (the list closes the gap); true shows it again
el:SetDisabled(true)   -- greyed out, clicks do nothing (like a disabled HTML button); false re-enables
el:SetDisabled(true, "Money Merge is active")  -- same, with the reason written on the row
el:IsDisabled()        -- boolean
-- or at build time: Tab:Toggle{ ..., Visible = false, Disabled = true }
```

---

## Elements

### Toggle
```lua
local t = Tab:Toggle{ Title = "God Mode", Desc = "Invulnerable", Badge = "SIGNATURE",
                      Feature = true, Default = false, Callback = function(on) end }
t:Set(true)      -- boolean
print(t:Get())   -- boolean
```

### ToggleGroup / Group (expandable panel)
```lua
Tab:ToggleGroup{ Title = "Auto Farm", Default = false, Callback = function(on) end,
                 Settings = function(sub) sub:Dropdown{ ... }; sub:Slider{ ... } end }  -- a toggle + chevron
Tab:Group{ Title = "Bobber Spots", Desc = "Custom cast points",
           Settings = function(sub) sub:Input{ ... }; sub:Button{ ... } end }      -- chevron only, no switch
```
`sub` is an ordinary Tab whose page is the panel, so every element works inside it. The chevron opens and
closes the panel as an accordion. `Group` has nothing to Set/Get; it still gets SetVisible/SetDisabled.


`Tab:DropdownGroup{...}` is the same panel under a **Dropdown** row: every Dropdown option (`Options`, `Default`,
`Callback`, `Icons`, `Colors`) plus `Settings = function(sub) ... end`. Returns the dropdown's API.

### Checkbox
```lua
Tab:Checkbox{ Title = "Auto-Loot", Default = true, Callback = function(on) end }  -- :Set/:Get boolean
```

### Slider
```lua
local s = Tab:Slider{ Title = "WalkSpeed", Min = 16, Max = 500, Step = 1, Unit = "",
                      Default = 16, Callback = function(v) end }
s:Set(200); print(s:Get())   -- number
```

### Number (stepper)
```lua
local n = Tab:Number{ Title = "Hop Interval", Min = 0, Max = 240, Step = 5, Default = 10,
                      Suffix = "min",          -- fixed unit label after the value (optional)
                      Prefix = "$",            -- fixed label before the value (optional)
                      ZeroLabel = "Off",       -- shown instead of 0 (optional)
                      Callback = function(v) end }
n:Set(30); print(n:Get())   -- number
```
`−` / `+` step by `Step`; the value itself is typeable (click it, type, Enter). Typed input keeps digits only and is
clamped to Min/Max; anything unreadable puts the previous value back. The Suffix stays put while typing.

### Input (text box)
```lua
Tab:Input{ Title = "Name", Default = "", Placeholder = "type here",
           Callback = function(text) end }  -- :Set/:Get string (uppercased)
```

### Keybind
```lua
Tab:Keybind{ Title = "Fly Key", Default = "F", Callback = function(keycode) end }
-- :Get returns the key name string; :Set(name) sets it
```

### Dropdown
```lua
local d = Tab:Dropdown{ Title = "Weather", Options = {"CLEAR","RAIN","STORM"}, Default = "CLEAR",
              MaxHeight = 180,                 -- optional: menu scrolls past this height
              Disabled  = true,                -- preview stays visible but dimmed & can't be opened
              Tooltip   = "Unlock at level 10",-- shown on hover (great for explaining a disabled one)
              Callback  = function(opt) end }  -- :Set/:Get string. Popup scrolls when options overflow.
d:SetDisabled(false)   -- toggle the disabled state at runtime
d:SetOptions({"CLEAR","FOG"})  -- replace the list at runtime (e.g. live player names); the pick is kept
```

**Multi-select variant** — `Multi = true` turns options into checkboxes; the menu stays open and
you toggle each one. Preview shows the joined selection (≤2) or `"N SELECTED"` (or `Placeholder`
when empty). `Callback`/`Get`/`Set` use an **array of strings**:

```lua
local m = Tab:Dropdown{ Title = "Perks", Options = {"SPEED","JUMP","FLY","NOCLIP"},
              Multi = true, Default = {"SPEED"}, Placeholder = "None",
              Callback = function(list) end }   -- list = {"SPEED","FLY"}
m:Set({ "FLY", "NOCLIP" }); print(m:Get())      -- array in / array out
```

**Option icons** — `Icons` maps an option to an icon: a Lucide name, a `"rbxassetid://..."`, or a bare number.
Each row shows its icon left of a left-aligned label (after the checkbox in `Multi`), and a single-select
button shows the picked option's icon. Lucide icons are tinted with the theme; any other image (a game's item
art) keeps its own colours. Options without an entry still line up with the ones that have one.

```lua
Tab:Dropdown{ Title = "Bait", Options = {"WORMTEC","PRAWNTEC","SQUIDTEC"}, Default = "PRAWNTEC",
              Icons = { WORMTEC = "rbxassetid://111", PRAWNTEC = "rbxassetid://222", SQUIDTEC = 333 },
              Callback = function(opt) end }
```

**Option colours** — `Colors` maps an option to a `Color3` for its label (e.g. an item rarity). Rows use it, and a
single-select button uses it while that option is picked. Options without an entry keep the theme ink.

```lua
Tab:Dropdown{ Title = "Targets", Options = {"AK47","Glock"}, Multi = true,
              Colors = { AK47 = Color3.fromRGB(185, 90, 0), Glock = Color3.fromRGB(0, 95, 200) } }
```

### Segmented (button group)
```lua
Tab:Segmented{ Title = "Difficulty", Options = {"EASY","NORMAL","HARD"}, Default = "NORMAL",
               Callback = function(opt) end }  -- :Set/:Get string
```

### Colorpicker (preset swatches)
```lua
Tab:Colorpicker{ Title = "ESP Color", Default = "FF0000",
                 Swatches = {"A8D8EA","EAA8D8","C9A8EA","A8EAB6","EAD8A8"}, -- optional
                 Callback = function(c3) end }
-- :Get returns Color3, :Set(Color3) or :Set("RRGGBB")
```

### Button
```lua
Tab:Button{ Title = "Rejoin", Text = "EXECUTE", Badge = "SPICY", Feature = true,
            Callback = function() end }  -- fires + shows a toast
```

### Section (header/divider)
```lua
Tab:Section("Combat")   -- or Tab:Section({ Title = "Combat" })
Tab:Section({ Title = "Fishing", Icon = "fish" })   -- Icon (Lucide or asset id) replaces the dash
```

### Stats (tile row)
```lua
local s = Tab:Stats{ Items = {
    { Title = "Hand", Value = "$0", Desc = "Cash on hand", Icon = "rbxassetid://123" }, -- Icon optional
    { Title = "Time", Value = "0:00", Desc = "Session time", Icon = "clock" },
} }
s:Set(1, "$500"); s:SetAll({ "$500", "1:23" })
```
`Icon` sits left of the tile title: Lucide names are tinted with the theme, other images keep their colours.

---

## Key / login page

A standalone license-key screen (cyan brand panel + dark key form). Same look as the menu —
4px corners, soft drop shadow, no outline. Draggable, closeable, pops in / fades out. Show it
first; build your menu inside `OnSuccess`.

```lua
NEON:CreateKeyPage({
    Brand      = "MODKIT",                 -- logo letter + name (left panel)
    Title      = "KEY\nSYSTEM",            -- big Anton title (\n = line break)
    Subtitle   = "Authenticate your license to unlock the loader.",
    Heading    = "ENTER LICENSE KEY",      -- right-panel heading
    Note       = "Paste the key bound to your HWID below",
    Build      = "v2.4.1",                 -- version shown bottom-left

    HWID       = nil,                      -- auto (gethwid / RbxAnalyticsService) if omitted
    Step       = nil,                      -- right-panel step label; a string overrides it, false hides it
    Placeholder= nil,                      -- key-input placeholder (default "MODKIT-XXXX-XXXX-XXXX")
    ShowLogo   = true,                     -- false hides the brand logo square (keeps the name)
    ShowHWID   = true,                     -- false hides the "Copy HWID" button
    GetKeyUrl  = "https://discord.gg/x",   -- "Get a Key" opens this (copies as fallback)
    Discord    = "gg/modkit",              -- footer label; click opens the invite
    DiscordUrl = nil,                      -- override the Discord link (else https://discord.gg/<code>)

    Callback   = function(key)             -- validate the key; may block on an HttpGet
        return game:HttpGet("https://api.mykeys.com/check?k="..key) == "valid"
        -- or: return key == "DEMO"
    end,
    OnSuccess  = function()                -- runs once the key is accepted — build your menu here
        local Window = NEON:CreateWindow({ Title = "MODKIT" })
        -- ... build tabs ...
    end,
    OnClose    = function() end,           -- optional: user hit the ✕
})
```

Behaviour: type/paste a key → **Authenticate** (or press Enter) → ring spinner while `Callback`
runs → on success the page fades straight out into your menu (`OnSuccess`). Invalid keys shake
with a red error. Drag it by the **cyan panel**; close with the **✕** (top-right). Buttons:
**Paste** (reads clipboard), **Get a Key**, **Copy HWID**. Auto-fits small screens.
Returns `{ Gui, Destroy(), Unlock() }` (`Destroy` plays the fade-out; `Unlock` accepts
programmatically).

> Run the full login → menu flow: `login-demo.lua` in the repo (key: `DEMO`).

---

## Config save/load

Pass `ConfigName` when creating the window and every UI change auto-saves (debounced).
Load saved values back after building your tabs:

```lua
local Window = NEON:CreateWindow({ Title = "MODKIT", ConfigName = "myscript" })
-- ... create all tabs + elements ...
Window:LoadConfig()          -- restore on startup
-- Window:SaveConfig()       -- manual save (also happens automatically)
```

- Saved to `NEON_myscript.json` on the executor filesystem.
- Each element is keyed by its `Title` (or its `Flag`). Give elements unique titles, or set
  `Flag = "unique_key"` if two share a title.
- Colors are stored as hex, toggles as bool, sliders as number, etc.

---

## Full example

```lua
local NEON = loadstring(game:HttpGet("https://raw.githubusercontent.com/KhairiFadhil/NEON/main/main.lua"))()
local LP = game:GetService("Players").LocalPlayer

local Window = NEON:CreateWindow({
    Title = "MODKIT", SubTitle = "Session Active", Footer = "v1.0",
    ToggleKey = Enum.KeyCode.RightShift, ConfigName = "mymenu",
})

local Char = Window:CreateTab({ Title = "Character" })
Char:Section("Movement")
Char:Slider{ Title = "WalkSpeed", Min = 16, Max = 300, Default = 16,
    Callback = function(v) LP.Character.Humanoid.WalkSpeed = v end }
Char:Toggle{ Title = "Infinite Jump", Default = false,
    Callback = function(on) getgenv().InfJump = on end }

local Visual = Window:CreateTab({ Title = "Visual" })
Visual:Toggle{ Title = "ESP", Badge = "NEW", Default = false, Callback = function(on) end }
Visual:Colorpicker{ Title = "ESP Color", Default = "A8D8EA", Callback = function(c) end }

Window:LoadConfig()            -- restore saved settings
Window:Notify("Loaded!")
```
