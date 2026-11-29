--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local CloudSpyUI = {}
CloudSpyUI.__index = CloudSpyUI
local STUDIO_HTTP_LOG_EVENT = "CloudSpyStudioHttpLog"
local DEFAULT_CONFIG_PATH = "AZTConfig/CloudSpy.json"

-- ============================================================================
-- THEME (Cloudflare Logs Dark Palette)
-- ============================================================================
local Theme = {
    BgDeep = Color3.fromRGB(10, 10, 10),
    BgPanel = Color3.fromRGB(16, 16, 16),
    BgSurface = Color3.fromRGB(23, 23, 23),
    BgHover = Color3.fromRGB(32, 32, 32),
    BgSelected = Color3.fromRGB(26, 31, 42),
    BgInput = Color3.fromRGB(18, 18, 18),
    BgCode = Color3.fromRGB(12, 12, 14),

    Border = Color3.fromRGB(40, 40, 40),
    BorderSubtle = Color3.fromRGB(28, 28, 28),
    BorderFocus = Color3.fromRGB(82, 139, 255),

    TextPrimary = Color3.fromRGB(235, 235, 235),
    TextSecondary = Color3.fromRGB(154, 154, 154),
    TextMuted = Color3.fromRGB(102, 102, 102),

    Pink = Color3.fromRGB(232, 93, 158),
    Yellow = Color3.fromRGB(240, 179, 43),
    Blue = Color3.fromRGB(59, 130, 246),
    Green = Color3.fromRGB(52, 211, 153),
    Red = Color3.fromRGB(248, 113, 113),
    Purple = Color3.fromRGB(168, 85, 247),
    Cyan = Color3.fromRGB(34, 211, 238),
}

local METHOD_COLORS: { [string]: Color3 } = {
    GET = Theme.Blue,
    POST = Theme.Pink,
    PUT = Theme.Yellow,
    DELETE = Theme.Red,
    PATCH = Theme.Purple,
    FILE = Theme.Cyan,
    READ = Theme.Blue,
    WRITE = Theme.Pink,
    APPEND = Theme.Yellow,
    DELFILE = Theme.Red,
    FIRE = Theme.Pink,
    INVOKE = Theme.Yellow,
    HOOK = Theme.Purple,
    LOAD = Theme.Purple,
    INFO = Theme.Blue,
    WARN = Theme.Yellow,
    ERROR = Theme.Red,
}

-- ============================================================================
-- UTILITIES
-- ============================================================================
local function createInstance(className: string, props: { [string]: any }, children: { Instance }?): any
    local inst = Instance.new(className)
    for k, v in pairs(props) do
        if k ~= "Parent" then
            (inst :: any)[k] = v
        end
    end
    if children then
        for _, child in ipairs(children) do
            child.Parent = inst
        end
    end
    if props.Parent then
        inst.Parent = props.Parent
    end
    return inst
end

local function addCorner(parent: Instance, radius: number): UICorner
    return createInstance("UICorner", {
        CornerRadius = UDim.new(0, radius),
        Parent = parent,
    })
end

local function addStroke(parent: Instance, color: Color3?, thickness: number?): UIStroke
    return createInstance("UIStroke", {
        Color = color or Theme.Border,
        Thickness = thickness or 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Parent = parent,
    })
end

local function addPadding(parent: Instance, top: number, right: number, bottom: number, left: number): UIPadding
    return createInstance("UIPadding", {
        PaddingTop = UDim.new(0, top),
        PaddingRight = UDim.new(0, right),
        PaddingBottom = UDim.new(0, bottom),
        PaddingLeft = UDim.new(0, left),
        Parent = parent,
    })
end

local function getSafeGuiParent(): Instance
    local env = (getfenv and getfenv()) or {}
    local gethuiFn = env.gethui
    if type(gethuiFn) == "function" then
        local ok, res = pcall(gethuiFn)
        if ok and typeof(res) == "Instance" then
            return res
        end
    end

    local okCore, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCore and coreGui then
        local okWrite = pcall(function()
            local probe = Instance.new("Folder")
            probe.Parent = coreGui
            probe:Destroy()
        end)
        if okWrite then
            return coreGui
        end
    end

    local lp = Players.LocalPlayer or Players.PlayerAdded:Wait()
    return lp:WaitForChild("PlayerGui")
end

local function copyToClipboard(text: string): boolean
    local env = (getfenv and getfenv()) or {}
    local fn = env.setclipboard or env.toclipboard or (type(env.Clipboard) == "table" and env.Clipboard.set)
    if type(fn) == "function" then
        local ok = pcall(fn, tostring(text))
        return ok
    end
    return false
end

local scriptEnvironment = getfenv()
local executorEnvironment = scriptEnvironment
if type(scriptEnvironment.getgenv) == "function" then
    local ok, environment = pcall(scriptEnvironment.getgenv)
    if ok and type(environment) == "table" then
        executorEnvironment = environment
    end
end

local function executorFunction(name: string): any
    local value = executorEnvironment[name] or scriptEnvironment[name]
    return if type(value) == "function" then value else nil
end

local function ensureParentFolder(filePath: string)
    local makeFolderFn = executorFunction("makefolder")
    if type(makeFolderFn) ~= "function" then
        return
    end
    local isFolderFn = executorFunction("isfolder")
    local normalized = string.gsub(filePath, "\\", "/")
    local parts = string.split(normalized, "/")
    local current = ""
    for i = 1, #parts - 1 do
        local segment = parts[i]
        if segment ~= "" then
            current = if current == "" then segment else current .. "/" .. segment
            local exists = false
            if type(isFolderFn) == "function" then
                local okCheck, res = pcall(isFolderFn, current)
                exists = okCheck and res == true
            end
            if not exists then
                pcall(makeFolderFn, current)
            end
        end
    end
end

local function formatBytes(byteCount: number): string
    if byteCount < 1024 then
        return string.format("%d B", byteCount)
    elseif byteCount < 1024 * 1024 then
        return string.format("%.1f KB", byteCount / 1024)
    else
        return string.format("%.2f MB", byteCount / (1024 * 1024))
    end
end

local LOG_PREVIEW_BYTES = 16 * 1024

local function logPreview(text: string): string
    if #text <= LOG_PREVIEW_BYTES then
        return text
    end

    local lastByte = LOG_PREVIEW_BYTES
    -- Keep a UTF-8 character whole when the preview ends inside its byte sequence.
    while lastByte > 0 do
        local nextByte = string.byte(text, lastByte + 1)
        if nextByte < 128 or nextByte >= 192 then
            break
        end
        lastByte -= 1
    end
    return string.sub(text, 1, lastByte) .. string.format(
        "\n\n[Preview %s of %s. Use Copy for the full content.]",
        formatBytes(lastByte), formatBytes(#text)
    )
end

local function getTimestamp(): string
    local t = os.date("*t")
    local ms = math.floor((os.clock() % 1) * 1000)
    return string.format("%04d-%02d-%02d %02d:%02d:%02d.%03d", t.year, t.month, t.day, t.hour, t.min, t.sec, ms)
end

local function resolveStatusColor(status: string, fallback: Color3?): Color3
    local lower = string.lower(status)
    if string.find(lower, "^2%d%d") or string.find(lower, "ok") or string.find(lower, "success") or string.find(lower, "compiled") or string.find(lower, "executed") then
        return Theme.Green
    elseif string.find(lower, "^4%d%d") or string.find(lower, "warn") or string.find(lower, "closed") then
        return Theme.Yellow
    elseif string.find(lower, "^5%d%d") or string.find(lower, "err") or string.find(lower, "fail") or string.find(lower, "block") then
        return Theme.Red
    end
    return fallback or Theme.TextSecondary
end

local function formatMetadata(meta: { [string]: any }?): string
    if not meta then
        return "-- No metadata --"
    end
    local lines = {}
    for k, v in pairs(meta) do
        table.insert(lines, string.format("%-16s : %s", tostring(k), tostring(v)))
    end
    table.sort(lines)
    return #lines > 0 and table.concat(lines, "\n") or "-- No metadata --"
end

-- ============================================================================
-- CONSTRUCTOR
-- ============================================================================
export type SeriesDef = {
    Key: string,
    Label: string,
    Color: Color3,
}

export type SpyOptions = {
    Title: string?,
    Tag: string?,
    SubTitle: string?,
    Size: UDim2?,
    ToggleKey: Enum.KeyCode?,
    MaxLogs: number?,
    GraphBuckets: number?,
    GraphInterval: number?,
    Series: { SeriesDef }?,
    LogEnabled: { [string]: boolean }?,
    AntiAfkEnabled: boolean?,
    ConfigPath: string?,
    AutoSaveConfig: boolean?,
    ShowLoading: boolean?,
    LoadingDuration: number?,
    LoadingImage: string?,
}

local function normalizeLogCategory(category: string): string
    local lower = string.lower(category)
    if lower == "http" then
        return "HTTP"
    elseif lower == "remotes" or lower == "remote" then
        return "Remotes"
    elseif lower == "files" or lower == "file" then
        return "Files"
    elseif lower == "loadstring" or lower == "loadstrings" then
        return "Loadstring"
    end
    return category
end

function CloudSpyUI.new(options: SpyOptions?)
    local opts = options or {}
    local self = setmetatable({}, CloudSpyUI)

    self.Title = opts.Title or "aztvn.top"
    self.Tag = opts.Tag or "spy"
    self.SubTitle = opts.SubTitle or "Logs  >  Spy Inspector"
    self.ToggleKey = opts.ToggleKey or Enum.KeyCode.RightShift
    self.MaxLogs = opts.MaxLogs or 250
    self.GraphBuckets = opts.GraphBuckets or 32
    self.GraphInterval = opts.GraphInterval or 2.0
    self.ConfigPath = opts.ConfigPath or DEFAULT_CONFIG_PATH
    self.AutoSaveConfig = if opts.AutoSaveConfig == nil then true else opts.AutoSaveConfig
    self.ShowLoading = if opts.ShowLoading == nil then true else opts.ShowLoading
    self.LoadingDuration = opts.LoadingDuration or 3
    self.LoadingImage = opts.LoadingImage or "rbxassetid://113425567808492"
    self._isLoading = false
    self.LoadingView = nil :: Frame?

    self.SeriesList = opts.Series or {
        { Key = "Mitigated", Label = "Remotes / Info", Color = Theme.Blue },
        { Key = "Cached", Label = "Files / Warn", Color = Theme.Yellow },
        { Key = "Origin", Label = "HTTP / Events", Color = Theme.Pink },
    }

    self.Paused = false
    self.SidebarOpen = true
    self.GraphOpen = true
    self.Minimized = false
    self.ActiveFilterCategory = "ALL"
    self.SearchQuery = ""
    self.SidebarSearchQuery = ""
    self.Destroyed = false
    self.AntiAfkEnabled = false
    self.LogEnabled = {
        HTTP = true,
        Remotes = true,
        Files = true,
        Loadstring = true,
    } :: { [string]: boolean }

    self._rows = {} :: { any }
    self._sidebarSections = {} :: { any }
    self._connections = {} :: { RBXScriptConnection }
    self._seriesTotals = {} :: { [string]: number }
    self._seriesBuckets = {} :: { [string]: { number } }
    self._seriesLegendLabels = {} :: { [string]: TextLabel }
    self._logToggleControls = {} :: { [string]: (enabled: boolean) -> () }
    self._antiAfkToggleControl = nil :: ((enabled: boolean) -> ())?
    self._antiAfkCon = nil :: RBXScriptConnection?
    self._graphElapsed = 0
    self._rowOrderCounter = 0

    local loadedConfig = self:LoadConfig()
    if opts.LogEnabled then
        for category, enabled in pairs(opts.LogEnabled) do
            self.LogEnabled[normalizeLogCategory(category)] = enabled
        end
    end
    if opts.AntiAfkEnabled ~= nil then
        self.AntiAfkEnabled = opts.AntiAfkEnabled
    end

    for _, s in ipairs(self.SeriesList) do
        self._seriesTotals[s.Key] = 0
        local buckets = table.create(self.GraphBuckets, 0)
        self._seriesBuckets[s.Key] = buckets
    end

    self:_buildGui(opts.Size or UDim2.fromOffset(920, 560))
    self:_bindEvents()
    self.FilterBadgeBtn.Text = "Filter: " .. self.ActiveFilterCategory
    self:_updateLayout()
    self:_renderGraph()
    self:_bindStudioHttpLogs()

    if self.AntiAfkEnabled then
        self:SetAntiAfkEnabled(true, true)
    end
    if not loadedConfig and self.AutoSaveConfig then
        self:SaveConfig()
    end

    if self.ShowLoading then
        self:_playLoadingScreen()
    end

    return self
end

-- ============================================================================
-- GUI BUILDER
-- ============================================================================
function CloudSpyUI:_buildGui(initialSize: UDim2)
    local parent = getSafeGuiParent()

    -- Remove previous instance with same name if reloading script
    local existing = parent:FindFirstChild("CloudSpyUI_Root")
    if existing then
        existing:Destroy()
    end

    local screenGui = createInstance("ScreenGui", {
        Name = "CloudSpyUI_Root",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        Parent = parent,
    })
    self.ScreenGui = screenGui

    -- Floating reopen pill when minimized
    local reopenBtn = createInstance("TextButton", {
        Name = "ReopenPill",
        Size = UDim2.fromOffset(156, 32),
        Position = UDim2.new(0, 18, 0, 18),
        BackgroundColor3 = Theme.BgPanel,
        Text = "  " .. self.Title .. " [" .. self.Tag .. "]",
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        Visible = false,
        AutoButtonColor = false,
        Parent = screenGui,
    })
    addCorner(reopenBtn, 6)
    addStroke(reopenBtn, Theme.Pink, 1)
    createInstance("Frame", {
        Size = UDim2.fromOffset(6, 6),
        Position = UDim2.new(1, -16, 0.5, -3),
        BackgroundColor3 = Theme.Pink,
        BorderSizePixel = 0,
        Parent = reopenBtn,
    }, {
        createInstance("UICorner", { CornerRadius = UDim.new(1, 0) }),
    })
    self.ReopenButton = reopenBtn

    -- Main Window
    local main = createInstance("Frame", {
        Name = "MainWindow",
        Size = initialSize,
        Position = UDim2.new(0.5, -initialSize.X.Offset / 2, 0.5, -initialSize.Y.Offset / 2),
        BackgroundColor3 = Theme.BgDeep,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Parent = screenGui,
    })
    addCorner(main, 8)
    addStroke(main, Theme.Border, 1)
    self.MainWindow = main

    -- ------------------------------------------------------------------------
    -- 1. TOP HEADER BAR (38px)
    -- ------------------------------------------------------------------------
    local topBar = createInstance("Frame", {
        Name = "TopBar",
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundColor3 = Theme.BgPanel,
        BorderSizePixel = 0,
        Parent = main,
    })
    createInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = Theme.Border,
        BorderSizePixel = 0,
        Parent = topBar,
    })
    self.TopBar = topBar

    -- Left breadcrumb container
    local leftHeader = createInstance("Frame", {
        Size = UDim2.new(0.6, 0, 1, 0),
        BackgroundTransparency = 1,
        Parent = topBar,
    })
    addPadding(leftHeader, 0, 8, 0, 12)
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = leftHeader,
    })

    -- Domain / App Pill
    local appPill = createInstance("Frame", {
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.fromOffset(0, 24),
        BackgroundColor3 = Theme.BgSurface,
        LayoutOrder = 1,
        Parent = leftHeader,
    })
    addCorner(appPill, 5)
    addStroke(appPill, Theme.Border, 1)
    addPadding(appPill, 0, 8, 0, 8)
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 6),
        Parent = appPill,
    })
    createInstance("TextLabel", {
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.fromOffset(0, 20),
        BackgroundTransparency = 1,
        Text = self.Title,
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        Parent = appPill,
    })
    local tagLabel = createInstance("TextLabel", {
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.fromOffset(0, 16),
        BackgroundColor3 = Theme.BgHover,
        Text = " " .. self.Tag .. " ",
        TextColor3 = Theme.TextSecondary,
        Font = Enum.Font.Code,
        TextSize = 10,
        Parent = appPill,
    })
    addCorner(tagLabel, 4)

    createInstance("TextLabel", {
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.fromOffset(0, 20),
        BackgroundTransparency = 1,
        Text = self.SubTitle,
        TextColor3 = Theme.TextSecondary,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        LayoutOrder = 2,
        Parent = leftHeader,
    })

    -- Right header controls
    local rightHeader = createInstance("Frame", {
        Size = UDim2.new(0.4, 0, 1, 0),
        Position = UDim2.new(0.6, 0, 0, 0),
        BackgroundTransparency = 1,
        Parent = topBar,
    })
    addPadding(rightHeader, 0, 10, 0, 8)
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = rightHeader,
    })

    local function makeHeaderBtn(text: string, order: number, width: number?, accent: Color3?): TextButton
        local btn = createInstance("TextButton", {
            Size = UDim2.fromOffset(width or 58, 24),
            BackgroundColor3 = Theme.BgSurface,
            Text = text,
            TextColor3 = accent or Theme.TextPrimary,
            Font = Enum.Font.GothamMedium,
            TextSize = 11,
            AutoButtonColor = false,
            LayoutOrder = order,
            Parent = rightHeader,
        })
        addCorner(btn, 5)
        addStroke(btn, Theme.Border, 1)
        btn.MouseEnter:Connect(function()
            btn.BackgroundColor3 = Theme.BgHover
        end)
        btn.MouseLeave:Connect(function()
            btn.BackgroundColor3 = Theme.BgSurface
        end)
        return btn
    end

    self.PauseBtn = makeHeaderBtn("Pause", 1, 56, Theme.Yellow)
    self.ClearBtn = makeHeaderBtn("Clear", 2, 50, Theme.TextSecondary)
    self.GraphToggleBtn = makeHeaderBtn("Graph", 3, 52, Theme.Blue)
    self.MinBtn = makeHeaderBtn("-", 4, 26, Theme.TextSecondary)
    self.CloseBtn = makeHeaderBtn("X", 5, 26, Theme.Red)

    -- ------------------------------------------------------------------------
    -- 2. BODY CONTAINER (Below TopBar)
    -- ------------------------------------------------------------------------
    local body = createInstance("Frame", {
        Name = "Body",
        Size = UDim2.new(1, 0, 1, -38),
        Position = UDim2.fromOffset(0, 38),
        BackgroundTransparency = 1,
        Parent = main,
    })
    self.Body = body

    -- ------------------------------------------------------------------------
    -- 3. LEFT SIDEBAR (185px wide, collapsible)
    -- ------------------------------------------------------------------------
    local sidebar = createInstance("Frame", {
        Name = "Sidebar",
        Size = UDim2.new(0, 185, 1, 0),
        BackgroundColor3 = Theme.BgPanel,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Parent = body,
    })
    createInstance("Frame", {
        Size = UDim2.new(0, 1, 1, 0),
        Position = UDim2.new(1, -1, 0, 0),
        BackgroundColor3 = Theme.Border,
        BorderSizePixel = 0,
        Parent = sidebar,
    })
    self.Sidebar = sidebar

    -- Sidebar Search Box
    local sideSearchWrap = createInstance("Frame", {
        Size = UDim2.new(1, -16, 0, 28),
        Position = UDim2.fromOffset(8, 8),
        BackgroundColor3 = Theme.BgInput,
        Parent = sidebar,
    })
    addCorner(sideSearchWrap, 5)
    addStroke(sideSearchWrap, Theme.Border, 1)

    local sideSearchBox = createInstance("TextBox", {
        Size = UDim2.new(1, -14, 1, 0),
        Position = UDim2.fromOffset(8, 0),
        BackgroundTransparency = 1,
        PlaceholderText = "Search fields...",
        PlaceholderColor3 = Theme.TextMuted,
        Text = "",
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
        Parent = sideSearchWrap,
    })
    self.SidebarSearchBox = sideSearchBox

    -- Sidebar Scrolling Sections
    local sideScroll = createInstance("ScrollingFrame", {
        Name = "SidebarScroll",
        Size = UDim2.new(1, -2, 1, -44),
        Position = UDim2.fromOffset(0, 44),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.Border,
        CanvasSize = UDim2.fromOffset(0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Parent = sidebar,
    })
    addPadding(sideScroll, 2, 8, 12, 8)
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        Padding = UDim.new(0, 4),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = sideScroll,
    })
    self.SidebarScroll = sideScroll

    -- ------------------------------------------------------------------------
    -- 4. RIGHT CONTENT AREA (Toolbar + Graph + Log Table)
    -- ------------------------------------------------------------------------
    local content = createInstance("Frame", {
        Name = "ContentArea",
        Size = UDim2.new(1, -185, 1, 0),
        Position = UDim2.fromOffset(185, 0),
        BackgroundColor3 = Theme.BgDeep,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Parent = body,
    })
    self.ContentArea = content

    -- 4A. Filter Toolbar (42px)
    local toolbar = createInstance("Frame", {
        Name = "Toolbar",
        Size = UDim2.new(1, 0, 0, 42),
        BackgroundColor3 = Theme.BgDeep,
        BorderSizePixel = 0,
        Parent = content,
    })
    createInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = Theme.BorderSubtle,
        BorderSizePixel = 0,
        Parent = toolbar,
    })
    addPadding(toolbar, 7, 10, 7, 10)

    local sideToggleBtn = createInstance("TextButton", {
        Size = UDim2.fromOffset(28, 28),
        Position = UDim2.fromOffset(0, 0),
        BackgroundColor3 = Theme.BgSurface,
        Text = "||",
        TextColor3 = Theme.TextSecondary,
        Font = Enum.Font.Code,
        TextSize = 11,
        AutoButtonColor = false,
        Parent = toolbar,
    })
    addCorner(sideToggleBtn, 5)
    addStroke(sideToggleBtn, Theme.Border, 1)
    self.SidebarToggleBtn = sideToggleBtn

    local filterBadgeBtn = createInstance("TextButton", {
        Size = UDim2.fromOffset(88, 28),
        Position = UDim2.fromOffset(36, 0),
        BackgroundColor3 = Theme.BgSurface,
        Text = "Filter: ALL",
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        AutoButtonColor = false,
        Parent = toolbar,
    })
    addCorner(filterBadgeBtn, 5)
    addStroke(filterBadgeBtn, Theme.Border, 1)
    self.FilterBadgeBtn = filterBadgeBtn

    local searchWrap = createInstance("Frame", {
        Size = UDim2.new(1, -238, 0, 28),
        Position = UDim2.fromOffset(132, 0),
        BackgroundColor3 = Theme.BgInput,
        Parent = toolbar,
    })
    addCorner(searchWrap, 5)
    addStroke(searchWrap, Theme.Border, 1)

    local searchBox = createInstance("TextBox", {
        Size = UDim2.new(1, -16, 1, 0),
        Position = UDim2.fromOffset(8, 0),
        BackgroundTransparency = 1,
        PlaceholderText = "Search logs, paths, file contents, methods...",
        PlaceholderColor3 = Theme.TextMuted,
        Text = "",
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
        Parent = searchWrap,
    })
    self.SearchBox = searchBox

    local countPill = createInstance("TextLabel", {
        Size = UDim2.fromOffset(98, 28),
        Position = UDim2.new(1, -98, 0, 0),
        BackgroundColor3 = Theme.BgSurface,
        Text = "Live • 0 logs",
        TextColor3 = Theme.TextSecondary,
        Font = Enum.Font.Code,
        TextSize = 11,
        Parent = toolbar,
    })
    addCorner(countPill, 5)
    addStroke(countPill, Theme.Border, 1)
    self.CountPill = countPill

    -- 4B. Telemetry Graph Panel (132px)
    local graphPanel = createInstance("Frame", {
        Name = "GraphPanel",
        Size = UDim2.new(1, -20, 0, 132),
        Position = UDim2.fromOffset(10, 50),
        BackgroundColor3 = Theme.BgPanel,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Parent = content,
    })
    addCorner(graphPanel, 6)
    addStroke(graphPanel, Theme.BorderSubtle, 1)
    self.GraphPanel = graphPanel

    createInstance("TextLabel", {
        Size = UDim2.new(1, -20, 0, 18),
        Position = UDim2.fromOffset(12, 8),
        BackgroundTransparency = 1,
        Text = "Captured activity over time",
        TextColor3 = Theme.TextSecondary,
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = graphPanel,
    })

    -- Legend Row
    local legendRow = createInstance("Frame", {
        Size = UDim2.new(1, -24, 0, 18),
        Position = UDim2.fromOffset(12, 28),
        BackgroundTransparency = 1,
        Parent = graphPanel,
    })
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 16),
        Parent = legendRow,
    })

    for _, s in ipairs(self.SeriesList) do
        local item = createInstance("Frame", {
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.fromOffset(0, 18),
            BackgroundTransparency = 1,
            Parent = legendRow,
        })
        createInstance("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            Parent = item,
        })
        createInstance("Frame", {
            Size = UDim2.fromOffset(7, 7),
            BackgroundColor3 = s.Color,
            BorderSizePixel = 0,
            Parent = item,
        }, {
            createInstance("UICorner", { CornerRadius = UDim.new(1, 0) }),
        })
        local lbl = createInstance("TextLabel", {
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.fromOffset(0, 16),
            BackgroundTransparency = 1,
            Text = s.Label .. "  0",
            TextColor3 = Theme.TextPrimary,
            Font = Enum.Font.GothamMedium,
            TextSize = 11,
            Parent = item,
        })
        self._seriesLegendLabels[s.Key] = lbl
    end

    -- Graph Plot Canvas
    local plotArea = createInstance("Frame", {
        Name = "PlotArea",
        Size = UDim2.new(1, -44, 0, 68),
        Position = UDim2.fromOffset(34, 52),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Parent = graphPanel,
    })
    self.PlotArea = plotArea

    -- Y-Axis Labels Container
    local yAxis = createInstance("Frame", {
        Name = "YAxis",
        Size = UDim2.fromOffset(28, 68),
        Position = UDim2.fromOffset(4, 52),
        BackgroundTransparency = 1,
        Parent = graphPanel,
    })
    self.YAxis = yAxis

    -- 4C. Log Table Container (Below Graph)
    local tableContainer = createInstance("Frame", {
        Name = "TableContainer",
        Size = UDim2.new(1, -20, 1, -198),
        Position = UDim2.fromOffset(10, 190),
        BackgroundColor3 = Theme.BgPanel,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Parent = content,
    })
    addCorner(tableContainer, 6)
    addStroke(tableContainer, Theme.BorderSubtle, 1)
    self.TableContainer = tableContainer

    -- Table Column Header (28px)
    local tableHeader = createInstance("Frame", {
        Name = "TableHeader",
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundColor3 = Theme.BgSurface,
        BorderSizePixel = 0,
        Parent = tableContainer,
    })
    createInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = Theme.Border,
        BorderSizePixel = 0,
        Parent = tableHeader,
    })

    local columns = {
        { Title = "Timestamp", XScale = 0.04, WScale = 0.22 },
        { Title = "Type", XScale = 0.26, WScale = 0.11 },
        { Title = "Host / Source", XScale = 0.37, WScale = 0.18 },
        { Title = "Path / File", XScale = 0.55, WScale = 0.23 },
        { Title = "Status / Size", XScale = 0.78, WScale = 0.12 },
        { Title = "Extra", XScale = 0.90, WScale = 0.10 },
    }
    for _, col in ipairs(columns) do
        createInstance("TextLabel", {
            Size = UDim2.new(col.WScale, -6, 1, 0),
            Position = UDim2.new(col.XScale, 4, 0, 0),
            BackgroundTransparency = 1,
            Text = col.Title,
            TextColor3 = Theme.TextSecondary,
            Font = Enum.Font.GothamMedium,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Parent = tableHeader,
        })
    end

    -- Log Rows ScrollingFrame
    local logScroll = createInstance("ScrollingFrame", {
        Name = "LogScroll",
        Size = UDim2.new(1, 0, 1, -28),
        Position = UDim2.fromOffset(0, 28),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = Theme.Border,
        CanvasSize = UDim2.fromOffset(0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Parent = tableContainer,
    })
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        Padding = UDim.new(0, 0),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = logScroll,
    })
    self.LogScroll = logScroll

    -- Resize Handle (Bottom-Right Corner)
    local resizeHandle = createInstance("TextButton", {
        Name = "ResizeHandle",
        Size = UDim2.fromOffset(16, 16),
        Position = UDim2.new(1, -16, 1, -16),
        BackgroundTransparency = 1,
        Text = "//",
        TextColor3 = Theme.TextMuted,
        Font = Enum.Font.Code,
        TextSize = 10,
        ZIndex = 10,
        Parent = main,
    })
    self.ResizeHandle = resizeHandle

    -- Default built-in Quick Filters section in Sidebar
    local quickSection = self:AddSidebarSection("Quick Filters", true)
    quickSection:AddButton("All Events", nil, function()
        self:SetCategoryFilter("ALL")
    end)
    quickSection:AddButton("HTTP Requests", nil, function()
        self:SetCategoryFilter("HTTP")
    end)
    quickSection:AddButton("File Data", nil, function()
        self:SetCategoryFilter("Files")
    end)
    quickSection:AddButton("Remotes", nil, function()
        self:SetCategoryFilter("Remotes")
    end)
    quickSection:AddButton("Loadstring", nil, function()
        self:SetCategoryFilter("Loadstring")
    end)

    local logToggleSection = self:AddSidebarSection("Log Toggles", true)
    local logToggleDefs = {
        { Category = "HTTP", Label = "HTTP Log" },
        { Category = "Remotes", Label = "Remote Log" },
        { Category = "Files", Label = "File Log" },
        { Category = "Loadstring", Label = "Loadstring Log" },
    }
    for _, def in ipairs(logToggleDefs) do
        local _, updateState = logToggleSection:AddToggle(def.Label, self:IsLogEnabled(def.Category), function()
            self:ToggleLog(def.Category)
        end)
        self._logToggleControls[def.Category] = updateState
    end

    local utilitiesSection = self:AddSidebarSection("Utilities", true)
    local _, updateAntiAfkState = utilitiesSection:AddToggle("Anti AFK", self.AntiAfkEnabled, function()
        self:ToggleAntiAfk()
    end)
    self._antiAfkToggleControl = updateAntiAfkState

    local saveConfigBtn: TextButton
    saveConfigBtn = utilitiesSection:AddButton("Save Config", "JSON", function()
        local saved = self:SaveConfig()
        local badge = saveConfigBtn:FindFirstChild("Badge")
        if badge and badge:IsA("TextLabel") then
            badge.Text = saved and "Saved" or "No FS"
            badge.TextColor3 = saved and Theme.Green or Theme.Yellow
            task.delay(1.1, function()
                if badge.Parent then
                    badge.Text = "JSON"
                    badge.TextColor3 = Theme.Cyan
                end
            end)
        end
    end)

    self.FilesSidebarSection = self:AddSidebarSection("Captured Files", true)
end

-- ============================================================================
-- INTERACTION & EVENT BINDING
-- ============================================================================
function CloudSpyUI:_bindStudioHttpLogs()
    if not RunService:IsStudio() or not RunService:IsClient() then
        return
    end

    local watcher: RBXScriptConnection
    local function bind(instance: Instance)
        if instance.Name ~= STUDIO_HTTP_LOG_EVENT or not instance:IsA("RemoteEvent") then
            return
        end

        watcher:Disconnect()
        local connection = instance.OnClientEvent:Connect(function(log)
            self:AddLog(log)
        end)
        table.insert(self._connections, connection)
    end

    watcher = ReplicatedStorage.ChildAdded:Connect(bind)
    table.insert(self._connections, watcher)
    local existing = ReplicatedStorage:FindFirstChild(STUDIO_HTTP_LOG_EVENT)
    if existing then
        bind(existing)
    end
end

function CloudSpyUI:_bindEvents()
    -- Dragging via TopBar
    local dragging = false
    local dragStart = Vector2.zero
    local startPos = self.MainWindow.Position

    table.insert(self._connections, self.TopBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = Vector2.new(input.Position.X, input.Position.Y)
            startPos = self.MainWindow.Position
        end
    end))

    -- Resizing via ResizeHandle
    local resizing = false
    local resizeStart = Vector2.zero
    local startSize = self.MainWindow.Size

    table.insert(self._connections, self.ResizeHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            resizing = true
            resizeStart = Vector2.new(input.Position.X, input.Position.Y)
            startSize = self.MainWindow.Size
        end
    end))

    table.insert(self._connections, UserInputService.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            if dragging then
                local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
                self.MainWindow.Position = UDim2.new(
                    startPos.X.Scale,
                    startPos.X.Offset + delta.X,
                    startPos.Y.Scale,
                    startPos.Y.Offset + delta.Y
                )
            elseif resizing then
                local delta = Vector2.new(input.Position.X, input.Position.Y) - resizeStart
                local newW = math.max(640, startSize.X.Offset + delta.X)
                local newH = math.max(360, startSize.Y.Offset + delta.Y)
                self.MainWindow.Size = UDim2.fromOffset(newW, newH)
                self:_renderGraph()
            end
        end
    end))

    table.insert(self._connections, UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
            resizing = false
        end
    end))

    -- Toggle Keybind
    table.insert(self._connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if not gameProcessed and input.KeyCode == self.ToggleKey then
            self:Toggle()
        end
    end))

    -- Header Buttons
    self.PauseBtn.MouseButton1Click:Connect(function()
        self:SetPaused(not self.Paused)
    end)

    self.ClearBtn.MouseButton1Click:Connect(function()
        self:Clear()
    end)

    self.GraphToggleBtn.MouseButton1Click:Connect(function()
        self.GraphOpen = not self.GraphOpen
        self:_updateLayout()
        if self.AutoSaveConfig then
            self:SaveConfig()
        end
    end)

    self.MinBtn.MouseButton1Click:Connect(function()
        self:SetMinimized(true)
    end)

    self.ReopenButton.MouseButton1Click:Connect(function()
        self:SetMinimized(false)
    end)

    self.CloseBtn.MouseButton1Click:Connect(function()
        self:Destroy()
    end)

    -- Sidebar toggle
    self.SidebarToggleBtn.MouseButton1Click:Connect(function()
        self.SidebarOpen = not self.SidebarOpen
        self:_updateLayout()
        if self.AutoSaveConfig then
            self:SaveConfig()
        end
    end)

    -- Reset Filter pill
    self.FilterBadgeBtn.MouseButton1Click:Connect(function()
        self:SetCategoryFilter("ALL")
    end)

    -- Search Inputs
    self.SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
        self.SearchQuery = string.lower(self.SearchBox.Text)
        self:_applyFilters()
    end)

    self.SidebarSearchBox:GetPropertyChangedSignal("Text"):Connect(function()
        self.SidebarSearchQuery = string.lower(self.SidebarSearchBox.Text)
        self:_applySidebarFilter()
    end)

    -- Live Graph Time Buckets
    table.insert(self._connections, RunService.Heartbeat:Connect(function(dt)
        if self.Destroyed or self.Paused then
            return
        end
        self._graphElapsed += dt
        if self._graphElapsed >= self.GraphInterval then
            self._graphElapsed = 0
            for _, s in ipairs(self.SeriesList) do
                local arr = self._seriesBuckets[s.Key]
                table.remove(arr, 1)
                table.insert(arr, 0)
            end
            self:_renderGraph()
        end
    end))
end

function CloudSpyUI:_updateLayout()
    local sideW = self.SidebarOpen and 185 or 0
    self.Sidebar.Visible = self.SidebarOpen
    self.Sidebar.Size = UDim2.new(0, sideW, 1, 0)
    self.ContentArea.Size = UDim2.new(1, -sideW, 1, 0)
    self.ContentArea.Position = UDim2.fromOffset(sideW, 0)

    self.GraphPanel.Visible = self.GraphOpen
    if self.GraphOpen then
        self.TableContainer.Size = UDim2.new(1, -20, 1, -198)
        self.TableContainer.Position = UDim2.fromOffset(10, 190)
        self:_renderGraph()
    else
        self.TableContainer.Size = UDim2.new(1, -20, 1, -58)
        self.TableContainer.Position = UDim2.fromOffset(10, 50)
    end
end

-- ============================================================================
-- LIVE GRAPH RENDERER (Pure Luau Vector Lines)
-- ============================================================================
function CloudSpyUI:_renderGraph()
    if self.Destroyed or not self.GraphOpen then
        return
    end

    for _, child in ipairs(self.PlotArea:GetChildren()) do
        child:Destroy()
    end
    for _, child in ipairs(self.YAxis:GetChildren()) do
        child:Destroy()
    end

    local plotW = self.PlotArea.AbsoluteSize.X
    local plotH = self.PlotArea.AbsoluteSize.Y
    if plotW < 20 or plotH < 20 then
        plotW = 640
        plotH = 68
    end

    -- Determine dynamic Y max
    local maxVal = 4
    for _, s in ipairs(self.SeriesList) do
        local arr = self._seriesBuckets[s.Key]
        for _, v in ipairs(arr) do
            if v > maxVal then
                maxVal = v
            end
        end
    end
    maxVal = math.ceil(maxVal / 4) * 4

    -- Horizontal grid lines + Y axis ticks
    local steps = 3
    for i = 0, steps do
        local ratio = i / steps
        local yPx = math.floor(ratio * (plotH - 6)) + 3
        local tickVal = math.floor(maxVal * (1 - ratio) + 0.5)

        createInstance("Frame", {
            Size = UDim2.new(1, 0, 0, 1),
            Position = UDim2.fromOffset(0, yPx),
            BackgroundColor3 = Theme.BorderSubtle,
            BorderSizePixel = 0,
            ZIndex = 1,
            Parent = self.PlotArea,
        })

        createInstance("TextLabel", {
            Size = UDim2.fromOffset(24, 12),
            Position = UDim2.fromOffset(0, yPx - 6),
            BackgroundTransparency = 1,
            Text = tostring(tickVal),
            TextColor3 = Theme.TextMuted,
            Font = Enum.Font.Code,
            TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Right,
            Parent = self.YAxis,
        })
    end

    -- Draw series line segments
    local count = self.GraphBuckets
    local stepX = plotW / math.max(1, count - 1)

    for seriesIdx, s in ipairs(self.SeriesList) do
        local arr = self._seriesBuckets[s.Key]
        for i = 1, count - 1 do
            local v1 = arr[i] or 0
            local v2 = arr[i + 1] or 0
            local x1 = (i - 1) * stepX
            local x2 = i * stepX
            local y1 = (plotH - 4) - (v1 / maxVal) * (plotH - 8)
            local y2 = (plotH - 4) - (v2 / maxVal) * (plotH - 8)

            local dx = x2 - x1
            local dy = y2 - y1
            local dist = math.sqrt(dx * dx + dy * dy)
            local angle = math.deg(math.atan2(dy, dx))

            createInstance("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Size = UDim2.fromOffset(math.max(1, dist + 0.8), 1.8),
                Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2),
                Rotation = angle,
                BackgroundColor3 = s.Color,
                BorderSizePixel = 0,
                ZIndex = 2 + seriesIdx,
                Parent = self.PlotArea,
            })
        end
    end
end

function CloudSpyUI:PushGraphPoint(seriesKey: string, delta: number?)
    local inc = delta or 1
    local arr = self._seriesBuckets[seriesKey]
    if not arr then
        return
    end
    arr[#arr] = (arr[#arr] or 0) + inc
    self._seriesTotals[seriesKey] = (self._seriesTotals[seriesKey] or 0) + inc

    local lbl = self._seriesLegendLabels[seriesKey]
    if lbl then
        for _, s in ipairs(self.SeriesList) do
            if s.Key == seriesKey then
                lbl.Text = string.format("%s  %d", s.Label, self._seriesTotals[seriesKey])
                break
            end
        end
    end
    self:_renderGraph()
end

-- ============================================================================
-- SIDEBAR API (Collapsible Sections & Custom Frame Buttons)
-- ============================================================================
function CloudSpyUI:AddSidebarSection(title: string, defaultOpen: boolean?)
    local isOpen = if defaultOpen == nil then true else defaultOpen
    local order = #self._sidebarSections + 1

    local container = createInstance("Frame", {
        Name = "Section_" .. title,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        LayoutOrder = order,
        Parent = self.SidebarScroll,
    })
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        Padding = UDim.new(0, 2),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = container,
    })

    local headerBtn = createInstance("TextButton", {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundTransparency = 1,
        Text = (isOpen and "v  " or ">  ") .. title,
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 0,
        Parent = container,
    })
    addPadding(headerBtn, 0, 4, 0, 4)

    local itemsHolder = createInstance("Frame", {
        Name = "Items",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Visible = isOpen,
        LayoutOrder = 1,
        Parent = container,
    })
    addPadding(itemsHolder, 0, 0, 4, 10)
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        Padding = UDim.new(0, 2),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = itemsHolder,
    })

    -- Subtle divider
    createInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Theme.BorderSubtle,
        BorderSizePixel = 0,
        LayoutOrder = 2,
        Parent = container,
    })

    headerBtn.MouseButton1Click:Connect(function()
        isOpen = not isOpen
        itemsHolder.Visible = isOpen
        headerBtn.Text = (isOpen and "v  " or ">  ") .. title
    end)

    local sectionObj = {
        Title = title,
        Container = container,
        ItemsHolder = itemsHolder,
        Buttons = {} :: { { Label: string, Button: TextButton } },
    }

    local function createRowButton(label: string, badgeText: string?, callback: (() -> ())?): (TextButton, TextLabel, TextLabel?)
        local btn = createInstance("TextButton", {
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundColor3 = Theme.BgPanel,
            Text = "",
            AutoButtonColor = false,
            Parent = itemsHolder,
        })
        addCorner(btn, 4)

        local titleLabel = createInstance("TextLabel", {
            Size = UDim2.new(1, badgeText and -48 or -8, 1, 0),
            Position = UDim2.fromOffset(6, 0),
            BackgroundTransparency = 1,
            Text = label,
            TextColor3 = Theme.TextSecondary,
            Font = Enum.Font.Gotham,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Parent = btn,
        })

        local badge: TextLabel? = nil
        if badgeText then
            local pill = createInstance("TextLabel", {
                Name = "Badge",
                Size = UDim2.fromOffset(42, 16),
                Position = UDim2.new(1, -44, 0.5, -8),
                BackgroundColor3 = Theme.BgSurface,
                Text = badgeText,
                TextColor3 = Theme.Cyan,
                Font = Enum.Font.Code,
                TextSize = 9,
                Parent = btn,
            })
            addCorner(pill, 3)
            badge = pill
        end

        btn.MouseEnter:Connect(function()
            btn.BackgroundColor3 = Theme.BgHover
        end)
        btn.MouseLeave:Connect(function()
            btn.BackgroundColor3 = Theme.BgPanel
        end)
        btn.MouseButton1Click:Connect(function()
            if callback then
                task.spawn(callback)
            end
        end)

        table.insert(sectionObj.Buttons, { Label = string.lower(label), Button = btn })
        return btn, titleLabel, badge
    end

    function sectionObj:AddButton(label: string, badgeText: string?, callback: (() -> ())?)
        local btn = createRowButton(label, badgeText, callback)
        return btn
    end

    function sectionObj:AddToggle(label: string, initialState: boolean, callback: (() -> ())?): (TextButton, (enabled: boolean) -> ())
        local btn, titleLabel, badge = createRowButton(label, initialState and "ON" or "OFF", callback)
        local badgeStroke = if badge then addStroke(badge, Theme.Border, 1) else nil

        local function setState(enabled: boolean)
            titleLabel.TextColor3 = enabled and Theme.TextPrimary or Theme.TextMuted
            if badge then
                badge.Text = enabled and "ON" or "OFF"
                badge.TextColor3 = enabled and Theme.Green or Theme.Red
                badge.BackgroundColor3 = enabled and Theme.BgSelected or Theme.BgSurface
            end
            if badgeStroke then
                badgeStroke.Color = enabled and Theme.Green or Theme.Border
            end
        end

        setState(initialState)
        return btn, setState
    end

    table.insert(self._sidebarSections, sectionObj)
    return sectionObj
end

function CloudSpyUI:_applySidebarFilter()
    local q = self.SidebarSearchQuery
    for _, sec in ipairs(self._sidebarSections) do
        local anyVisible = false
        for _, item in ipairs(sec.Buttons) do
            local match = (q == "") or (string.find(item.Label, q, 1, true) ~= nil)
            item.Button.Visible = match
            if match then
                anyVisible = true
            end
        end
        local titleMatch = (q == "") or (string.find(string.lower(sec.Title), q, 1, true) ~= nil)
        sec.Container.Visible = anyVisible or titleMatch
    end
end

-- ============================================================================
-- LOG ROW API (Main Spy Entry / Clickable Frame Button + Expandable Inspector)
-- ============================================================================
export type ActionButtonDef = {
    Text: string,
    Color: Color3?,
    Callback: (rowHandle: any) -> (),
}

export type LogConfig = {
    Category: string?,
    Series: string?,
    AccentColor: Color3?,
    Timestamp: string?,
    Method: string?,
    Host: string?,
    Path: string?,
    Status: string?,
    Extra: string?,
    Data: string?,
    Code: string?,
    Metadata: { [string]: any }?,
    Actions: { ActionButtonDef }?,
    OnClick: ((rowHandle: any) -> ())?,
}

local HTTP_GET_SYNC_WINDOW_SECONDS = 1

local function normalizeHttpGetSource(source: unknown): string?
    if source == "game.HttpGet" or source == "game:HttpGet" then
        return "game:HttpGet"
    elseif source == "HttpGet" then
        return "HttpGet"
    end
    return nil
end

local function getHttpGetCallSignature(source: string, code: string): string?
    -- Some records also include the full argument list in their code text.
    local prefix = "local response = " .. source .. "("
    if string.sub(code, 1, #prefix) ~= prefix then
        return nil
    end
    return string.sub(code, #prefix + 1)
end

local function sameHttpGetMetadata(first: { [string]: any }, second: { [string]: any }): boolean
    for key, value in pairs(first) do
        if key ~= "Source" and key ~= "DurationMs" and second[key] ~= value then
            return false
        end
    end
    for key in pairs(second) do
        if key ~= "Source" and key ~= "DurationMs" and first[key] == nil then
            return false
        end
    end
    return true
end

function CloudSpyUI:AddLog(config: LogConfig)
    if self.Destroyed or self.Paused then
        return nil
    end

    local category = config.Category or "HTTP"
    if not self:IsLogEnabled(category) then
        return nil
    end

    local seriesKey = config.Series or "Origin"
    local method = string.upper(config.Method or "GET")
    local host = config.Host or "local"
    local path = config.Path or "/"
    local status = config.Status or "200 OK"
    local extra = config.Extra or "-"
    local timestamp = config.Timestamp or getTimestamp()
    local dataText = config.Data or ""
    local codeText = config.Code or ""

    local httpGetReceivedAt: number? = nil
    local metadata = config.Metadata
    if category == "HTTP" and method == "GET" and metadata and type(metadata.URL) == "string"
        and metadata.URL ~= "" and not config.Actions and not config.OnClick then
        local source = normalizeHttpGetSource(metadata.Source)
        if source then
            local callSignature = getHttpGetCallSignature(metadata.Source, codeText)
            -- Adapt Cobalt's log creation time and FIFO order to pair displayed records.
            local now = os.clock()
            httpGetReceivedAt = now
            for _, row in ipairs(self._rows :: { any }) do
                local receivedAt = row._httpGetReceivedAt
                if not receivedAt or now - receivedAt > HTTP_GET_SYNC_WINDOW_SECONDS then
                    continue
                end

                local previous = row.Metadata
                local previousSource = if previous then normalizeHttpGetSource(previous.Source) else nil
                if previousSource and previousSource ~= source and previous.URL == metadata.URL
                    and row.Series == seriesKey and row.Host == host and row.Path == path
                    and row.Status == status and row.Data == dataText and sameHttpGetMetadata(previous, metadata) then
                    local previousSignature = getHttpGetCallSignature(previous.Source, row.Code)
                    if not callSignature or not previousSignature or previousSignature == callSignature then
                        row:_markHttpGetPair(previousSource, source)
                        return row
                    end
                end
            end
        end
    end

    local methodColor = METHOD_COLORS[method] or Theme.Blue
    local statusColor = resolveStatusColor(status, Theme.TextSecondary)
    local accentColor = config.AccentColor or methodColor

    -- Enforce MaxLogs cap (remove oldest)
    if #self._rows >= self.MaxLogs then
        local oldest = table.remove(self._rows, 1)
        if oldest and oldest.Container then
            oldest.Container:Destroy()
        end
    end

    -- Negative LayoutOrder so newest rows appear at the top (like Cloudflare Logs)
    self._rowOrderCounter += 1
    local layoutOrder = -self._rowOrderCounter

    -- Outer wrapper (auto-expands when detail drawer opens)
    local rowContainer = createInstance("Frame", {
        Name = "LogRow_" .. tostring(self._rowOrderCounter),
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        LayoutOrder = layoutOrder,
        Parent = self.LogScroll,
    })
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = rowContainer,
    })

    -- Main clickable Row Button (32px)
    local rowBtn = createInstance("TextButton", {
        Name = "RowButton",
        Size = UDim2.new(1, 0, 0, 32),
        BackgroundColor3 = Theme.BgPanel,
        Text = "",
        AutoButtonColor = false,
        LayoutOrder = 1,
        Parent = rowContainer,
    })
    createInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = Theme.BorderSubtle,
        BorderSizePixel = 0,
        Parent = rowBtn,
    })

    -- Chevron
    local chevron = createInstance("TextLabel", {
        Size = UDim2.fromOffset(18, 32),
        Position = UDim2.fromOffset(4, 0),
        BackgroundTransparency = 1,
        Text = ">",
        TextColor3 = Theme.TextMuted,
        Font = Enum.Font.Code,
        TextSize = 11,
        Parent = rowBtn,
    })

    -- Colored vertical accent pill (Cloudflare signature bar)
    local accentBar = createInstance("Frame", {
        Size = UDim2.fromOffset(3, 18),
        Position = UDim2.fromOffset(22, 7),
        BackgroundColor3 = accentColor,
        BorderSizePixel = 0,
        Parent = rowBtn,
    })
    addCorner(accentBar, 2)

    -- Column 1: Timestamp
    createInstance("TextLabel", {
        Size = UDim2.new(0.22, -6, 1, 0),
        Position = UDim2.new(0.04, 4, 0, 0),
        BackgroundTransparency = 1,
        Text = timestamp,
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = rowBtn,
    })

    -- Column 2: Method / Type Pill
    local methodPill = createInstance("TextLabel", {
        Size = UDim2.new(0.09, 0, 0, 20),
        Position = UDim2.new(0.26, 4, 0.5, -10),
        BackgroundColor3 = Theme.BgSurface,
        Text = method,
        TextColor3 = methodColor,
        Font = Enum.Font.Code,
        TextSize = 10,
        Parent = rowBtn,
    })
    addCorner(methodPill, 10)
    addStroke(methodPill, Theme.Border, 1)

    -- Column 3: Host / Source
    local hostLabel = createInstance("TextLabel", {
        Size = UDim2.new(0.18, -8, 1, 0),
        Position = UDim2.new(0.37, 4, 0, 0),
        BackgroundTransparency = 1,
        Text = host,
        TextColor3 = Theme.TextSecondary,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = rowBtn,
    })

    -- Column 4: Path / File
    local pathLabel = createInstance("TextLabel", {
        Size = UDim2.new(0.23, -8, 1, 0),
        Position = UDim2.new(0.55, 4, 0, 0),
        BackgroundTransparency = 1,
        Text = path,
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = rowBtn,
    })

    -- Column 5: Status / Size Pill
    local statusPill = createInstance("TextLabel", {
        Size = UDim2.new(0.105, 0, 0, 20),
        Position = UDim2.new(0.78, 4, 0.5, -10),
        BackgroundColor3 = Theme.BgSurface,
        Text = status,
        TextColor3 = statusColor,
        Font = Enum.Font.Code,
        TextSize = 10,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = rowBtn,
    })
    addCorner(statusPill, 10)
    addStroke(statusPill, Theme.Border, 1)

    -- Column 6: Extra
    local extraLabel = createInstance("TextLabel", {
        Size = UDim2.new(0.10, -6, 1, 0),
        Position = UDim2.new(0.90, 4, 0, 0),
        BackgroundTransparency = 1,
        Text = extra,
        TextColor3 = Theme.TextMuted,
        Font = Enum.Font.Code,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = rowBtn,
    })

    -- ------------------------------------------------------------------------
    -- EXPANDABLE DETAIL INSPECTOR DRAWER (Hidden until clicked)
    -- ------------------------------------------------------------------------
    local drawer = createInstance("Frame", {
        Name = "DetailDrawer",
        Size = UDim2.new(1, 0, 0, 178),
        BackgroundColor3 = Theme.BgCode,
        BorderSizePixel = 0,
        Visible = false,
        LayoutOrder = 2,
        Parent = rowContainer,
    })
    createInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = Theme.Border,
        BorderSizePixel = 0,
        Parent = drawer,
    })
    addPadding(drawer, 8, 12, 8, 28)

    -- Drawer Top Bar (Tabs + Action Buttons)
    local drawerTop = createInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        Parent = drawer,
    })

    local tabBar = createInstance("Frame", {
        Size = UDim2.new(0.5, 0, 1, 0),
        BackgroundTransparency = 1,
        Parent = drawerTop,
    })
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 6),
        Parent = tabBar,
    })

    local actionBar = createInstance("Frame", {
        Size = UDim2.new(0.5, 0, 1, 0),
        Position = UDim2.new(0.5, 0, 0, 0),
        BackgroundTransparency = 1,
        Parent = drawerTop,
    })
    createInstance("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding = UDim.new(0, 6),
        Parent = actionBar,
    })

    -- Code / Data Scrollable Viewer
    local codeScroll = createInstance("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, -32),
        Position = UDim2.fromOffset(0, 30),
        BackgroundColor3 = Theme.BgDeep,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = Theme.Border,
        CanvasSize = UDim2.fromOffset(0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.XY,
        Parent = drawer,
    })
    addCorner(codeScroll, 5)
    addStroke(codeScroll, Theme.BorderSubtle, 1)
    addPadding(codeScroll, 6, 8, 6, 8)

    local viewerBox = createInstance("TextBox", {
        Size = UDim2.new(1, 0, 0, 120),
        AutomaticSize = Enum.AutomaticSize.XY,
        BackgroundTransparency = 1,
        Text = logPreview(dataText ~= "" and dataText or codeText),
        TextColor3 = Theme.TextPrimary,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        MultiLine = true,
        TextEditable = false,
        ClearTextOnFocus = false,
        Parent = codeScroll,
    })

    -- Row Handle Object
    local rowHandle = {
        Category = category,
        Series = seriesKey,
        Method = method,
        Host = host,
        Path = path,
        Status = status,
        Extra = extra,
        Data = dataText,
        Code = codeText,
        Metadata = config.Metadata,
        _httpGetReceivedAt = httpGetReceivedAt,
        Expanded = false,
        ActiveTab = "Data",
        Container = rowContainer,
        RowButton = rowBtn,
        Drawer = drawer,
    }

    local function updateSearchHaystack()
        rowHandle._searchText = string.lower(table.concat({
            rowHandle.Category,
            rowHandle.Method,
            rowHandle.Host,
            rowHandle.Path,
            rowHandle.Status,
            rowHandle.Extra,
            if rowHandle.Extra ~= extra then extra else "",
            string.sub(rowHandle.Data, 1, 512),
        }, " "))
    end
    updateSearchHaystack()

    local tabButtons: { [string]: TextButton } = {}
    local function activeViewText(): string
        if rowHandle.ActiveTab == "Data" then
            return rowHandle.Data ~= "" and rowHandle.Data or "-- Empty data --"
        elseif rowHandle.ActiveTab == "Code" then
            return rowHandle.Code ~= "" and rowHandle.Code or "-- No generated code --"
        end
        return formatMetadata(rowHandle.Metadata)
    end

    local function setActiveTab(tabName: string)
        rowHandle.ActiveTab = tabName
        for name, btn in pairs(tabButtons) do
            btn.BackgroundColor3 = (name == tabName) and Theme.BgHover or Theme.BgSurface
            btn.TextColor3 = (name == tabName) and Theme.TextPrimary or Theme.TextSecondary
        end
        viewerBox.Text = logPreview(activeViewText())
    end

    local function makeTab(name: string, label: string)
        local btn = createInstance("TextButton", {
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.fromOffset(0, 22),
            BackgroundColor3 = Theme.BgSurface,
            Text = "  " .. label .. "  ",
            TextColor3 = Theme.TextSecondary,
            Font = Enum.Font.GothamMedium,
            TextSize = 10,
            AutoButtonColor = false,
            Parent = tabBar,
        })
        addCorner(btn, 4)
        addStroke(btn, Theme.Border, 1)
        btn.MouseButton1Click:Connect(function()
            setActiveTab(name)
        end)
        tabButtons[name] = btn
    end

    makeTab("Data", "File / Data")
    makeTab("Code", "Spy Code")
    makeTab("Meta", "Metadata")
    local initialTab = if dataText ~= "" then "Data"
        elseif category == "Remotes" and codeText == "" and config.Metadata then "Meta"
        else "Code"
    setActiveTab(initialTab)

    local function makeDrawerAction(label: string, color: Color3?, onClick: (btn: TextButton) -> ())
        local btn = createInstance("TextButton", {
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.fromOffset(0, 22),
            BackgroundColor3 = Theme.BgSurface,
            Text = "  " .. label .. "  ",
            TextColor3 = color or Theme.TextPrimary,
            Font = Enum.Font.GothamMedium,
            TextSize = 10,
            AutoButtonColor = false,
            Parent = actionBar,
        })
        addCorner(btn, 4)
        addStroke(btn, Theme.Border, 1)
        btn.MouseEnter:Connect(function()
            btn.BackgroundColor3 = Theme.BgHover
        end)
        btn.MouseLeave:Connect(function()
            btn.BackgroundColor3 = Theme.BgSurface
        end)
        btn.MouseButton1Click:Connect(function()
            onClick(btn)
        end)
        return btn
    end

    -- Built-in Copy Active View button
    makeDrawerAction("Copy", Theme.Cyan, function(btn)
        local ok = copyToClipboard(activeViewText())
        local prev = btn.Text
        btn.Text = ok and "  Copied!  " or "  No Clipboard  "
        task.delay(1.1, function()
            if btn.Parent then
                btn.Text = prev
            end
        end)
    end)

    -- Custom user-defined action buttons
    if config.Actions then
        for _, act in ipairs(config.Actions) do
            makeDrawerAction(act.Text, act.Color, function()
                task.spawn(act.Callback, rowHandle)
            end)
        end
    end

    -- Row Handle Methods
    function rowHandle:Expand()
        self.Expanded = true
        drawer.Visible = true
        chevron.Text = "v"
        chevron.TextColor3 = Theme.TextPrimary
        rowBtn.BackgroundColor3 = Theme.BgSelected
    end

    function rowHandle:Collapse()
        self.Expanded = false
        drawer.Visible = false
        chevron.Text = ">"
        chevron.TextColor3 = Theme.TextMuted
        rowBtn.BackgroundColor3 = Theme.BgPanel
    end

    function rowHandle:Toggle()
        if self.Expanded then
            self:Collapse()
        else
            self:Expand()
        end
    end

    function rowHandle:SetData(newData: string)
        self.Data = newData
        updateSearchHaystack()
        if self.ActiveTab == "Data" then
            viewerBox.Text = logPreview(newData)
        end
    end

    function rowHandle:SetCode(newCode: string)
        self.Code = newCode
        if self.ActiveTab == "Code" then
            viewerBox.Text = logPreview(newCode)
        end
    end

    function rowHandle:SetStatus(newStatus: string, newColor: Color3?)
        self.Status = newStatus
        statusPill.Text = newStatus
        statusPill.TextColor3 = newColor or resolveStatusColor(newStatus, Theme.TextSecondary)
        updateSearchHaystack()
    end

    function rowHandle:SetExtra(newExtra: string)
        self.Extra = newExtra
        extraLabel.Text = newExtra
        updateSearchHaystack()
    end

    function rowHandle:SetMetadata(newMeta: { [string]: any }?)
        self.Metadata = newMeta
        if self.ActiveTab == "Meta" then
            viewerBox.Text = logPreview(formatMetadata(newMeta))
        end
    end

    local spyRef = self
    function rowHandle:_markHttpGetPair(firstSource: string, secondSource: string)
        local mergedMetadata = table.clone(self.Metadata :: { [string]: any })
        mergedMetadata.Sources = firstSource .. ", " .. secondSource
        self._httpGetReceivedAt = nil
        self:SetMetadata(mergedMetadata)
        self:SetExtra("2 sources")
        spyRef:_applySingleRowFilter(self)
        spyRef:_updateCountPill()
    end

    function rowHandle:Remove()
        for idx, r in ipairs(spyRef._rows) do
            if r == self then
                table.remove(spyRef._rows, idx)
                break
            end
        end
        rowContainer:Destroy()
        spyRef:_updateCountPill()
    end

    -- Hover & Click interactions
    rowBtn.MouseEnter:Connect(function()
        if not rowHandle.Expanded then
            rowBtn.BackgroundColor3 = Theme.BgHover
        end
    end)
    rowBtn.MouseLeave:Connect(function()
        if not rowHandle.Expanded then
            rowBtn.BackgroundColor3 = Theme.BgPanel
        end
    end)
    rowBtn.MouseButton1Click:Connect(function()
        rowHandle:Toggle()
        if config.OnClick then
            task.spawn(config.OnClick, rowHandle)
        end
    end)

    table.insert(self._rows, rowHandle)
    self:PushGraphPoint(seriesKey, 1)
    self:_applySingleRowFilter(rowHandle)
    self:_updateCountPill()

    return rowHandle
end

export type RemoteLogConfig = {
    Name: string,
    ClassName: "RemoteEvent" | "RemoteFunction" | "UnreliableRemoteEvent",
    Direction: "Incoming" | "Outgoing",
    ArgumentCount: number?,
    CallIndex: number?,
    Status: string?,
    Summary: string?,
    Timestamp: string?,
}

-- Accept diagnostics from the experience using Cobalt's direction and call-index fields.
function CloudSpyUI:AddRemoteLog(config: RemoteLogConfig)
    local count = config.ArgumentCount
    local status = config.Status or (if count ~= nil then tostring(count) .. " args" else "-")
    local entry: LogConfig = {
        Category = "Remotes",
        Series = "Mitigated",
        Timestamp = config.Timestamp,
        Method = if config.ClassName == "RemoteFunction" then "INVOKE" else "FIRE",
        Host = config.ClassName,
        Path = config.Name,
        Status = status,
        Extra = config.Direction,
        Data = config.Summary,
        Metadata = {
            Name = config.Name,
            ClassName = config.ClassName,
            Direction = config.Direction,
            ArgumentCount = count,
            CallIndex = config.CallIndex,
        },
    }
    return self:AddLog(entry)
end

-- ============================================================================
-- CONVENIENCE API: AddFileButton (Frame Button chứa dữ liệu file)
-- ============================================================================
export type FileButtonOptions = {
    Action: string?,        -- "FILE" | "READ" | "WRITE" | "APPEND"
    Host: string?,          -- Folder / Source label
    Extra: string?,         -- Caller / Note
    AddToSidebar: boolean?, -- Also add a quick-jump button in Sidebar -> Captured Files
    Actions: { ActionButtonDef }?,
    OnClick: ((rowHandle: any) -> ())?,
}

function CloudSpyUI:AddFileButton(filePath: string, fileContent: string, options: FileButtonOptions?)
    local opts = options or {}
    local action = string.upper(opts.Action or "FILE")
    local sizeStr = formatBytes(#fileContent)
    local folder, fileName = string.match(filePath, "^(.*[/\\])([^/\\]+)$")
    if not fileName then
        folder = "workspace/"
        fileName = filePath
    end

    local generatedCode = string.format(
        '-- Captured %s (%s)\nlocal content = [[\n%s\n]]\nwritefile(%q, content)',
        action,
        sizeStr,
        fileContent,
        filePath
    )

    local row = self:AddLog({
        Category = "Files",
        Series = "Cached",
        AccentColor = METHOD_COLORS[action] or Theme.Cyan,
        Method = action,
        Host = opts.Host or folder,
        Path = fileName,
        Status = sizeStr,
        Extra = opts.Extra or "FileSpy",
        Data = fileContent,
        Code = generatedCode,
        Metadata = {
            FullPath = filePath,
            FileName = fileName,
            Size = sizeStr,
            Bytes = #fileContent,
            Operation = action,
        },
        Actions = opts.Actions,
        OnClick = opts.OnClick,
    })

    if row and opts.AddToSidebar ~= false and self.FilesSidebarSection then
        self.FilesSidebarSection:AddButton(fileName, sizeStr, function()
            self:SetCategoryFilter("Files")
            row:Expand()
        end)
    end

    return row
end

-- ============================================================================
-- FILTERING & WINDOW CONTROLS
-- ============================================================================
function CloudSpyUI:_applySingleRowFilter(row: any)
    local catMatch = (self.ActiveFilterCategory == "ALL")
        or (string.lower(row.Category) == string.lower(self.ActiveFilterCategory))
    local queryMatch = (self.SearchQuery == "")
        or (string.find(row._searchText, self.SearchQuery, 1, true) ~= nil)
    row.Container.Visible = catMatch and queryMatch
end

function CloudSpyUI:_applyFilters()
    for _, row in ipairs(self._rows) do
        self:_applySingleRowFilter(row)
    end
    self:_updateCountPill()
end

function CloudSpyUI:_updateCountPill()
    local visibleCount = 0
    for _, row in ipairs(self._rows) do
        if row.Container.Visible then
            visibleCount += 1
        end
    end
    local stateText = self.Paused and "Paused" or "Live"
    self.CountPill.Text = string.format("%s • %d logs", stateText, visibleCount)
end

function CloudSpyUI:SetCategoryFilter(category: string, skipSave: boolean?)
    self.ActiveFilterCategory = category
    self.FilterBadgeBtn.Text = "Filter: " .. category
    self:_applyFilters()
    if not skipSave and self.AutoSaveConfig then
        self:SaveConfig()
    end
end

function CloudSpyUI:SetPaused(paused: boolean)
    self.Paused = paused
    self.PauseBtn.Text = paused and "Resume" or "Pause"
    self.PauseBtn.TextColor3 = paused and Theme.Green or Theme.Yellow
    self:_updateCountPill()
end

function CloudSpyUI:IsLogEnabled(category: string): boolean
    local key = normalizeLogCategory(category)
    return self.LogEnabled[key] ~= false
end

function CloudSpyUI:SetLogEnabled(category: string, enabled: boolean, skipSave: boolean?)
    local key = normalizeLogCategory(category)
    self.LogEnabled[key] = enabled
    local updateControl = self._logToggleControls[key]
    if updateControl then
        updateControl(enabled)
    end
    if not skipSave and self.AutoSaveConfig then
        self:SaveConfig()
    end
end

function CloudSpyUI:ToggleLog(category: string): boolean
    local nextState = not self:IsLogEnabled(category)
    self:SetLogEnabled(category, nextState)
    return nextState
end

function CloudSpyUI:IsAntiAfkEnabled(): boolean
    return self.AntiAfkEnabled
end

function CloudSpyUI:SetAntiAfkEnabled(enabled: boolean, skipSave: boolean?)
    self.AntiAfkEnabled = enabled
    if self._antiAfkCon then
        pcall(function()
            (self._antiAfkCon :: RBXScriptConnection):Disconnect()
        end)
        self._antiAfkCon = nil
    end

    if enabled then
        local function attachAntiAfk(speaker: Player)
            local getConnectionsFn = executorFunction("getconnections")
            if getConnectionsFn then
                local okConns, conns = pcall(getConnectionsFn, speaker.Idled)
                if okConns and type(conns) == "table" then
                    for _, c in pairs(conns) do
                        pcall(function()
                            c:Disable()
                        end) -- supposed to "pause" it
                        pcall(function()
                            c:Disconnect()
                        end) -- supposed to disconnect it
                    end
                end
            end

            pcall(function()
                if self._antiAfkCon then
                    (self._antiAfkCon :: RBXScriptConnection):Disconnect()
                end
            end)
            self._antiAfkCon = speaker.Idled:Connect(function()
                local okVim, VirtualInputManager = pcall(Instance.new :: any, "VirtualInputManager")
                if okVim and VirtualInputManager then
                    pcall(function()
                        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 0)
                        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 0)
                    end)
                    pcall(function()
                        VirtualInputManager:Destroy()
                    end)
                end
            end)
        end

        local speaker = Players.LocalPlayer
        if speaker then
            attachAntiAfk(speaker)
        else
            local lpConn: RBXScriptConnection
            lpConn = Players:GetPropertyChangedSignal("LocalPlayer"):Connect(function()
                local lp = Players.LocalPlayer
                if lp then
                    lpConn:Disconnect()
                    if not self.Destroyed and self.AntiAfkEnabled and not self._antiAfkCon then
                        attachAntiAfk(lp)
                    end
                end
            end)
            table.insert(self._connections, lpConn)
        end
    end

    if self._antiAfkToggleControl then
        self._antiAfkToggleControl(enabled)
    end
    if not skipSave and self.AutoSaveConfig then
        self:SaveConfig()
    end
end

function CloudSpyUI:ToggleAntiAfk(): boolean
    local nextState = not self.AntiAfkEnabled
    self:SetAntiAfkEnabled(nextState)
    return nextState
end

function CloudSpyUI:LoadConfig(): boolean
    local readFileFn = executorFunction("readfile")
    if type(readFileFn) ~= "function" then
        return false
    end
    local isFileFn = executorFunction("isfile")
    if type(isFileFn) == "function" then
        local okExists, exists = pcall(isFileFn, self.ConfigPath)
        if not okExists or not exists then
            return false
        end
    end

    local okRead, raw = pcall(readFileFn, self.ConfigPath)
    if not okRead or type(raw) ~= "string" or raw == "" then
        return false
    end

    local okDecode, decoded = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not okDecode or type(decoded) ~= "table" then
        return false
    end

    if type(decoded.LogEnabled) == "table" then
        for category, enabled in pairs(decoded.LogEnabled) do
            if type(category) == "string" and type(enabled) == "boolean" then
                self.LogEnabled[normalizeLogCategory(category)] = enabled
            end
        end
    end
    if type(decoded.AntiAfkEnabled) == "boolean" then
        self.AntiAfkEnabled = decoded.AntiAfkEnabled
    end
    if type(decoded.SidebarOpen) == "boolean" then
        self.SidebarOpen = decoded.SidebarOpen
    end
    if type(decoded.GraphOpen) == "boolean" then
        self.GraphOpen = decoded.GraphOpen
    end
    if type(decoded.ActiveFilterCategory) == "string" then
        self.ActiveFilterCategory = decoded.ActiveFilterCategory
    end

    return true
end

function CloudSpyUI:SaveConfig(): boolean
    local writeFileFn = executorFunction("writefile")
    if type(writeFileFn) ~= "function" then
        return false
    end

    ensureParentFolder(self.ConfigPath)

    local payload = {
        LogEnabled = self.LogEnabled,
        AntiAfkEnabled = self.AntiAfkEnabled,
        SidebarOpen = self.SidebarOpen,
        GraphOpen = self.GraphOpen,
        ActiveFilterCategory = self.ActiveFilterCategory,
    }

    local okEncode, encoded = pcall(function()
        return HttpService:JSONEncode(payload)
    end)
    if not okEncode or type(encoded) ~= "string" then
        return false
    end

    local okWrite = pcall(writeFileFn, self.ConfigPath, encoded)
    return okWrite
end

function CloudSpyUI:Clear()
    for _, row in ipairs(self._rows) do
        if row.Container then
            row.Container:Destroy()
        end
    end
    table.clear(self._rows)

    for _, s in ipairs(self.SeriesList) do
        self._seriesTotals[s.Key] = 0
        self._seriesBuckets[s.Key] = table.create(self.GraphBuckets, 0)
        local lbl = self._seriesLegendLabels[s.Key]
        if lbl then
            lbl.Text = s.Label .. "  0"
        end
    end
    self:_renderGraph()
    self:_updateCountPill()
end

function CloudSpyUI:_playLoadingScreen()
    if self.Destroyed or not self.MainWindow then
        return
    end

    self._isLoading = true
    self.TopBar.Visible = false
    self.Body.Visible = false

    local duration = math.max(0.1, tonumber(self.LoadingDuration) or 3)
    local imageId = tostring(self.LoadingImage or "rbxassetid://113425567808492")

    -- Render loading directly inside MainWindow (no separate GUI/window)
    local loadingView = createInstance("Frame", {
        Name = "LoadingView",
        Size = UDim2.fromScale(1, 1),
        Position = UDim2.fromScale(0, 0),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BorderSizePixel = 0,
        ZIndex = 50,
        Parent = self.MainWindow,
    })
    self.LoadingView = loadingView

    -- Centered logo image inside MainWindow
    local logoImage = createInstance("ImageLabel", {
        Name = "LogoImage",
        Size = UDim2.fromOffset(360, 360),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.43, 0),
        BackgroundTransparency = 1,
        Image = imageId,
        ScaleType = Enum.ScaleType.Fit,
        ZIndex = 51,
        Parent = loadingView,
    })

    -- Slim & long loading bar container below the logo
    local barContainer = createInstance("Frame", {
        Name = "BarContainer",
        Size = UDim2.new(0.72, 0, 0, 26),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.85, 0),
        BackgroundTransparency = 1,
        ZIndex = 51,
        Parent = loadingView,
    })

    local percentLabel = createInstance("TextLabel", {
        Name = "PercentLabel",
        Size = UDim2.new(0, 64, 0, 16),
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        Text = "0%",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 52,
        Parent = barContainer,
    })

    -- Slim (5px height), long (72% of MainWindow width) track with near-full UICorner
    local barTrack = createInstance("Frame", {
        Name = "ProgressTrack",
        Size = UDim2.new(1, 0, 0, 5),
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(36, 36, 40),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 52,
        Parent = barContainer,
    })
    createInstance("UICorner", {
        CornerRadius = UDim.new(0.45, 0),
        Parent = barTrack,
    })

    local barFill = createInstance("Frame", {
        Name = "ProgressFill",
        Size = UDim2.new(0, 0, 1, 0),
        Position = UDim2.new(0, 0, 0, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
        ZIndex = 53,
        Parent = barTrack,
    })
    createInstance("UICorner", {
        CornerRadius = UDim.new(0.45, 0),
        Parent = barFill,
    })

    task.spawn(function()
        local startTime = os.clock()
        while not self.Destroyed and loadingView.Parent do
            local elapsed = os.clock() - startTime
            local rawProgress = math.clamp(elapsed / duration, 0, 1)
            local easedProgress = TweenService:GetValue(rawProgress, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

            barFill.Size = UDim2.new(easedProgress, 0, 1, 0)
            percentLabel.Text = string.format("%d%%", math.floor(easedProgress * 100 + 0.5))

            if rawProgress >= 1 then
                break
            end
            RunService.Heartbeat:Wait()
        end

        if self.Destroyed or not loadingView.Parent then
            self._isLoading = false
            return
        end

        barFill.Size = UDim2.new(1, 0, 1, 0)
        percentLabel.Text = "100%"
        task.wait(0.1)

        if self.Destroyed or not loadingView.Parent then
            self._isLoading = false
            return
        end

        -- Reveal log UI underneath before fading out LoadingView
        self.TopBar.Visible = true
        self.Body.Visible = true

        local fadeInfo = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        TweenService:Create(loadingView, fadeInfo, { BackgroundTransparency = 1 }):Play()
        TweenService:Create(logoImage, fadeInfo, { ImageTransparency = 1 }):Play()
        TweenService:Create(percentLabel, fadeInfo, { TextTransparency = 1 }):Play()
        TweenService:Create(barTrack, fadeInfo, { BackgroundTransparency = 1 }):Play()
        TweenService:Create(barFill, fadeInfo, { BackgroundTransparency = 1 }):Play()

        task.wait(0.26)

        if loadingView.Parent then
            loadingView:Destroy()
        end
        if self.LoadingView == loadingView then
            self.LoadingView = nil
        end
        self._isLoading = false
    end)
end

function CloudSpyUI:SetMinimized(minimized: boolean)
    self.Minimized = minimized
    self.MainWindow.Visible = not minimized
    self.ReopenButton.Visible = minimized
end

function CloudSpyUI:Toggle()
    if self.Minimized then
        self:SetMinimized(false)
    else
        self.MainWindow.Visible = not self.MainWindow.Visible
        self.ReopenButton.Visible = not self.MainWindow.Visible
    end
end

function CloudSpyUI:Destroy()
    if self.Destroyed then
        return
    end
    self.Destroyed = true
    self:StopHttpCapture()
    if self._antiAfkCon then
        pcall(function()
            (self._antiAfkCon :: RBXScriptConnection):Disconnect()
        end)
        self._antiAfkCon = nil
    end
    for _, conn in ipairs(self._connections) do
        conn:Disconnect()
    end
    table.clear(self._connections)
    if self.ScreenGui then
        self.ScreenGui:Destroy()
    end
end

return CloudSpyUI
