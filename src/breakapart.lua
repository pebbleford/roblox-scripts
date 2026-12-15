-- Key System Gate
-- Key gate, resilient to a single host failing. raw.githubusercontent
-- often rate-limits or fails to fetch on executors, which silently
-- returned here and made the whole hub look dead; jsDelivr mirrors the
-- same repo through a CDN and is the fallback.
local SXKeySources = {
	"https://raw.githubusercontent.com/pebbleford/roblox-scripts/main/keysystem.lua?v=" .. tostring(tick()),
	"https://cdn.jsdelivr.net/gh/pebbleford/roblox-scripts@main/keysystem.lua",
}
local keySystem
for _, SXKeyURL in ipairs(SXKeySources) do
	local ok, res = pcall(function() return loadstring(game:HttpGet(SXKeyURL))() end)
	if ok and res then keySystem = res break end
end
if not keySystem or not keySystem.validate("breakapart") then return end

-- ================================================================
-- Pebbleford Hub - Break Apart Mech Battles
-- Dedicated hub for Slap Battles
-- v4.2
-- ================================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TeleportService = game:GetService("TeleportService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer
local Camera = workspace.CurrentCamera

local _spawn = (task and task.spawn) or spawn
local _wait = (task and task.wait) or wait

-- ===================== COLOR PALETTE (placeholder; terminal overrides below) =====================
local COLORS = {
	bg = Color3.fromRGB(20, 20, 20), bgSecondary = Color3.fromRGB(30, 30, 30), tabBg = Color3.fromRGB(45, 45, 45),
	accent = Color3.fromRGB(0, 255, 65), accentHover = Color3.fromRGB(93, 255, 143), accentDark = Color3.fromRGB(15, 61, 28),
	textPrimary = Color3.fromRGB(255, 255, 255), textSecondary = Color3.fromRGB(176, 176, 176), textDim = Color3.fromRGB(120, 120, 120),
	border = Color3.fromRGB(50, 50, 50), toggleOn = Color3.fromRGB(0, 255, 65), toggleOff = Color3.fromRGB(85, 85, 85),
	error = Color3.fromRGB(255, 68, 68), success = Color3.fromRGB(68, 255, 68),
}

-- ===================== STATE (bundled to stay under Lua 200 local limit) =====================
local S = {
	-- combat
	autoFarmEnabled = false, autoAttackEnabled = false, killAuraEnabled = false,
	farmRange = 400, attackDelay = 0.12, auraRange = 40, farmJump = true,
	autoGrab = true, autoEquip = false, autoRespawnEnabled = true, autoYankEnabled = false,
	lockTarget = false, autoDodge = false, dodgeRange = 22, autoWipe = false,
	-- movement
	speedEnabled = false, flyEnabled = false, noclipEnabled = false, infJumpEnabled = false,
	antiVoidEnabled = false, antiFlingEnabled = false,
	speedValue = 40, flySpeed = 90, jumpPowerValue = 60,
	-- mech (physics assembly) movement
	mechFlyEnabled = false, mechSpeedEnabled = false, mechJumpEnabled = false,
	mechFlySpeed = 140, mechSpeedValue = 140, mechJumpPower = 160,
	-- visuals / misc
	espEnabled = false, fullbrightEnabled = false, antiAfkEnabled = false, autoRespawnEnabled = false,
	selectedPlayer = nil,
}

local C = {
	autoFarmThread = nil, autoAttackThread = nil, killAuraThread = nil,
	autoEquipThread = nil, farmLastPos = nil, farmTarget = nil, autoYankConn = nil,
	autoDodgeConn = nil, autoWipeThread = nil,
	flyConn = nil, flyBV = nil, flyBG = nil, flyUpBtn = nil, flyDownBtn = nil,
	noclipConn = nil, infJumpConn = nil, speedConn = nil,
	mechFlyConn = nil, mechSpeedConn = nil, mechJumpConn = nil,
	mFlyUpBtn = nil, mFlyDownBtn = nil, myMech = nil, myMechAt = 0,
	antiVoidConn = nil, antiVoidSafe = nil, antiFlingConn = nil,
	espObjects = {}, espConn = nil, espAddedConn = nil,
	antiAfkConn = nil, respawnConn = nil,
	origFog = nil, origAmbient = nil, origBrightness = nil,
}

local logLines = {}
local MAX_LOG_LINES = 50

-- ===================== MOBILE DETECTION =====================
local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled and not UserInputService.MouseEnabled

-- ===================== SCREEN GUI =====================
pcall(function()
	local old = game:GetService("CoreGui"):FindFirstChild("SXBreakApart")
	if old then old:Destroy() end
end)
pcall(function()
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	local old = pg and pg:FindFirstChild("SXBreakApart")
	if old then old:Destroy() end
end)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "SXBreakApart"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 999
screenGui.IgnoreGuiInset = true
do
	local ok, hui = pcall(function() return gethui and gethui() end)
	if ok and hui then screenGui.Parent = hui end
end
if not screenGui.Parent then pcall(function() screenGui.Parent = game:GetService("CoreGui") end) end
if not screenGui.Parent then screenGui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

-- ===================== UTILITY FUNCTIONS =====================
local function addCorner(parent, radius)
	local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, radius or 6) c.Parent = parent return c
end

local function getChar() return LocalPlayer.Character end
local function getHum()
	local c = getChar()
	return c and c:FindFirstChildOfClass("Humanoid")
end
local function getRoot()
	local c = getChar()
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function findPlayer(name)
	if not name or name == "" then return nil end
	name = name:lower()
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer and (p.Name:lower():sub(1, #name) == name or p.DisplayName:lower():sub(1, #name) == name) then
			return p
		end
	end
	return nil
end

local function isAlive(player)
	local ch = player and player.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	return h and h.Health > 0
end

-- ===================== GUI SETUP (Terminal, hand-built) =====================
do
	local T = {
		bg = Color3.fromRGB(0,0,0), bgSecondary = Color3.fromRGB(5,12,6), tabBg = Color3.fromRGB(5,12,6),
		accent = Color3.fromRGB(0,255,65), accentHover = Color3.fromRGB(93,255,143), accentDark = Color3.fromRGB(15,61,28),
		textPrimary = Color3.fromRGB(191,255,205), textSecondary = Color3.fromRGB(63,191,95), textDim = Color3.fromRGB(31,122,52),
		border = Color3.fromRGB(15,61,28), toggleOn = Color3.fromRGB(20,81,42), toggleOff = Color3.fromRGB(11,42,18),
		error = Color3.fromRGB(255,85,85), success = Color3.fromRGB(0,255,65),
	}
	for k,v in pairs(T) do COLORS[k] = v end
end

local tabFrames = {}
do
local _uiOrd = 0
local function _nextOrd() _uiOrd = _uiOrd + 1 return _uiOrd end

local tabNames = {"Combat", "Movement", "Visuals", "Player", "Misc"}
uiState = uiState or {activeTab = tabNames[1]}

local _TUIS = UserInputService
local _mobile = _TUIS.TouchEnabled and not _TUIS.KeyboardEnabled
local _vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
local _W = _mobile and math.floor(math.min(_vp.X * 0.95, 540)) or 540
local _H = _mobile and math.floor(math.min(_vp.Y * 0.82, 620)) or 430

local mainWindow = Instance.new("Frame")
mainWindow.Name = "MainWindow"
mainWindow.Size = UDim2.new(0, _W, 0, _H)
mainWindow.Position = UDim2.new(0.5, -_W/2, 0.5, -_H/2)
mainWindow.BackgroundColor3 = COLORS.bg
mainWindow.BorderSizePixel = 0
mainWindow.Active = true
mainWindow.Parent = screenGui
do local st = Instance.new("UIStroke") st.Color = COLORS.border st.Thickness = 1 st.Parent = mainWindow end

local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 40)
titleBar.BackgroundColor3 = COLORS.bgSecondary
titleBar.BorderSizePixel = 0
titleBar.Parent = mainWindow

local titleAccent = Instance.new("Frame")
titleAccent.Size = UDim2.new(1, 0, 0, 2)
titleAccent.Position = UDim2.new(0, 0, 1, 0)
titleAccent.BackgroundColor3 = COLORS.accent
titleAccent.BorderSizePixel = 0
titleAccent.ZIndex = 3
titleAccent.Parent = titleBar

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -160, 1, 0)
titleLabel.Position = UDim2.new(0, 14, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "BREAK APART v2.2"
titleLabel.TextColor3 = COLORS.textPrimary
titleLabel.Font = Enum.Font.Code
titleLabel.TextSize = 15
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = titleBar

local keyBadge = Instance.new("TextLabel")
keyBadge.Size = UDim2.new(0, 60, 0, 22)
keyBadge.Position = UDim2.new(1, -132, 0.5, -11)
keyBadge.BackgroundTransparency = 1
keyBadge.Text = "KEY OK"
keyBadge.TextColor3 = COLORS.textDim
keyBadge.Font = Enum.Font.Code
keyBadge.TextSize = 11
keyBadge.Parent = titleBar

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Size = UDim2.new(0, 28, 0, 28)
minimizeBtn.Position = UDim2.new(1, -64, 0.5, -14)
minimizeBtn.BackgroundColor3 = COLORS.accentDark
minimizeBtn.Text = "-"
minimizeBtn.TextColor3 = COLORS.textPrimary
minimizeBtn.Font = Enum.Font.Code
minimizeBtn.TextSize = 16
minimizeBtn.BorderSizePixel = 0
minimizeBtn.Parent = titleBar

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 28, 0, 28)
closeBtn.Position = UDim2.new(1, -32, 0.5, -14)
closeBtn.BackgroundColor3 = COLORS.accent
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(0,0,0)
closeBtn.Font = Enum.Font.Code
closeBtn.TextSize = 13
closeBtn.BorderSizePixel = 0
closeBtn.Parent = titleBar

do
	local dragging, ds, sp = false, nil, nil
	titleBar.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true ds = i.Position sp = mainWindow.Position
		end
	end)
	_TUIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - ds
			mainWindow.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
		end
	end)
	_TUIS.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
	end)
end

local tabButtons = {}
local _tabN = #tabNames
local _perRow = _mobile and 3 or math.min(_tabN, 5)
if _tabN < _perRow then _perRow = _tabN end
local _cellW = math.floor(_W / _perRow)
local _cellH = _mobile and 34 or 28
local _rows = math.ceil(_tabN / _perRow)
local _tabBarH = _rows * _cellH
local _contentTop = 42 + _tabBarH + 2

local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, 0, 0, _tabBarH)
tabBar.Position = UDim2.new(0, 0, 0, 42)
tabBar.BackgroundColor3 = COLORS.bgSecondary
tabBar.BorderSizePixel = 0
tabBar.Parent = mainWindow
do local dv = Instance.new("Frame") dv.Size = UDim2.new(1,0,0,1) dv.Position = UDim2.new(0,0,1,-1) dv.BackgroundColor3 = COLORS.border dv.BorderSizePixel = 0 dv.ZIndex = 2 dv.Parent = tabBar end
do local g = Instance.new("UIGridLayout") g.CellSize = UDim2.new(0, _cellW, 0, _cellH) g.CellPadding = UDim2.new(0,0,0,0) g.SortOrder = Enum.SortOrder.LayoutOrder g.FillDirectionMaxCells = _perRow g.Parent = tabBar end

for i, tabName in ipairs(tabNames) do
	local content = Instance.new("ScrollingFrame")
	content.Size = UDim2.new(1, -8, 1, -(_contentTop + 4))
	content.Position = UDim2.new(0, 4, 0, _contentTop)
	content.BackgroundTransparency = 1
	content.BorderSizePixel = 0
	content.ScrollBarThickness = _mobile and 5 or 3
	content.ScrollBarImageColor3 = COLORS.accent
	content.CanvasSize = UDim2.new(0,0,0,0)
	content.AutomaticCanvasSize = Enum.AutomaticSize.Y
	content.Visible = (i == 1)
	content.Parent = mainWindow
	local lay = Instance.new("UIListLayout") lay.SortOrder = Enum.SortOrder.LayoutOrder lay.Padding = UDim.new(0, _mobile and 6 or 4) lay.Parent = content
	local pd = Instance.new("UIPadding") pd.PaddingLeft = UDim.new(0,4) pd.PaddingRight = UDim.new(0,4) pd.PaddingTop = UDim.new(0,4) pd.Parent = content
	tabFrames[tabName] = content

	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0, _cellW, 0, _cellH)
	b.BackgroundColor3 = COLORS.accentDark
	b.BackgroundTransparency = (i == 1) and 0 or 1
	b.Text = string.upper(tabName)
	b.TextColor3 = (i == 1) and COLORS.accent or COLORS.textSecondary
	b.Font = Enum.Font.Code
	b.TextSize = _mobile and 11 or 10
	b.AutoButtonColor = false
	b.LayoutOrder = i
	b.ZIndex = 3
	b.Parent = tabBar
	do local sep = Instance.new("Frame") sep.Size = UDim2.new(0,1,1,0) sep.Position = UDim2.new(1,-1,0,0) sep.BackgroundColor3 = COLORS.bg sep.BorderSizePixel = 0 sep.ZIndex = 4 sep.Parent = b end
	tabButtons[tabName] = b
end

local function switchTab(name)
	uiState.activeTab = name
	for n, f in pairs(tabFrames) do f.Visible = (n == name) end
	for n, b in pairs(tabButtons) do
		if n == name then b.BackgroundTransparency = 0 b.TextColor3 = COLORS.accent
		else b.BackgroundTransparency = 1 b.TextColor3 = COLORS.textSecondary end
	end
end
for name, b in pairs(tabButtons) do b.MouseButton1Click:Connect(function() switchTab(name) end) end

local reopenBtn = Instance.new("TextButton")
reopenBtn.Size = UDim2.new(0, 46, 0, 46)
reopenBtn.Position = UDim2.new(0, 12, 0.5, -23)
reopenBtn.BackgroundColor3 = COLORS.accent
reopenBtn.Text = "PB"
reopenBtn.TextColor3 = Color3.fromRGB(0,0,0)
reopenBtn.Font = Enum.Font.Code
reopenBtn.TextSize = 14
reopenBtn.BorderSizePixel = 0
reopenBtn.Visible = false
reopenBtn.Parent = screenGui
local function _hide() mainWindow.Visible = false reopenBtn.Visible = true end
minimizeBtn.MouseButton1Click:Connect(_hide)
closeBtn.MouseButton1Click:Connect(_hide)
reopenBtn.MouseButton1Click:Connect(function() mainWindow.Visible = true reopenBtn.Visible = false end)
C.menuKeyConn = _TUIS.InputBegan:Connect(function(i, gp)
	if gp then return end
	if i.KeyCode == Enum.KeyCode.RightShift then
		mainWindow.Visible = not mainWindow.Visible
		reopenBtn.Visible = not mainWindow.Visible
	end
end)

-- ===================== UI COMPONENT BUILDERS (Terminal) =====================
local function createSectionLabel(parent, text)
	if not parent then return end
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, 0, 0, 22)
	l.BackgroundTransparency = 1
	l.Text = string.upper(tostring(text))
	l.TextColor3 = COLORS.accentHover
	l.Font = Enum.Font.Code
	l.TextSize = 12
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.LayoutOrder = _nextOrd()
	l.Parent = parent
	return l
end

local function createInfoLabel(parent, text)
	if not parent then return end
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, 0, 0, 18)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.BackgroundTransparency = 1
	l.Text = tostring(text)
	l.TextColor3 = COLORS.textDim
	l.Font = Enum.Font.Code
	l.TextSize = 11
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.LayoutOrder = _nextOrd()
	l.Parent = parent
	return l
end

local function createDynamicLabel(parent, text)
	if not parent then return setmetatable({}, {__newindex = function() end}) end
	local l = createInfoLabel(parent, text or "")
	l.TextColor3 = COLORS.textSecondary
	return setmetatable({}, {
		__newindex = function(_, k, v)
			if k == "Text" then pcall(function() l.Text = tostring(v) end)
			elseif k == "TextColor3" then pcall(function() l.TextColor3 = v end) end
		end,
		__index = function() return nil end,
	})
end

local function createToggle(parent, text, callback)
	if not parent then return end
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, _mobile and 44 or 36)
	row.BackgroundColor3 = COLORS.tabBg
	row.BorderSizePixel = 0
	row.LayoutOrder = _nextOrd()
	row.Parent = parent
	do local st = Instance.new("UIStroke") st.Color = COLORS.accentDark st.Thickness = 1 st.Parent = row end
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -66, 1, 0)
	lbl.Position = UDim2.new(0, 10, 0, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = tostring(text)
	lbl.TextColor3 = COLORS.textPrimary
	lbl.Font = Enum.Font.Code
	lbl.TextSize = _mobile and 15 or 13
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = row
	local pill = Instance.new("TextLabel")
	pill.Size = UDim2.new(0, 50, 0, 22)
	pill.Position = UDim2.new(1, -56, 0.5, -11)
	pill.BackgroundColor3 = COLORS.toggleOff
	pill.BorderSizePixel = 0
	pill.Text = "OFF"
	pill.TextColor3 = COLORS.accent
	pill.Font = Enum.Font.Code
	pill.TextSize = 12
	pill.Parent = row
	local isOn = false
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 1, 0)
	btn.BackgroundTransparency = 1
	btn.Text = ""
	btn.Parent = row
	local function set(on)
		isOn = on
		pill.Text = on and "ON" or "OFF"
		pill.BackgroundColor3 = on and COLORS.toggleOn or COLORS.toggleOff
	end
	btn.MouseButton1Click:Connect(function() set(not isOn) if callback then pcall(callback, isOn) end end)
	return {setVisualState = set, isOn = function() return isOn end}
end

local function createActionButton(parent, text, callback)
	if not parent then return end
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, _mobile and 40 or 32)
	b.BackgroundColor3 = COLORS.tabBg
	b.Text = string.upper(tostring(text))
	b.TextColor3 = COLORS.accent
	b.Font = Enum.Font.Code
	b.TextSize = 12
	b.AutoButtonColor = false
	b.BorderSizePixel = 0
	b.LayoutOrder = _nextOrd()
	b.Parent = parent
	do local st = Instance.new("UIStroke") st.Color = COLORS.accentDark st.Thickness = 1 st.Parent = b end
	b.MouseEnter:Connect(function() b.BackgroundColor3 = COLORS.accentDark end)
	b.MouseLeave:Connect(function() b.BackgroundColor3 = COLORS.tabBg end)
	b.MouseButton1Click:Connect(function() if callback then pcall(callback) end end)
	return b
end

local function createSlider(parent, text, min, max, default, callback)
	if not parent then return end
	local c = Instance.new("Frame")
	c.Size = UDim2.new(1, 0, 0, _mobile and 54 or 46)
	c.BackgroundColor3 = COLORS.tabBg
	c.BorderSizePixel = 0
	c.LayoutOrder = _nextOrd()
	c.Parent = parent
	do local st = Instance.new("UIStroke") st.Color = COLORS.accentDark st.Thickness = 1 st.Parent = c end
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -80, 0, 20)
	lbl.Position = UDim2.new(0, 10, 0, 3)
	lbl.BackgroundTransparency = 1
	lbl.Text = tostring(text)
	lbl.TextColor3 = COLORS.textSecondary
	lbl.Font = Enum.Font.Code
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = c
	local val = Instance.new("TextLabel")
	val.Size = UDim2.new(0, 70, 0, 20)
	val.Position = UDim2.new(1, -75, 0, 3)
	val.BackgroundTransparency = 1
	val.Text = tostring(default)
	val.TextColor3 = COLORS.accentHover
	val.Font = Enum.Font.Code
	val.TextSize = 12
	val.TextXAlignment = Enum.TextXAlignment.Right
	val.Parent = c
	local bg = Instance.new("Frame")
	bg.Size = UDim2.new(1, -20, 0, 6)
	bg.Position = UDim2.new(0, 10, 0, 30)
	bg.BackgroundColor3 = COLORS.bgSecondary
	bg.BorderSizePixel = 0
	bg.Parent = c
	local fill = Instance.new("Frame")
	fill.Size = UDim2.new((default-min)/(max-min), 0, 1, 0)
	fill.BackgroundColor3 = COLORS.accent
	fill.BorderSizePixel = 0
	fill.Parent = bg
	local drag = false
	local function upd(x)
		local p = math.clamp((x - bg.AbsolutePosition.X)/bg.AbsoluteSize.X, 0, 1)
		fill.Size = UDim2.new(p, 0, 1, 0)
		local v = math.floor(min + p*(max-min))
		val.Text = tostring(v)
		if callback then pcall(callback, v) end
	end
	bg.InputBegan:Connect(function(i) if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then drag = true upd(i.Position.X) end end)
	bg.InputEnded:Connect(function(i) if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then drag = false end end)
	_TUIS.InputChanged:Connect(function(i) if drag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then upd(i.Position.X) end end)
	return c
end

local function createDropdown(parent, text, options, default, callback)
	if not parent then return end
	local wrap = {}
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 32)
	b.BackgroundColor3 = COLORS.tabBg
	b.Text = tostring(text) .. ": " .. tostring(default)
	b.TextColor3 = COLORS.accent
	b.Font = Enum.Font.Code
	b.TextSize = 12
	b.AutoButtonColor = false
	b.BorderSizePixel = 0
	b.LayoutOrder = _nextOrd()
	b.Parent = parent
	do local st = Instance.new("UIStroke") st.Color = COLORS.accentDark st.Thickness = 1 st.Parent = b end
	local list = Instance.new("Frame")
	list.Size = UDim2.new(1, 0, 0, 0)
	list.AutomaticSize = Enum.AutomaticSize.Y
	list.BackgroundColor3 = COLORS.bgSecondary
	list.BorderSizePixel = 0
	list.Visible = false
	list.LayoutOrder = _nextOrd()
	list.Parent = parent
	local ll = Instance.new("UIListLayout") ll.Parent = list
	local function rebuild(opts)
		for _, ch in ipairs(list:GetChildren()) do if ch:IsA("TextButton") then ch:Destroy() end end
		for _, opt in ipairs(opts) do
			local o = Instance.new("TextButton")
			o.Size = UDim2.new(1, 0, 0, 26)
			o.BackgroundColor3 = COLORS.bgSecondary
			o.Text = tostring(opt)
			o.TextColor3 = COLORS.textSecondary
			o.Font = Enum.Font.Code
			o.TextSize = 11
			o.BorderSizePixel = 0
			o.Parent = list
			o.MouseButton1Click:Connect(function()
				b.Text = tostring(text) .. ": " .. tostring(opt)
				list.Visible = false
				if callback then pcall(callback, opt) end
			end)
		end
	end
	rebuild(options or {})
	b.MouseButton1Click:Connect(function() list.Visible = not list.Visible end)
	function wrap:SetValues(opts) rebuild(opts) end
	return wrap
end

local function createInput(parent, placeholder, callback)
	if not parent then return end
	local box = Instance.new("TextBox")
	box.Size = UDim2.new(1, 0, 0, 32)
	box.BackgroundColor3 = COLORS.tabBg
	box.Text = ""
	box.PlaceholderText = placeholder or ""
	box.PlaceholderColor3 = COLORS.textDim
	box.TextColor3 = COLORS.textPrimary
	box.Font = Enum.Font.Code
	box.TextSize = 12
	box.ClearTextOnFocus = false
	box.BorderSizePixel = 0
	box.LayoutOrder = _nextOrd()
	box.Parent = parent
	do local st = Instance.new("UIStroke") st.Color = COLORS.accentDark st.Thickness = 1 st.Parent = box end
	local pd = Instance.new("UIPadding") pd.PaddingLeft = UDim.new(0,8) pd.Parent = box
	box.FocusLost:Connect(function() if callback then pcall(callback, box.Text) end end)
	return box
end

local function createSpacer(parent)
	if not parent then return end
	local s = Instance.new("Frame")
	s.Size = UDim2.new(1, 0, 0, 4)
	s.BackgroundTransparency = 1
	s.LayoutOrder = _nextOrd()
	s.Parent = parent
end

-- Expose builders to the feature code outside this scope.
UI = {
	section = createSectionLabel, info = createInfoLabel, dyn = createDynamicLabel,
	toggle = createToggle, button = createActionButton, slider = createSlider,
	dropdown = createDropdown, input = createInput, spacer = createSpacer,
}
end -- end terminal adapter scope

local function notify(title, msg)
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", {Title = title, Text = msg, Duration = 3})
	end)
	print("[SX SLAP] " .. tostring(title) .. ": " .. tostring(msg))
end

-- ================================================================
-- FEATURES
-- ================================================================
local F = {}

-- Break Apart combat: LMB punches the right arm, RMB the left. Alternating both
-- keeps both fists landing on the enemy canopy (the fastest way to crack it).
-- Holding LMB after the glass breaks grabs the pilot = instant kill.
local VIM = game:GetService("VirtualInputManager")
local function _clickLeft()
	local ok = false
	pcall(function() if mouse1click then mouse1click() ok = true end end)
	pcall(function() if (not ok) and mouse1press and mouse1release then mouse1press() mouse1release() ok = true end end)
	if not ok then pcall(function() VIM:SendMouseButtonEvent(0,0,0,true,game,0) VIM:SendMouseButtonEvent(0,0,0,false,game,0) end) end
end
local function _clickRight()
	local ok = false
	pcall(function() if mouse2click then mouse2click() ok = true end end)
	pcall(function() if (not ok) and mouse2press and mouse2release then mouse2press() mouse2release() ok = true end end)
	if not ok then pcall(function() VIM:SendMouseButtonEvent(0,0,1,true,game,0) VIM:SendMouseButtonEvent(0,0,1,false,game,0) end) end
end
-- Alternate the two arms for double punch rate.
local _altArm = false
local function doAttack()
	_altArm = not _altArm
	if _altArm then _clickLeft() else _clickRight() end
	pcall(function()
		local c = getChar()
		if c then for _, t in ipairs(c:GetChildren()) do if t:IsA("Tool") then t:Activate() end end end
	end)
	return true
end
-- Hold + mash LMB to reach in and grab the exposed pilot.
local function doGrab()
	pcall(function()
		if mouse1press then
			mouse1press()
			for _ = 1, 6 do _clickLeft() task.wait(0.05) end
			if mouse1release then mouse1release() end
		else
			VIM:SendMouseButtonEvent(0,0,0,true,game,0)
			task.wait(0.3)
			VIM:SendMouseButtonEvent(0,0,0,false,game,0)
		end
	end)
end
-- Press a keyboard key (dash=Space, guard=Shift, pickup=E, wipe=Q, respawn).
local function pressKey(kc)
	pcall(function()
		if keypress and keyrelease then keypress(kc.Value) task.wait(0.03) keyrelease(kc.Value)
		else VIM:SendKeyEvent(true, kc, false, game) task.wait(0.03) VIM:SendKeyEvent(false, kc, false, game) end
	end)
end

-- ---------- MECHACTION (the real combat protocol, from the spy dump) ----------
-- Punch:  pose,<arm>,punch  ->  swing,<arm>,<type>  ->  punch,<arm>,<part>,<pos>,<type>
-- Grab:   pose,<arm>,reach  ->  grab,<arm>,<part>,<pos>  ->  yank,<arm>  ->  release,<arm>
-- The CLIENT reports the hit part, so we can punch any enemy mech part at range.
local function mechAction()
	local m = ReplicatedStorage:FindFirstChild("Mech")
	local r = m and m:FindFirstChild("Remotes")
	return r and r:FindFirstChild("MechAction")
end
local function fireAction(...)
	local ma = mechAction()
	if not ma then return end
	local args = table.pack(...)
	pcall(function() ma:FireServer(table.unpack(args, 1, args.n)) end)
end
local SWING_TYPES = { "straight", "hook", "uppercut", "hammer" }

-- Enemy mech parts live near the enemy's pilot avatar (the pilot sits in the
-- cabin). Cache candidate parts (not in any player's character) per enemy so we
-- aren't scanning the whole world every punch.
local _mechCache, _mechCacheAt = {}, 0
local function enemyMechPart(enemyHRP)
	if tick() - _mechCacheAt > 2 then
		_mechCache, _mechCacheAt = {}, tick()
		local charSet = {}
		for _, p in ipairs(Players:GetPlayers()) do if p.Character then charSet[p.Character] = true end end
		for _, o in ipairs(workspace:GetDescendants()) do
			if (o:IsA("MeshPart") or o:IsA("BasePart")) then
				local ok = true
				local a = o:FindFirstAncestorOfClass("Model")
				while a do if charSet[a] then ok = false break end a = a:FindFirstAncestorOfClass("Model") end
				if ok then table.insert(_mechCache, o) end
			end
		end
	end
	-- nearest cached part to the pilot, preferring a cabin/glass part
	local best, bestD, bestCabin, bestCabinD
	for _, o in ipairs(_mechCache) do
		if o.Parent then
			local d = (o.Position - enemyHRP.Position).Magnitude
			if d <= 18 then
				if not bestD or d < bestD then best, bestD = o, d end
				local n = o.Name:lower()
				if (n:find("cabin",1,true) or n:find("glass",1,true) or n:find("canopy",1,true) or n:find("cockpit",1,true))
					and (not bestCabinD or d < bestCabinD) then bestCabin, bestCabinD = o, d end
			end
		end
	end
	return bestCabin or best
end

-- One full attack (+ optional grab/yank) on a target part.
local _attArm = "R"
local function mechAttack(part, doGrabYank)
	if not part or not part.Parent then return end
	_attArm = (_attArm == "R") and "L" or "R"
	local arm = _attArm
	local st = SWING_TYPES[math.random(1, #SWING_TYPES)]
	fireAction("pose", arm, "punch")
	fireAction("swing", arm, st)
	fireAction("punch", arm, part, part.Position, st)
	if doGrabYank then
		fireAction("pose", arm, "reach")
		fireAction("grab", arm, part, part.Position)
		fireAction("yank", arm)
		fireAction("release", arm)
	end
end

-- ---------- SPEED ----------
F.startSpeed = function()
	C.speedConn = RunService.Heartbeat:Connect(function()
		pcall(function() local h = getHum() if h then h.WalkSpeed = S.speedValue end end)
	end)
end
F.stopSpeed = function()
	if C.speedConn then C.speedConn:Disconnect() C.speedConn = nil end
	pcall(function() local h = getHum() if h then h.WalkSpeed = 16 end end)
end

-- ---------- FLY (WASD + mobile, ignores chat typing) ----------
F.startFly = function()
	local root, hum = getRoot(), getHum()
	if not root then return end
	if hum then hum.PlatformStand = true end
	C.flyBV = Instance.new("BodyVelocity")
	C.flyBV.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
	C.flyBV.Velocity = Vector3.zero
	C.flyBV.Parent = root
	C.flyBG = Instance.new("BodyGyro")
	C.flyBG.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
	C.flyBG.P = 9000
	C.flyBG.CFrame = root.CFrame
	C.flyBG.Parent = root
	if isMobile then
		local function mk(txt, yoff)
			local b = Instance.new("TextButton")
			b.Size = UDim2.new(0, 60, 0, 60)
			b.Position = UDim2.new(1, -80, 1, yoff)
			b.BackgroundColor3 = COLORS.bgSecondary
			b.BackgroundTransparency = 0.2
			b.Text = txt
			b.TextColor3 = COLORS.accent
			b.Font = Enum.Font.Code
			b.TextSize = 13
			b.Parent = screenGui
			addCorner(b, 8)
			return b
		end
		C.flyUpBtn = mk("UP", -180)
		C.flyDownBtn = mk("DOWN", -110)
		C.flyUpBtn.MouseButton1Down:Connect(function() S._flyUp = true end)
		C.flyUpBtn.MouseButton1Up:Connect(function() S._flyUp = false end)
		C.flyDownBtn.MouseButton1Down:Connect(function() S._flyDown = true end)
		C.flyDownBtn.MouseButton1Up:Connect(function() S._flyDown = false end)
	end
	C.flyConn = RunService.Heartbeat:Connect(function()
		if not C.flyBV or not C.flyBV.Parent then return end
		local cam = workspace.CurrentCamera
		local dir = Vector3.zero
		local typing = UserInputService:GetFocusedTextBox() ~= nil
		if not typing then
			if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0,1,0) end
			if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then dir = dir - Vector3.new(0,1,0) end
		end
		if isMobile then
			local h = getHum()
			local mv = h and h.MoveDirection or Vector3.zero
			if mv.Magnitude > 0.1 then dir = dir + cam.CFrame.LookVector * (-mv.Z) + cam.CFrame.RightVector * mv.X end
			if S._flyUp then dir = dir + Vector3.new(0,1,0) end
			if S._flyDown then dir = dir - Vector3.new(0,1,0) end
		end
		if dir.Magnitude > 0 then dir = dir.Unit end
		C.flyBV.Velocity = dir * S.flySpeed
		C.flyBG.CFrame = cam.CFrame
	end)
end
F.stopFly = function()
	if C.flyConn then C.flyConn:Disconnect() C.flyConn = nil end
	if C.flyBV then pcall(function() C.flyBV:Destroy() end) C.flyBV = nil end
	if C.flyBG then pcall(function() C.flyBG:Destroy() end) C.flyBG = nil end
	if C.flyUpBtn then pcall(function() C.flyUpBtn:Destroy() end) C.flyUpBtn = nil end
	if C.flyDownBtn then pcall(function() C.flyDownBtn:Destroy() end) C.flyDownBtn = nil end
	pcall(function()
		local hum = getHum() local root = getRoot()
		if hum then hum.PlatformStand = false end
		if root then root.AssemblyLinearVelocity = Vector3.zero end
	end)
end

-- ---------- NOCLIP ----------
F.startNoclip = function()
	C.noclipConn = RunService.Stepped:Connect(function()
		pcall(function()
			local c = getChar()
			if c then for _, p in ipairs(c:GetDescendants()) do if p:IsA("BasePart") and p.CanCollide then p.CanCollide = false end end end
		end)
	end)
end
F.stopNoclip = function() if C.noclipConn then C.noclipConn:Disconnect() C.noclipConn = nil end end

-- ---------- MECH MOVEMENT (acts on the physics mech, not the pilot avatar) ----------
-- The pilot sits in the mech, so the two share one physics assembly. Because the
-- client network-owns its own mech (same reason MechAction hits register), writing
-- its AssemblyLinearVelocity client-side replicates to the server. We drive THAT,
-- not the avatar's HumanoidRootPart - moving the avatar does nothing to the mech.
local function findMyMech()
	if C.myMech and C.myMech.Parent and (tick() - C.myMechAt) < 1 then return C.myMech end
	local root = getRoot()
	if not root then C.myMech = nil return nil end
	-- 1) the pilot's assembly root is usually a mech part (avatar welded into mech)
	local arp = root.AssemblyRootPart
	if arp and arp ~= root and not arp:IsDescendantOf(getChar()) then
		C.myMech, C.myMechAt = arp, tick() return arp
	end
	-- 2) fall back to the biggest cluster of non-character parts around the pilot
	local charSet = {}
	for _, p in ipairs(Players:GetPlayers()) do if p.Character then charSet[p.Character] = true end end
	local groups = {}
	for _, o in ipairs(workspace:GetDescendants()) do
		if o:IsA("BasePart") and (o.Position - root.Position).Magnitude <= 30 then
			local inChar = false
			local a = o:FindFirstAncestorOfClass("Model")
			while a do if charSet[a] then inChar = true break end a = a:FindFirstAncestorOfClass("Model") end
			if not inChar then local ar = o.AssemblyRootPart or o groups[ar] = (groups[ar] or 0) + 1 end
		end
	end
	local best, bestN
	for ar, n in pairs(groups) do if not bestN or n > bestN then best, bestN = ar, n end end
	-- need a real assembly (several welded parts), not a stray prop
	if best and bestN and bestN >= 4 then C.myMech, C.myMechAt = best, tick() return best end
	C.myMech = nil
	return nil
end
-- shared mobile up/down buttons for mech fly
local function mkMechFlyButtons()
	if not isMobile or C.mFlyUpBtn then return end
	local function mk(txt, yoff)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, 60, 0, 60)
		b.Position = UDim2.new(1, -80, 1, yoff)
		b.BackgroundColor3 = COLORS.bgSecondary
		b.BackgroundTransparency = 0.2
		b.Text = txt b.TextColor3 = COLORS.accent
		b.Font = Enum.Font.Code b.TextSize = 13
		b.Parent = screenGui addCorner(b, 8)
		return b
	end
	C.mFlyUpBtn = mk("UP", -250)
	C.mFlyDownBtn = mk("DOWN", -320)
	C.mFlyUpBtn.MouseButton1Down:Connect(function() S._mFlyUp = true end)
	C.mFlyUpBtn.MouseButton1Up:Connect(function() S._mFlyUp = false end)
	C.mFlyDownBtn.MouseButton1Down:Connect(function() S._mFlyDown = true end)
	C.mFlyDownBtn.MouseButton1Up:Connect(function() S._mFlyDown = false end)
end

F.startMechFly = function()
	mkMechFlyButtons()
	C.mechFlyConn = RunService.Heartbeat:Connect(function()
		pcall(function()
			if not inArena() then return end
			local mech = findMyMech()
			if not mech then return end
			local cam = workspace.CurrentCamera
			local dir = Vector3.zero
			local typing = UserInputService:GetFocusedTextBox() ~= nil
			if not typing then
				if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
				if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then dir = dir - Vector3.new(0, 1, 0) end
			end
			if isMobile then
				local h = getHum()
				local mv = h and h.MoveDirection or Vector3.zero
				if mv.Magnitude > 0.1 then dir = dir + cam.CFrame.LookVector * (-mv.Z) + cam.CFrame.RightVector * mv.X end
				if S._mFlyUp then dir = dir + Vector3.new(0, 1, 0) end
				if S._mFlyDown then dir = dir - Vector3.new(0, 1, 0) end
			end
			if dir.Magnitude > 0 then dir = dir.Unit end
			mech.AssemblyLinearVelocity = dir * S.mechFlySpeed
		end)
	end)
end
F.stopMechFly = function()
	if C.mechFlyConn then C.mechFlyConn:Disconnect() C.mechFlyConn = nil end
	if C.mFlyUpBtn then pcall(function() C.mFlyUpBtn:Destroy() end) C.mFlyUpBtn = nil end
	if C.mFlyDownBtn then pcall(function() C.mFlyDownBtn:Destroy() end) C.mFlyDownBtn = nil end
	pcall(function() local m = findMyMech() if m then m.AssemblyLinearVelocity = Vector3.zero end end)
end

-- Boost the mech's drive speed: when it's already moving (player is driving),
-- scale the horizontal velocity up to the target. Vertical is left alone so
-- gravity, jumps and dashes still behave.
F.startMechSpeed = function()
	C.mechSpeedConn = RunService.Heartbeat:Connect(function()
		pcall(function()
			if not inArena() or S.mechFlyEnabled then return end
			local mech = findMyMech()
			if not mech then return end
			local v = mech.AssemblyLinearVelocity
			local flat = Vector3.new(v.X, 0, v.Z)
			if flat.Magnitude > 3 then
				local nv = flat.Unit * math.max(flat.Magnitude, S.mechSpeedValue)
				mech.AssemblyLinearVelocity = Vector3.new(nv.X, v.Y, nv.Z)
			end
		end)
	end)
end
F.stopMechSpeed = function()
	if C.mechSpeedConn then C.mechSpeedConn:Disconnect() C.mechSpeedConn = nil end
end

-- Super jump / launch: on a jump request, slam a big upward velocity into the mech.
F.startMechJump = function()
	C.mechJumpConn = UserInputService.JumpRequest:Connect(function()
		pcall(function()
			if not inArena() or S.mechFlyEnabled then return end
			local mech = findMyMech()
			if not mech then return end
			local v = mech.AssemblyLinearVelocity
			mech.AssemblyLinearVelocity = Vector3.new(v.X, S.mechJumpPower, v.Z)
		end)
	end)
end
F.stopMechJump = function()
	if C.mechJumpConn then C.mechJumpConn:Disconnect() C.mechJumpConn = nil end
end

-- ---------- INFINITE JUMP ----------
F.startInfJump = function()
	C.infJumpConn = UserInputService.JumpRequest:Connect(function()
		pcall(function() local h = getHum() if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end end)
	end)
end
F.stopInfJump = function() if C.infJumpConn then C.infJumpConn:Disconnect() C.infJumpConn = nil end end

-- ---------- ANTI-VOID ----------
F.startAntiVoid = function()
	C.antiVoidConn = RunService.Heartbeat:Connect(function()
		pcall(function()
			local h = getHum() local root = getRoot()
			if not h or not root then return end
			if h.FloorMaterial ~= Enum.Material.Air then C.antiVoidSafe = root.Position
			elseif root.Position.Y < -40 or (C.antiVoidSafe and root.Position.Y < C.antiVoidSafe.Y - 120) then
				if C.antiVoidSafe then root.CFrame = CFrame.new(C.antiVoidSafe + Vector3.new(0, 5, 0)) root.AssemblyLinearVelocity = Vector3.zero end
			end
		end)
	end)
end
F.stopAntiVoid = function() if C.antiVoidConn then C.antiVoidConn:Disconnect() C.antiVoidConn = nil end end

-- ---------- ANTI-FLING ----------
F.startAntiFling = function()
	C.antiFlingConn = RunService.Heartbeat:Connect(function()
		pcall(function()
			local root = getRoot()
			if not root then return end
			local av = root.AssemblyAngularVelocity
			if av.Magnitude > 40 then root.AssemblyAngularVelocity = Vector3.zero end
		end)
	end)
end
F.stopAntiFling = function() if C.antiFlingConn then C.antiFlingConn:Disconnect() C.antiFlingConn = nil end end

-- ---------- ESP ----------
local function makeEsp(player)
	if C.espObjects[player] then return end
	local hl = Instance.new("Highlight")
	hl.FillColor = COLORS.accent hl.OutlineColor = Color3.fromRGB(255,255,255)
	hl.FillTransparency = 0.65 hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Parent = screenGui
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 130, 0, 18) bb.StudsOffset = Vector3.new(0, 4, 0) bb.AlwaysOnTop = true bb.Parent = screenGui
	local txt = Instance.new("TextLabel")
	txt.Size = UDim2.new(1,0,1,0) txt.BackgroundTransparency = 1 txt.TextColor3 = COLORS.accent
	txt.Font = Enum.Font.Code txt.TextSize = 12 txt.TextStrokeTransparency = 0.4 txt.Parent = bb
	C.espObjects[player] = {hl = hl, bb = bb, txt = txt}
end
local function clearEsp()
	for _, o in pairs(C.espObjects) do pcall(function() o.hl:Destroy() end) pcall(function() o.bb:Destroy() end) end
	C.espObjects = {}
end
F.startEsp = function()
	for _, p in ipairs(Players:GetPlayers()) do if p ~= LocalPlayer then makeEsp(p) end end
	C.espAddedConn = Players.PlayerAdded:Connect(function(p) makeEsp(p) end)
	C.espConn = RunService.Heartbeat:Connect(function()
		local root = getRoot()
		for player, o in pairs(C.espObjects) do
			pcall(function()
				local ch = player.Character
				local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
				local head = ch and (ch:FindFirstChild("Head") or hrp)
				if ch and hrp and isAlive(player) then
					o.hl.Adornee = ch o.bb.Adornee = head
					local d = root and math.floor((hrp.Position - root.Position).Magnitude) or 0
					o.txt.Text = player.DisplayName .. " [" .. d .. "]"
					o.hl.Enabled = true o.bb.Enabled = true
				else o.hl.Enabled = false o.bb.Enabled = false end
			end)
		end
	end)
	notify("ESP", "Mechs highlighted")
end
F.stopEsp = function()
	if C.espConn then C.espConn:Disconnect() C.espConn = nil end
	if C.espAddedConn then C.espAddedConn:Disconnect() C.espAddedConn = nil end
	clearEsp() notify("ESP", "OFF")
end

-- ---------- FULLBRIGHT ----------
F.startFullbright = function()
	C.origFog = Lighting.FogEnd C.origAmbient = Lighting.Ambient C.origBrightness = Lighting.Brightness
	Lighting.Ambient = Color3.fromRGB(180,180,180) Lighting.Brightness = 2 Lighting.FogEnd = 1e9 Lighting.GlobalShadows = false
end
F.stopFullbright = function()
	pcall(function()
		if C.origAmbient then Lighting.Ambient = C.origAmbient end
		if C.origBrightness then Lighting.Brightness = C.origBrightness end
		if C.origFog then Lighting.FogEnd = C.origFog end
		Lighting.GlobalShadows = true
	end)
end

-- ---------- ANTI-AFK ----------
F.startAntiAfk = function()
	C.antiAfkConn = LocalPlayer.Idled:Connect(function()
		pcall(function() local vu = game:GetService("VirtualUser") vu:CaptureController() vu:ClickButton2(Vector2.new()) end)
	end)
	notify("Anti-AFK", "Won't be kicked for idling")
end
F.stopAntiAfk = function() if C.antiAfkConn then C.antiAfkConn:Disconnect() C.antiAfkConn = nil end end

-- ---------- TELEPORT / SPECTATE ----------
F.tpToTarget = function()
	local t = S.selectedPlayer local root = getRoot()
	local tr = t and t.Character and t.Character:FindFirstChild("HumanoidRootPart")
	if root and tr then root.CFrame = tr.CFrame * CFrame.new(0,0,6) notify("TP", "To " .. t.DisplayName)
	else notify("TP", "No valid target") end
end
F.spectate = function()
	local t = S.selectedPlayer
	if t and t.Character and t.Character:FindFirstChild("Humanoid") then
		Camera.CameraSubject = t.Character.Humanoid notify("Spectate", t.DisplayName)
	else notify("Spectate", "No valid target") end
end
F.unspectate = function() local h = getHum() if h then Camera.CameraSubject = h end notify("Spectate", "OFF") end
F.resetChar = function() local h = getHum() if h then h.Health = 0 notify("Reset", "Respawning") end end

-- ---------- AUTO FARM (walk to nearest enemy mech + attack) ----------
local function groundAhead(root, dir)
	if dir.Magnitude == 0 then return true end
	local params = RaycastParams.new() params.FilterType = Enum.RaycastFilterType.Exclude
	local chars = {} for _, p in ipairs(Players:GetPlayers()) do if p.Character then table.insert(chars, p.Character) end end
	params.FilterDescendantsInstances = chars
	local ahead = root.Position + dir.Unit * 4 + Vector3.new(0, 2, 0)
	return workspace:Raycast(ahead, Vector3.new(0, -60, 0), params) ~= nil
end
local function canopyOf(char)
	if not char then return nil end
	local part = char:FindFirstChild("Head")
		or char:FindFirstChild("Cockpit") or char:FindFirstChild("Canopy")
		or char:FindFirstChild("Glass") or char:FindFirstChild("Cabin")
	return part and part.Position or nil
end
-- Lobby vs arena, read from the server-set "Where" attribute (dump showed
-- @player.Where = "lobby" in the lobby; it changes to the arena in a match).
local function inArena()
	local w = LocalPlayer:GetAttribute("Where")
	if w == nil then return true end -- unknown: assume arena so it still works
	return tostring(w):lower() ~= "lobby"
end
local function nearestEnemy(root)
	local best, bestD, bestR
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer and isAlive(p) and ((not S.lockTarget) or S.selectedPlayer == nil or p == S.selectedPlayer) then
			local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			local ff = p.Character and p.Character:FindFirstChildWhichIsA("ForceField")
			if r and not ff then
				local d = (r.Position - root.Position).Magnitude
				if d <= S.farmRange and (r.Position.Y - root.Position.Y) <= 20 and (not bestD or d < bestD) then best, bestD, bestR = p, d, r end
			end
		end
	end
	return best, bestD, bestR
end
F.startAutoFarm = function()
	S.autoFarmEnabled = true
	C.autoFarmThread = _spawn(function()
		while S.autoFarmEnabled do
			pcall(function()
				local root, hum = getRoot(), getHum()
				if not (root and hum and hum.Health > 0) then return end
				if not inArena() then return end
				-- Hits register at range (client-sided), and the mech doesn't
				-- follow MoveTo, so don't bother walking - just attack the nearest
				-- enemy within farm range directly via MechAction.
				local best, bestD, bestR = nearestEnemy(root)
				if bestR then
					local part = enemyMechPart(bestR)
					if part then mechAttack(part, S.autoGrab) end
				end
			end)
			task.wait(S.attackDelay)
		end
	end)
	notify("Auto Farm", "Punching the nearest enemy in range (no walking needed)")
end
F.stopAutoFarm = function() S.autoFarmEnabled = false notify("Auto Farm", "OFF") end

-- ---------- AUTO ATTACK (fire real punches at the nearest enemy mech) ----------
F.startAutoAttack = function()
	S.autoAttackEnabled = true
	C.autoAttackThread = _spawn(function()
		while S.autoAttackEnabled do
			pcall(function()
				local root = getRoot()
				if not root or not inArena() then return end
				local best, bestD, bestR
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= LocalPlayer and isAlive(p) and ((not S.lockTarget) or S.selectedPlayer == nil or p == S.selectedPlayer) then
						local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
						if r then local d = (r.Position - root.Position).Magnitude if not bestD or d < bestD then best, bestD, bestR = p, d, r end end
					end
				end
				if bestR then
					local part = enemyMechPart(bestR)
					if part then mechAttack(part, S.autoGrab) end
				end
			end)
			task.wait(S.attackDelay)
		end
	end)
	notify("Auto Attack", "Firing MechAction punches at nearest enemy")
end
F.stopAutoAttack = function() S.autoAttackEnabled = false notify("Auto Attack", "OFF") end

-- ---------- KILL AURA (punch + grab + yank every enemy in range) ----------
F.startKillAura = function()
	S.killAuraEnabled = true
	C.killAuraThread = _spawn(function()
		while S.killAuraEnabled do
			pcall(function()
				local root = getRoot()
				if not root or not inArena() then return end
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= LocalPlayer and isAlive(p) and ((not S.lockTarget) or S.selectedPlayer == nil or p == S.selectedPlayer) then
						local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
						if r and (r.Position - root.Position).Magnitude <= S.auraRange then
							local part = enemyMechPart(r)
							if part then mechAttack(part, S.autoGrab) end
						end
					end
				end
			end)
			task.wait(S.attackDelay)
		end
	end)
	notify("Kill Aura", "Punching + grabbing every mech within " .. S.auraRange)
end
F.stopKillAura = function() S.killAuraEnabled = false notify("Kill Aura", "OFF") end

-- ---------- COMBO (burst of alternating punches + grab/yank on nearest) ----------
F.comboNearest = function()
	_spawn(function()
		local root = getRoot()
		if not root or not inArena() then notify("Combo", "Not in a match") return end
		local best, bestR, bestD
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LocalPlayer and isAlive(p) then
				local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if r then local d = (r.Position - root.Position).Magnitude if not bestD or d < bestD then best, bestR, bestD = p, r, d end end
			end
		end
		if not bestR then notify("Combo", "No target") return end
		for _ = 1, 10 do
			local part = enemyMechPart(bestR)
			if part then mechAttack(part, false) end
			task.wait(0.04)
		end
		-- then reach in and rip the pilot
		local part = enemyMechPart(bestR)
		if part then
			fireAction("pose", "R", "reach")
			fireAction("grab", "R", part, part.Position)
			fireAction("yank", "R") fireAction("yank", "R")
			fireAction("release", "R")
		end
		notify("Combo", "Burst done")
	end)
end

-- ---------- AUTO DODGE (dash away when a mech gets close) ----------
F.startAutoDodge = function()
	S.autoDodge = true
	local lastDash = 0
	C.autoDodgeConn = RunService.Heartbeat:Connect(function()
		if not S.autoDodge then return end
		if (tick() - lastDash) < 0.6 then return end
		pcall(function()
			local root = getRoot()
			if not root or not inArena() then return end
			local threat, td
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= LocalPlayer and isAlive(p) then
					local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
					if r then local d = (r.Position - root.Position).Magnitude if not td or d < td then threat, td = r, d end end
				end
			end
			if threat and td <= S.dodgeRange then
				lastDash = tick()
				-- away direction in camera space (dash args are move-relative units)
				local away = root.Position - threat.Position
				away = Vector3.new(away.X, 0, away.Z)
				if away.Magnitude > 0 then
					away = away.Unit
					local cam = workspace.CurrentCamera
					local rx = away:Dot(cam.CFrame.RightVector)
					local rz = away:Dot(cam.CFrame.LookVector)
					fireAction("dash", Vector3.new(rx, 0, -rz))
				end
			end
		end)
	end)
	notify("Auto Dodge", "Dashes away from close mechs")
end
F.stopAutoDodge = function()
	S.autoDodge = false
	if C.autoDodgeConn then C.autoDodgeConn:Disconnect() C.autoDodgeConn = nil end
end

-- ---------- AUTO WIPE (clear cracked glass) ----------
F.startAutoWipe = function()
	S.autoWipe = true
	C.autoWipeThread = _spawn(function()
		while S.autoWipe do pcall(function() if inArena() then fireAction("wipe") end end) task.wait(2) end
	end)
	notify("Auto Wipe", "Keeps your glass clear")
end
F.stopAutoWipe = function() S.autoWipe = false notify("Auto Wipe", "OFF") end

-- ---------- AUTO RESPAWN (press Space on the death screen) ----------
F.startAutoRespawn = function()
	S.autoRespawnEnabled = true
	local function hook(char)
		local h = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
		if h then
			h.Died:Connect(function()
				if not S.autoRespawnEnabled then return end
				task.wait(1.3) -- let the death screen come up
				pressKey(Enum.KeyCode.Space)
			end)
		end
	end
	if getChar() then hook(getChar()) end
	C.respawnConn = LocalPlayer.CharacterAdded:Connect(hook)
	notify("Auto Respawn", "Presses Space on death")
end
F.stopAutoRespawn = function()
	S.autoRespawnEnabled = false
	if C.respawnConn then C.respawnConn:Disconnect() C.respawnConn = nil end
end

-- ---------- AUTO EQUIP (grab nearby weapons from racks) ----------
F.startAutoEquip = function()
	S.autoEquip = true
	C.autoEquipThread = _spawn(function()
		while S.autoEquip do
			pcall(function()
				local root = getRoot()
				if root then
					for _, o in ipairs(workspace:GetDescendants()) do
						if o:IsA("ProximityPrompt") then
							local at = (o.ActionText or ""):lower()
							local host = o.Parent
							if host and host:IsA("BasePart")
								and (at:find("take", 1, true) or at:find("spear", 1, true) or at:find("weapon", 1, true)
									or at:find("axe", 1, true) or at:find("sledge", 1, true) or at:find("hammer", 1, true)) then
								if (host.Position - root.Position).Magnitude < 25 and fireproximityprompt then
									pcall(fireproximityprompt, o)
								end
							end
						end
					end
				end
			end)
			task.wait(1.2)
		end
	end)
	notify("Auto Equip", "Grabs nearby weapons")
end
F.stopAutoEquip = function() S.autoEquip = false notify("Auto Equip", "OFF") end

-- ---------- AUTO YANK ----------
-- While you hold LMB (grabbing a pilot / part), fire the real yank action for
-- both arms to rip it off. Only fires while you're holding, not constantly.
F.startAutoYank = function()
	S.autoYankEnabled = true
	local lastYank = 0
	C.autoYankConn = RunService.Heartbeat:Connect(function()
		if not S.autoYankEnabled then return end
		if (tick() - lastYank) < 0.1 then return end
		pcall(function()
			if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
				lastYank = tick()
				fireAction("yank", "R")
				fireAction("yank", "L")
			end
		end)
	end)
	notify("Auto Yank", "Fires yank while you hold to rip it off")
end
F.stopAutoYank = function()
	S.autoYankEnabled = false
	if C.autoYankConn then C.autoYankConn:Disconnect() C.autoYankConn = nil end
end

-- ---------- REMOTE SPY ----------
-- Captures the arguments the game sends to MechAction / Breakables /
-- MechKnockback when you fight manually, so the real attack/grab can be
-- replicated. Needs an executor with hookmetamethod.
F.spyCombat = function()
	if C._spyInstalled then notify("Spy", "Already running - go fight, then paste the log") return end
	local function serialize(v)
		local t = typeof(v)
		if t == "Instance" then return "<"..v.ClassName..":"..v.Name..">"
		elseif t == "Vector3" then return ("Vector3(%.1f,%.1f,%.1f)"):format(v.X,v.Y,v.Z)
		elseif t == "CFrame" then return "CFrame(...)"
		elseif t == "table" then local s={} for k,val in pairs(v) do table.insert(s, tostring(k).."="..tostring(val)) end return "{"..table.concat(s,",").."}"
		else return tostring(v) end
	end
	local captured = {}
	local ok = pcall(function()
		if not (hookmetamethod and getnamecallmethod) then error("no hookmetamethod") end
		local old
		local function hook(self, ...)
			local m = getnamecallmethod and getnamecallmethod()
			if (not S.unloaded) and (m == "FireServer" or m == "InvokeServer") and typeof(self) == "Instance" then
				local n = self.Name:lower()
				if n == "mechaction" or n == "breakables" or n == "mechknockback" then
					local args = {...}
					local parts = {}
					for i = 1, #args do table.insert(parts, serialize(args[i])) end
					local line = self.Name .. ":" .. m .. "(" .. table.concat(parts, ", ") .. ")"
					table.insert(captured, line)
					print("[SPY] " .. line)
					pcall(function() if setclipboard then setclipboard(table.concat(captured, "\n")) end end)
				end
			end
			return old(self, ...)
		end
		if newcclosure then hook = newcclosure(hook) end
		old = hookmetamethod(game, "__namecall", hook)
	end)
	C._spyInstalled = ok
	if ok then notify("Spy", "ON - punch/grab a few times, then paste the clipboard here")
	else notify("Spy", "Your executor can't hook remotes (no hookmetamethod)") end
end

-- ---------- MOVE SPY ----------
-- Logs EVERY remote fired (deduped by name, with a sample of its last args)
-- for 8s while you drive, so we can find the real movement remote and replay
-- it the way combat already works. The mech's physics is server-owned (client
-- velocity writes are ignored), so locomotion must go through a remote.
F.spyMove = function()
	if not (hookmetamethod and getnamecallmethod) then notify("Move Spy", "Your executor can't hook remotes (no hookmetamethod)") return end
	local function ser(v)
		local t = typeof(v)
		if t == "Instance" then return "<" .. v.ClassName .. ":" .. v.Name .. ">"
		elseif t == "Vector3" then return ("Vec3(%.2f,%.2f,%.2f)"):format(v.X, v.Y, v.Z)
		elseif t == "CFrame" then local p = v.Position return ("CF(%.1f,%.1f,%.1f)"):format(p.X, p.Y, p.Z)
		elseif t == "table" then local s = {} for k, val in pairs(v) do table.insert(s, tostring(k) .. "=" .. tostring(val)) end return "{" .. table.concat(s, ",") .. "}"
		else return tostring(v) end
	end
	if not C._spyMoveInstalled then
		local okh = pcall(function()
			local old
			local function hook(self, ...)
				local m = getnamecallmethod and getnamecallmethod()
				if S.spyMoveActive and (not S.unloaded) and (m == "FireServer" or m == "InvokeServer") and typeof(self) == "Instance" then
					local args = table.pack(...)
					local parts = {}
					for i = 1, args.n do parts[i] = ser(args[i]) end
					local key = self.Name .. ":" .. m
					S._spyMoveSeen = S._spyMoveSeen or {}
					local rec = S._spyMoveSeen[key]
					if rec then rec.n = rec.n + 1 rec.last = table.concat(parts, ", ")
					else S._spyMoveSeen[key] = { n = 1, last = table.concat(parts, ", "), full = self:GetFullName() } print("[MOVESPY] new remote: " .. self:GetFullName()) end
				end
				return old(self, ...)
			end
			if newcclosure then hook = newcclosure(hook) end
			old = hookmetamethod(game, "__namecall", hook)
		end)
		C._spyMoveInstalled = okh
		if not okh then notify("Move Spy", "Hook failed") return end
	end
	S._spyMoveSeen = {}
	S.spyMoveActive = true
	notify("Move Spy", "Recording 8s - HOLD W / drive the mech NOW")
	task.spawn(function()
		task.wait(8)
		S.spyMoveActive = false
		local lines = { "========== BREAK APART MOVE SPY ==========" }
		local count = 0
		for key, rec in pairs(S._spyMoveSeen or {}) do
			count = count + 1
			table.insert(lines, rec.full .. "  x" .. rec.n .. "  -> (" .. rec.last .. ")")
		end
		if count == 0 then table.insert(lines, "(no FireServer remotes seen while driving - movement may be pure client physics)") end
		local out = table.concat(lines, "\n")
		print(out)
		pcall(function() if setclipboard then setclipboard(out) end end)
		notify("Move Spy", "Done - " .. count .. " remotes. Paste the clipboard to me")
	end)
end

-- ---------- DUMP (find the game's combat/scrap remotes + structure) ----------
F.dump = function()
	-- Accumulate into a string so we can COPY it to the clipboard and save it to
	-- a file, instead of relying on the F9 console (which won't stay open).
	local out = {}
	local function w(line) table.insert(out, line) print(line) end
	w("========== BREAK APART DUMP ==========")
	w("[PlaceId] " .. tostring(game.PlaceId))
	w("-- leaderstats (scraps/level/etc) --")
	pcall(function()
		local ls = LocalPlayer:FindFirstChild("leaderstats")
		if ls then for _, c in ipairs(ls:GetChildren()) do w(c.ClassName .. " | " .. c.Name .. " = " .. tostring(c.Value)) end end
		for k, v in pairs(LocalPlayer:GetAttributes()) do w("@player." .. k .. " = " .. tostring(v)) end
	end)
	w("-- character children --")
	pcall(function() local ch = getChar() if ch then for _, c in ipairs(ch:GetChildren()) do w(c.ClassName .. " | " .. c.Name) end end end)
	-- Find the mech. The pilot avatar sits inside the cockpit, so the mech is a
	-- separate model around the avatar. Walk the character's ancestry and list
	-- nearby models + any Mechs folder.
	w("-- character ancestry (is the avatar inside a mech model?) --")
	pcall(function()
		local cur = getChar() and getChar().Parent
		local depth = 0
		while cur and depth < 6 do w(depth .. ": " .. cur.ClassName .. " | " .. cur:GetFullName()) cur = cur.Parent depth = depth + 1 end
	end)
	w("-- models within 90 studs (likely mechs) --")
	pcall(function()
		local hrp = getRoot()
		if hrp then
			for _, o in ipairs(workspace:GetDescendants()) do
				if o:IsA("Model") and o ~= getChar() and not o:IsDescendantOf(getChar()) then
					local pp = o.PrimaryPart or o:FindFirstChildWhichIsA("BasePart")
					if pp and (pp.Position - hrp.Position).Magnitude < 90 then
						local kids = {}
						for _, c in ipairs(o:GetChildren()) do table.insert(kids, c.Name) if #kids >= 10 then break end end
						w(o:GetFullName() .. " @" .. math.floor((pp.Position - hrp.Position).Magnitude) .. " [" .. table.concat(kids, ",") .. "]")
					end
				end
			end
		end
	end)
	w("-- mech folders --")
	pcall(function()
		for _, nm in ipairs({"Mechs","Mech","ActiveMechs","LiveMechs","Live","Arena","Pawns","Entities"}) do
			local f = workspace:FindFirstChild(nm)
			if f then for _, c in ipairs(f:GetChildren()) do w("workspace." .. nm .. " > " .. c.ClassName .. " | " .. c.Name) end end
		end
	end)
	w("-- RemoteEvents / RemoteFunctions (combat/scrap/upgrade) --")
	pcall(function()
		local KW = {"attack","punch","hit","damage","break","scrap","cash","coin","upgrade","level","buy","shop","part","throw","grab","eject","cockpit","mech","build","yank","rip","equip"}
		local function hit(n) n=n:lower() for _,k in ipairs(KW) do if n:find(k,1,true) then return true end end return false end
		for _, svc in ipairs({ ReplicatedStorage, workspace }) do
			for _, o in ipairs(svc:GetDescendants()) do
				if (o:IsA("RemoteEvent") or o:IsA("RemoteFunction")) and hit(o.Name) then w(o.ClassName .. " | " .. o:GetFullName()) end
			end
		end
	end)
	w("========== END DUMP ==========")
	local text = table.concat(out, "\n")
	local copied, saved = false, false
	pcall(function() if setclipboard then setclipboard(text) copied = true elseif toclipboard then toclipboard(text) copied = true elseif (syn and syn.write_clipboard) then syn.write_clipboard(text) copied = true end end)
	pcall(function() if writefile then writefile("breakapart_dump.txt", text) saved = true end end)
	local msg = "Dump ready. "
	if copied then msg = msg .. "COPIED to clipboard - just paste it to me. " end
	if saved then msg = msg .. "Also saved to breakapart_dump.txt in your executor's workspace folder." end
	if not copied and not saved then msg = msg .. "See F9 console (clipboard/file not supported by this executor)." end
	notify("Dump", msg)
	print(msg)
end

-- ================================================================
-- RESPAWN HOOK
-- ================================================================
C.respawnReenableConn = LocalPlayer.CharacterAdded:Connect(function()
	task.wait(1.2)
	if S.unloaded then return end
	pcall(function()
		if S.speedEnabled then F.startSpeed() end
		if S.flyEnabled then F.startFly() end
		if S.noclipEnabled then F.startNoclip() end
		if S.antiVoidEnabled then C.antiVoidSafe = nil F.startAntiVoid() end
		if S.antiFlingEnabled then F.startAntiFling() end
	end)
end)

-- ---------- UNLOAD (fully tear the hub down) ----------
F.unload = function()
	S.unloaded = true
	-- flip every loop/toggle flag off so running while-loops exit
	for k in pairs(S) do if type(k) == "string" and (k:find("Enabled", 1, true) or k:find("auto", 1, true)) then S[k] = false end end
	-- call every stop function (covers current + any future F.stop*)
	for k, fn in pairs(F) do if type(fn) == "function" and tostring(k):sub(1, 4) == "stop" then pcall(fn) end end
	-- remember lighting defaults before the C sweep clears them
	local oAmbient, oBrightness, oFog = C.origAmbient, C.origBrightness, C.origFog
	-- disconnect / destroy / cancel everything we tracked in C
	for k, v in pairs(C) do
		pcall(function()
			if typeof(v) == "RBXScriptConnection" then v:Disconnect()
			elseif typeof(v) == "Instance" then v:Destroy()
			elseif type(v) == "thread" then task.cancel(v) end
		end)
		C[k] = nil
	end
	-- restore the avatar + lighting to defaults
	pcall(function()
		local h = getHum() local root = getRoot()
		if h then h.WalkSpeed = 16 h.PlatformStand = false end
		if root then root.AssemblyLinearVelocity = Vector3.zero end
		local Lighting = game:GetService("Lighting")
		if oAmbient then Lighting.Ambient = oAmbient end
		if oBrightness then Lighting.Brightness = oBrightness end
		if oFog then Lighting.FogEnd = oFog end
	end)
	-- drop the GUI (removes the menu, reopen button, mobile fly pads)
	pcall(function() screenGui:Destroy() end)
	notify("Break Apart", "Unloaded - reload the script to use it again")
	print("[SX BREAKAPART] Unloaded.")
end

-- ================================================================
-- BUILD TABS
-- ================================================================

-- ===== COMBAT =====
do
	local tab = tabFrames["Combat"]
	UI.section(tab, "Auto Farm")
	UI.toggle(tab, "Auto Farm (hunt enemy mechs)", function(on) S.autoFarmEnabled = on if on then F.startAutoFarm() else F.stopAutoFarm() end end)
	UI.slider(tab, "Farm Range (studs)", 50, 600, S.farmRange, function(v) S.farmRange = v end)
	UI.toggle(tab, "Grab + Yank Pilot", function(on) S.autoGrab = on end).setVisualState(S.autoGrab)
	UI.info(tab, "Punches the nearest enemy in range via MechAction - no walking needed (hits register at range). Raise Farm Range to reach further.")

	UI.spacer(tab)
	UI.section(tab, "Attack")
	UI.toggle(tab, "Auto Attack (alternate punch)", function(on) S.autoAttackEnabled = on if on then F.startAutoAttack() else F.stopAutoAttack() end end)
	UI.toggle(tab, "Kill Aura (auto-target)", function(on) S.killAuraEnabled = on if on then F.startKillAura() else F.stopKillAura() end end)
	UI.toggle(tab, "Lock Selected Target (Player tab)", function(on) S.lockTarget = on end)
	UI.slider(tab, "Aura Range (studs)", 10, 120, S.auraRange, function(v) S.auraRange = v end)
	UI.slider(tab, "Attack Delay (x100 ms)", 1, 20, math.floor(S.attackDelay*100), function(v) S.attackDelay = v/100 end)
	UI.button(tab, "COMBO NEAREST (burst + yank)", function() F.comboNearest() end)

	UI.spacer(tab)
	UI.section(tab, "Defense")
	UI.toggle(tab, "Auto Dodge (dash from close mechs)", function(on) if on then F.startAutoDodge() else F.stopAutoDodge() end end)
	UI.slider(tab, "Dodge Range (studs)", 8, 60, S.dodgeRange, function(v) S.dodgeRange = v end)
	UI.toggle(tab, "Auto Wipe Glass", function(on) if on then F.startAutoWipe() else F.stopAutoWipe() end end)

	UI.spacer(tab)
	UI.section(tab, "Assists")
	UI.toggle(tab, "Auto Respawn (Space on death)", function(on) if on then F.startAutoRespawn() else F.stopAutoRespawn() end end).setVisualState(S.autoRespawnEnabled)
	UI.toggle(tab, "Auto Yank (mash while holding)", function(on) if on then F.startAutoYank() else F.stopAutoYank() end end)
	UI.toggle(tab, "Auto Equip Weapons (racks)", function(on) if on then F.startAutoEquip() else F.stopAutoEquip() end end)
	UI.info(tab, "Keys: LMB/RMB punch, Space dash, Shift guard, E pickup/throw, Q wipe glass.")

	UI.spacer(tab)
	UI.section(tab, "Setup")
	UI.button(tab, "DUMP COMBAT/SCRAPS (F9)", function() F.dump() end)
	UI.button(tab, "SPY COMBAT (punch then paste)", function() F.spyCombat() end)
	UI.info(tab, "DUMP copies to your clipboard (and saves breakapart_dump.txt) - no need to keep F9 open. Paste it to me to wire scrap-farm + upgrades.")
end

-- ===== MOVEMENT =====
do
	local tab = tabFrames["Movement"]
	UI.section(tab, "Mech (drives the physics mech)")
	UI.toggle(tab, "Mech Fly (WASD / Space / Shift)", function(on) S.mechFlyEnabled = on if on then F.startMechFly() else F.stopMechFly() end end)
	UI.slider(tab, "Mech Fly Speed", 40, 500, S.mechFlySpeed, function(v) S.mechFlySpeed = v end)
	UI.toggle(tab, "Mech Speed Boost", function(on) S.mechSpeedEnabled = on if on then F.startMechSpeed() else F.stopMechSpeed() end end)
	UI.slider(tab, "Mech Speed", 60, 500, S.mechSpeedValue, function(v) S.mechSpeedValue = v end)
	UI.toggle(tab, "Mech Super Jump (Space)", function(on) S.mechJumpEnabled = on if on then F.startMechJump() else F.stopMechJump() end end)
	UI.slider(tab, "Jump Power", 80, 500, S.mechJumpPower, function(v) S.mechJumpPower = v end)
	UI.button(tab, "Check Mech Lock", function()
		local m = findMyMech()
		if m then notify("Mech Lock", m.Name .. " / " .. m.ClassName .. (m.Anchored and " [ANCHORED]" or " [free]")) else notify("Mech Lock", "No mech found - get in a match & pilot one") end
	end)
	UI.button(tab, "SPY MECH MOVEMENT (hold W 8s)", function() F.spyMove() end)
	UI.info(tab, "If Mech Fly/Speed do nothing, the mech is server-driven: hit SPY MECH MOVEMENT, drive for 8s, and paste the clipboard to pebbleford.")

	UI.spacer(tab)
	UI.section(tab, "Avatar")
	UI.toggle(tab, "Speed", function(on) S.speedEnabled = on if on then F.startSpeed() else F.stopSpeed() end end)
	UI.slider(tab, "Walk Speed", 16, 250, S.speedValue, function(v) S.speedValue = v end)
	UI.toggle(tab, "Fly (WASD / mobile)", function(on) S.flyEnabled = on if on then F.startFly() else F.stopFly() end end)
	UI.slider(tab, "Fly Speed", 20, 300, S.flySpeed, function(v) S.flySpeed = v end)
	UI.toggle(tab, "Noclip", function(on) S.noclipEnabled = on if on then F.startNoclip() else F.stopNoclip() end end)
	UI.toggle(tab, "Infinite Jump", function(on) S.infJumpEnabled = on if on then F.startInfJump() else F.stopInfJump() end end)

	UI.spacer(tab)
	UI.section(tab, "Survival")
	UI.toggle(tab, "Anti-Void (catch falls)", function(on) S.antiVoidEnabled = on if on then C.antiVoidSafe = nil F.startAntiVoid() else F.stopAntiVoid() end end)
	UI.toggle(tab, "Anti-Fling (clamp spin)", function(on) S.antiFlingEnabled = on if on then F.startAntiFling() else F.stopAntiFling() end end)
	UI.info(tab, "Physics mechs get flung a lot - Anti-Fling + Anti-Void keep you intact.")
end

-- ===== VISUALS =====
do
	local tab = tabFrames["Visuals"]
	UI.section(tab, "ESP")
	UI.toggle(tab, "Mech ESP (name + dist)", function(on) S.espEnabled = on if on then F.startEsp() else F.stopEsp() end end)
	UI.info(tab, "Highlights every mech and shows name + distance through walls.")
	UI.spacer(tab)
	UI.section(tab, "Lighting")
	UI.toggle(tab, "Fullbright", function(on) S.fullbrightEnabled = on if on then F.startFullbright() else F.stopFullbright() end end)
end

-- ===== PLAYER =====
do
	local tab = tabFrames["Player"]
	UI.section(tab, "Target Player")
	local players = {}
	local function names()
		players = {}
		local n = {}
		for _, p in ipairs(Players:GetPlayers()) do if p ~= LocalPlayer then players[p.DisplayName] = p table.insert(n, p.DisplayName) end end
		if #n == 0 then n = {"(no players)"} end
		return n
	end
	local dd
	dd = UI.dropdown(tab, "Target", names(), "Pick", function(choice) S.selectedPlayer = players[choice] end)
	UI.button(tab, "Refresh Players", function() if dd then dd:SetValues(names()) end end)
	Players.PlayerAdded:Connect(function() task.wait(1) if dd then dd:SetValues(names()) end end)
	Players.PlayerRemoving:Connect(function() task.wait(0.5) if dd then dd:SetValues(names()) end end)

	UI.spacer(tab)
	UI.section(tab, "Actions")
	UI.button(tab, "Teleport To Target", function() F.tpToTarget() end)
	UI.button(tab, "Spectate Target", function() F.spectate() end)
	UI.button(tab, "Unspectate", function() F.unspectate() end)
	UI.button(tab, "Reset / Respawn", function() F.resetChar() end)
end

-- ===== MISC =====
do
	local tab = tabFrames["Misc"]
	UI.section(tab, "Your Stats (live)")
	local statLabel = UI.dyn(tab, "Loading stats...")
	task.spawn(function()
		while task.wait(1) do
			pcall(function()
				local function a(n) return LocalPlayer:GetAttribute(n) end
				statLabel.Text = ("Scraps: %s | Alloy: %s | Core: %s\nLevel: %s  (XP %s/%s)\nKills: %s  Wins: %s  Where: %s"):format(
					tostring(a("WalletScrap") or "?"), tostring(a("WalletAlloy") or "?"), tostring(a("WalletCore") or "?"),
					tostring(a("Level") or "?"), tostring(a("LevelXP") or "?"), tostring(a("LevelNeed") or "?"),
					tostring(a("TotalKills") or "?"), tostring(a("TotalWins") or "?"), tostring(a("Where") or "?"))
			end)
		end
	end)
	UI.info(tab, "Read from the game's own values. Scraps/level are server-side, so they can't be forced higher - this just shows them live.")

	UI.spacer(tab)
	UI.section(tab, "Utility")
	UI.toggle(tab, "Anti-AFK", function(on) S.antiAfkEnabled = on if on then F.startAntiAfk() else F.stopAntiAfk() end end)
	UI.spacer(tab)
	UI.section(tab, "Server")
	UI.button(tab, "Rejoin Server", function() pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end) end)
	UI.button(tab, "Server Hop", function() pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end) end)
	UI.spacer(tab)
	UI.section(tab, "Info")
	local plLabel = UI.dyn(tab, "Players: " .. #Players:GetPlayers())
	task.spawn(function() while task.wait(3) do if S.unloaded then break end pcall(function() plLabel.Text = "Players: " .. #Players:GetPlayers() end) end end)
	UI.info(tab, "Right Shift toggles the menu. v2.2")

	UI.spacer(tab)
	UI.section(tab, "Unload")
	UI.button(tab, "UNLOAD HUB (turn everything off)", function() F.unload() end)
	UI.info(tab, "Stops every feature, restores your character & lighting, and removes this menu. Reload the loadstring to use it again.")
end

notify("Break Apart v2.2", "Loaded! Right Shift to toggle")
print("[SX BREAKAPART v2.2] Pebbleford Hub - Break Apart Mech Battles")
print("[SX BREAKAPART v2.2] Tabs: Combat | Movement | Visuals | Player | Misc")
print("[SX BREAKAPART v2.2] Press DUMP (Combat tab) to wire scraps/upgrades")
