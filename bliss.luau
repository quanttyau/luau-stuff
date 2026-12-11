-- CREDITS: S14x / NeverZen (interface), qzxp (spam, animation and triggerbot).

repeat task.wait() until game:IsLoaded()

for _, key in ipairs({"Bliss_Cleanup", "Macro_Cleanup"}) do
    pcall(function()
        local cleanup = getgenv()[key]
        if cleanup then cleanup() end
    end)
end

local _env = (getgenv and getgenv()) or _G or {}
local protect_gui = _env.protect_gui or _env.protectgui
    or (_env.syn and _env.syn.protect_gui) or function() end
local cloneref = _env.cloneref or function(object) return object end
local getgc = _env.getgc
local getupvalues = _env.getupvalues or (debug and debug.getupvalues)
local setreadonly = _env.setreadonly
local getrawmetatable = _env.getrawmetatable
local newcclosure = _env.newcclosure

local UI_PARENT
do
    local ok, hui = pcall(function() return _env.gethui and _env.gethui() end)
    if ok and hui then
        UI_PARENT = hui
    else
        local ok2, coreGui = pcall(function() return game:GetService("CoreGui") end)
        UI_PARENT = ok2 and coreGui or game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
    end
end

local ReplicatedStorage = cloneref(game:GetService("ReplicatedStorage"))
local Players = cloneref(game:GetService("Players"))
local Stats = cloneref(game:GetService("Stats"))
local UserInputService = cloneref(game:GetService("UserInputService"))
local RunService = cloneref(game:GetService("RunService"))
local TweenService = cloneref(game:GetService("TweenService"))
local CollectionService = cloneref(game:GetService("CollectionService"))
local Workspace = cloneref(game:GetService("Workspace"))
local TextService = cloneref(game:GetService("TextService"))
local HttpService = cloneref(game:GetService("HttpService"))

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
repeat task.wait() until Workspace.CurrentCamera

local alive = true
local connections = {}
local threads = {}
local function track(connection)
    table.insert(connections, connection)
    return connection
end
local function spawnTracked(fn, ...)
    local thread = task.spawn(fn, ...)
    table.insert(threads, thread)
    return thread
end

local MacroLoop = {name="Macro_BeforeInput", jobs={}, busy=false, stopped=false, lastWarning={}, order={"prepare","Spam"}}
function MacroLoop.run(dt)
    if not alive or MacroLoop.stopped or MacroLoop.busy then return end
    MacroLoop.busy=true
    for _,name in ipairs(MacroLoop.order) do
        if not alive or MacroLoop.stopped then break end
        local fn=MacroLoop.jobs[name]
        if fn then
            local ok,err=pcall(fn,dt)
            if not ok and os.clock()-(MacroLoop.lastWarning[name] or -math.huge)>=5 then
                MacroLoop.lastWarning[name]=os.clock()
                warn("[BLISS] "..name.." loop: "..tostring(err))
            end
        end
    end
    MacroLoop.busy=false
end
function MacroLoop.stop()
    MacroLoop.stopped=true
    pcall(function() RunService:UnbindFromRenderStep(MacroLoop.name) end)
    table.clear(MacroLoop.jobs)
end

local DARKER_THEME = {
    WindowBackgroundColor = Color3.fromRGB(0, 0, 0),
    HeadText = Color3.fromRGB(15, 15, 15),
    LineColor = Color3.fromRGB(10, 10, 10),
    BackgroundColor = Color3.fromRGB(12, 12, 12),
    SectionColor = Color3.fromRGB(8, 8, 8),
    Hightlight = Color3.fromRGB(255, 255, 255),
    StrokeColor = Color3.fromRGB(28, 28, 28),
    StrokeColor2 = Color3.fromRGB(45, 45, 45),
    BackgroundColor2 = Color3.fromRGB(15, 15, 15),
    IconColor = Color3.fromRGB(170, 170, 170),
}
local NeverZen = {Version = "1.4", Theme = DARKER_THEME}

do
    NeverZen.ProtectGui = protect_gui
    NeverZen.Connections = {}
    NeverZen.Guis = {}
    NeverZen.Cleanups = {}
    NeverZen.HighlightUpdateFunctions = {}

    function NeverZen:Track(conn) table.insert(NeverZen.Connections, conn) return conn end
    function NeverZen:IsMouseOverFrame(Frame)
        local AbsPos, AbsSize = Frame.AbsolutePosition, Frame.AbsoluteSize
        if Mouse.X >= AbsPos.X and Mouse.X <= AbsPos.X + AbsSize.X and Mouse.Y >= AbsPos.Y and Mouse.Y <= AbsPos.Y + AbsSize.Y then return true end
        return false
    end
    function NeverZen:NewInput(frame, call)
        local Bth = Instance.new('TextButton', frame)
        Bth.ZIndex = frame.ZIndex + 10
        Bth.Size = UDim2.fromScale(1, 1)
        Bth.BackgroundTransparency = 1
        Bth.TextTransparency = 1
        if call then Bth.MouseButton1Click:Connect(call) end
        return Bth
    end

    NeverZen.Lucide = {
        ["cycle"]    = "rbxassetid://10734952755",
        ["settings"] = "rbxassetid://10734950309",
    }

    function NeverZen:SetBlur(frame) return { Destroy = function() end } end
    function NeverZen:GetIcon(name) return NeverZen.Lucide[name] or "" end
    function NeverZen:RandomString()
        return string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))..string.char(math.random(60,120))
    end
    function NeverZen:Rounding(num, numDecimalPlaces)
        local mult = 10^(numDecimalPlaces or 0)
        return math.floor(num * mult + 0.5) / mult
    end

    NeverZen.Theme = DARKER_THEME
    function NeverZen.new(config)
        config = config or {}
        config.Name = config.Name or "S14x"
        config.Keybind = config.Keybind or Enum.KeyCode.LeftControl
        config.Scale = config.Scale or UDim2.new(0, 611, 0, 396)
        config.Resizable = config.Resizable
        config.Acrylic = config.Acrylic or false

        local WindowSignal = {}
        WindowSignal.SelectedTab = nil
        WindowSignal.Tabs = {}
        WindowSignal.Config = config
        WindowSignal.Toggle = true

        local Content = Instance.new("ScreenGui")
        local WindowFrame = Instance.new("Frame")
        local UICorner = Instance.new("UICorner")
        local UIStroke = Instance.new("UIStroke")
        local Header = Instance.new("Frame")
        local HeaderText = Instance.new("TextLabel")
        local SubTitleText = Instance.new("TextLabel")
        local Line = Instance.new("Frame")
        local Frame = Instance.new("Frame")
        local UIListLayout = Instance.new("UIListLayout")
        local MinButton = Instance.new("ImageButton")
        local Line_2 = Instance.new("Frame")
        local BthFrames = Instance.new("Frame")
        local InformationFrame = Instance.new("Frame")
        local TabButtons = Instance.new("Frame")
        local TBSFrame = Instance.new("ScrollingFrame")
        local UIListLayout_2 = Instance.new("UIListLayout")
        local Line_3 = Instance.new("Frame")
        local TabWin = Instance.new("Frame")

        Content.Name = NeverZen:RandomString()
        Content.Parent = UI_PARENT
        Content.ResetOnSpawn = false
        Content.IgnoreGuiInset = true
        Content.ZIndexBehavior = Enum.ZIndexBehavior.Global
        table.insert(NeverZen.Guis, Content)
        NeverZen.ProtectGui(Content)

        WindowFrame.Parent = Content
        WindowFrame.BackgroundColor3 = NeverZen.Theme.WindowBackgroundColor
        WindowFrame.BackgroundTransparency = 0.07
        WindowFrame.BorderSizePixel = 0
        WindowFrame.ClipsDescendants = true
        WindowFrame.Position = UDim2.new(0, 177, 0, 177)
        WindowFrame.Size = UDim2.new(0,0,0,0)
        WindowFrame.Active = true

        local AspectRatio = Instance.new("UIAspectRatioConstraint")
        AspectRatio.AspectRatio = 16 / 9
        AspectRatio.DominantAxis = Enum.DominantAxis.Width
        AspectRatio.Parent = WindowFrame

        TweenService:Create(WindowFrame, TweenInfo.new(1, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Size = config.Scale,
            Position = UDim2.new(0, 75, 0, 75)
        }):Play()

        UICorner.CornerRadius = UDim.new(0,4)
        UICorner.Parent = WindowFrame
        UIStroke.Transparency = 0.85
        UIStroke.Color = Color3.fromRGB(0,25,34)
        UIStroke.Parent = WindowFrame

        Header.Parent = WindowFrame
        Header.BackgroundTransparency = 1
        Header.ClipsDescendants = true
        Header.Size = UDim2.new(1,0,0,45)
        Header.Position = UDim2.new(0,0,0,-50)
        Header.Active = true
        task.delay(0.2, function()
            TweenService:Create(Header, TweenInfo.new(1, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
                Position = UDim2.new(0,0,0,0)
            }):Play()
        end)

        local TITLE_SIZE = 17
        local titleSize = TextService:GetTextSize(config.Name, TITLE_SIZE, Enum.Font.GothamBold, Vector2.new(math.huge, math.huge))
        local titleWidth = titleSize.X
        local titleLeft = 5
        local lineX = titleLeft + titleWidth + 8

        HeaderText.Parent = Header
        HeaderText.BackgroundTransparency = 1
        HeaderText.Position = UDim2.new(0, titleLeft, 0, 6)
        HeaderText.Size = UDim2.new(0, titleWidth + 4, 0, 16)
        HeaderText.Font = Enum.Font.GothamBold
        HeaderText.Text = config.Name
        HeaderText.TextColor3 = NeverZen.Theme.Hightlight
        HeaderText.TextSize = TITLE_SIZE
        HeaderText.TextXAlignment = Enum.TextXAlignment.Left
        table.insert(NeverZen.HighlightUpdateFunctions, function()
            HeaderText.TextColor3 = NeverZen.Theme.Hightlight
        end)

        task.delay(0.4, function()
            TweenService:Create(HeaderText, TweenInfo.new(1, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
                Position = UDim2.new(0, titleLeft, 0, 10)
            }):Play()
        end)

        Line.Parent = Header
        Line.AnchorPoint = Vector2.new(0,1)
        Line.BackgroundColor3 = NeverZen.Theme.LineColor
        Line.BorderSizePixel = 0
        Line.Position = UDim2.new(0, lineX, 1, 0)
        Line.Size = UDim2.new(1, -lineX, 0, 1)

        SubTitleText.Parent = Header
        SubTitleText.BackgroundTransparency = 1
        SubTitleText.AnchorPoint = Vector2.new(0, 0.5)
        SubTitleText.Position = UDim2.new(0, 15, 0.85, 0)
        SubTitleText.Size = UDim2.new(0, 250, 0, 15)
        SubTitleText.Font = Enum.Font.GothamMedium
        SubTitleText.Text = config.SubTitle or ""
        SubTitleText.TextColor3 = NeverZen.Theme.Hightlight
        SubTitleText.TextSize = 10
        SubTitleText.TextTransparency = 0.5
        SubTitleText.TextXAlignment = Enum.TextXAlignment.Left
        table.insert(NeverZen.HighlightUpdateFunctions, function()
            SubTitleText.TextColor3 = NeverZen.Theme.Hightlight
        end)

        Frame.Parent = Header
        Frame.AnchorPoint = Vector2.new(1, 0.5)
        Frame.BackgroundTransparency = 1
        Frame.Position = UDim2.new(1, -10, -0.5, 0)
        Frame.Size = UDim2.new(0, 150, 0.5, 0)
        Frame.ZIndex = 5
        task.delay(0.6, function()
            TweenService:Create(Frame, TweenInfo.new(1, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
                Position = UDim2.new(1, -10, 0.5, 0)
            }):Play()
        end)

        UIListLayout.Parent = Frame
        UIListLayout.FillDirection = Enum.FillDirection.Horizontal
        UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
        UIListLayout.SortOrder = Enum.SortOrder.LayoutOrder
        UIListLayout.VerticalAlignment = Enum.VerticalAlignment.Center
        UIListLayout.Padding = UDim.new(0,5)

        MinButton.Parent = Frame
        MinButton.BackgroundTransparency = 1
        MinButton.Size = UDim2.new(1,0,1,0)
        MinButton.SizeConstraint = Enum.SizeConstraint.RelativeYY
        MinButton.Image = NeverZen:GetIcon('settings')
        MinButton.ImageColor3 = Color3.fromRGB(255,255,255)
        MinButton.ImageTransparency = 0.25

        Line_2.Parent = WindowFrame
        Line_2.BackgroundColor3 = NeverZen.Theme.LineColor
        Line_2.BorderSizePixel = 0
        Line_2.Position = UDim2.new(0, 170, 0, 0)
        Line_2.Size = UDim2.new(0,1,1,0)

        BthFrames.Parent = WindowFrame
        BthFrames.BackgroundTransparency = 1
        BthFrames.Position = UDim2.new(-1,0,0,45)
        BthFrames.Size = UDim2.new(0,170,1,-45)
        task.delay(0.3, function()
            TweenService:Create(BthFrames, TweenInfo.new(1, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
                Position = UDim2.new(0,0,0,45)
            }):Play()
        end)

        InformationFrame.Parent = BthFrames
        InformationFrame.AnchorPoint = Vector2.new(0,1)
        InformationFrame.BackgroundTransparency = 1
        InformationFrame.Position = UDim2.new(0,0,1,55)
        InformationFrame.Size = UDim2.new(1,0,0,45)
        InformationFrame.Visible = false

        TabButtons.Parent = BthFrames
        TabButtons.BackgroundTransparency = 1
        TabButtons.ClipsDescendants = true
        TabButtons.Size = UDim2.new(0,170,1.1366,-100)

        TBSFrame.Parent = TabButtons
        TBSFrame.Active = true
        TBSFrame.AnchorPoint = Vector2.new(0.5,0.5)
        TBSFrame.BackgroundTransparency = 1
        TBSFrame.ClipsDescendants = false
        TBSFrame.Position = UDim2.new(-0.4,0,0.5,0)
        TBSFrame.Size = UDim2.new(1,-5,1,-5)
        TBSFrame.ZIndex = 2
        TBSFrame.ScrollBarThickness = 0
        task.delay(0.3, function()
            TweenService:Create(TBSFrame, TweenInfo.new(1, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
                Position = UDim2.new(0.5,0,0.5,0)
            }):Play()
        end)

        UIListLayout_2.Parent = TBSFrame
        UIListLayout_2.HorizontalAlignment = Enum.HorizontalAlignment.Center
        UIListLayout_2.SortOrder = Enum.SortOrder.LayoutOrder
        UIListLayout_2.Padding = UDim.new(0,4)
        UIListLayout_2:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
            TBSFrame.CanvasSize = UDim2.fromOffset(0, UIListLayout_2.AbsoluteContentSize.Y + 5)
        end)

        Line_3.Parent = BthFrames
        Line_3.AnchorPoint = Vector2.new(0,1)
        Line_3.BackgroundColor3 = NeverZen.Theme.LineColor
        Line_3.BorderSizePixel = 0
        Line_3.Position = UDim2.new(0,0,1,-45)
        Line_3.Size = UDim2.new(0,170,0,1)
        Line_3.Visible = false

        TabWin.Parent = WindowFrame
        TabWin.BackgroundTransparency = 1
        TabWin.Position = UDim2.new(0,170,1,45)
        TabWin.Size = UDim2.new(1,-170,1,-45)
        TabWin.ZIndex = 2
        task.delay(0.3, function()
            TweenService:Create(TabWin, TweenInfo.new(0.8, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
                Position = UDim2.new(0,170,0,45)
            }):Play()
        end)

        function WindowSignal:AddTab(config)
            config = config or {}
            config.Name = config.Name or 'Example'
            config.Icon = config.Icon or "cycle"

            local TabSignal = {}
            local TabButton = Instance.new("Frame")
            local UICorner = Instance.new("UICorner")
            local TabIcon = Instance.new("ImageLabel")
            local TabName = Instance.new("TextLabel")

            TabButton.Parent = TBSFrame
            TabButton.BackgroundColor3 = NeverZen.Theme.BackgroundColor2
            TabButton.BorderSizePixel = 0
            TabButton.Size = UDim2.new(0,0,0,42)
            TabButton.ZIndex = 5
            UICorner.CornerRadius = UDim.new(0,4)
            UICorner.Parent = TabButton

            TabIcon.Parent = TabButton
            TabIcon.AnchorPoint = Vector2.new(0,0.5)
            TabIcon.BackgroundTransparency = 1
            TabIcon.Position = UDim2.new(0,10,0.5,0)
            TabIcon.Size = UDim2.new(0,22,0,22)
            TabIcon.ZIndex = 5
            TabIcon.Image = NeverZen:GetIcon(config.Icon)
            TabIcon.ImageColor3 = Color3.fromRGB(255,255,255)
            TabIcon.ImageTransparency = 1

            TabName.Parent = TabButton
            TabName.AnchorPoint = Vector2.new(0.5,0.5)
            TabName.BackgroundTransparency = 1
            TabName.Position = UDim2.new(0.5, 0, 0.5, 0)
            TabName.Size = UDim2.new(1,-50,0,16)
            TabName.ZIndex = 5
            TabName.Font = Enum.Font.GothamMedium
            TabName.Text = config.Name
            TabName.TextColor3 = NeverZen.Theme.Hightlight
            TabName.TextScaled = true
            TabName.TextSize = 14
            TabName.TextTransparency = 1
            TabName.TextXAlignment = Enum.TextXAlignment.Center

            table.insert(NeverZen.HighlightUpdateFunctions, function()
                TabName.TextColor3 = NeverZen.Theme.Hightlight
            end)

            local TabFrame = Instance.new("Frame")
            local ContentFrame = Instance.new("ScrollingFrame")
            local ContentLayout = Instance.new("UIListLayout")

            TabFrame.Parent = TabWin
            TabFrame.AnchorPoint = Vector2.new(0.5,0.5)
            TabFrame.BackgroundTransparency = 1
            TabFrame.ClipsDescendants = true
            TabFrame.Position = UDim2.new(0.5,0,0.5,0)
            TabFrame.Size = UDim2.new(1,-2,1,-2)
            TabFrame.ZIndex = 4

            ContentFrame.Parent = TabFrame
            ContentFrame.Active = true
            ContentFrame.AnchorPoint = Vector2.new(0.5, 0.5)
            ContentFrame.Position = UDim2.new(0.5, 0, 0.5, 0)
            ContentFrame.Size = UDim2.new(1, -12, 1, -12)
            ContentFrame.BackgroundTransparency = 1
            ContentFrame.BorderSizePixel = 0
            ContentFrame.ClipsDescendants = false
            ContentFrame.ScrollBarThickness = 0
            ContentFrame.ScrollingDirection = Enum.ScrollingDirection.Y
            ContentFrame.CanvasSize = UDim2.new(0,0,0,0)

            ContentLayout.Parent = ContentFrame
            ContentLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
            ContentLayout.SortOrder = Enum.SortOrder.LayoutOrder
            ContentLayout.Padding = UDim.new(0, 8)
            ContentLayout:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
                ContentFrame.CanvasSize = UDim2.fromOffset(0, ContentLayout.AbsoluteContentSize.Y + 8)
            end)

            local ToggleFunc = function(value)
                if value then
                    TabFrame.Visible = true
                    TweenService:Create(TabButton, TweenInfo.new(0.2), { BackgroundTransparency = 0.1 }):Play()
                    TweenService:Create(TabIcon, TweenInfo.new(0.3), { ImageTransparency = 0.15, Size = UDim2.new(0,26,0,26), Position = UDim2.new(0,8,0.5,0) }):Play()
                    TweenService:Create(TabName, TweenInfo.new(0.1), { TextTransparency = 0.1, Position = UDim2.new(0.5,0,0.5,0) }):Play()
                else
                    TabFrame.Visible = false
                    TweenService:Create(TabButton, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
                    TweenService:Create(TabIcon, TweenInfo.new(0.3), { ImageTransparency = 0.6, Position = UDim2.new(0,10,0.5,0), Size = UDim2.new(0,22,0,22) }):Play()
                    TweenService:Create(TabName, TweenInfo.new(0.1), { TextTransparency = 0.2, Position = UDim2.new(0.5,0,0.5,0) }):Play()
                end
            end

            local TabIden = { call = ToggleFunc, target = TabButton }
            task.delay(#WindowSignal.Tabs / 8, function()
                TweenService:Create(TabButton, TweenInfo.new(0.35), { Size = UDim2.new(1,0,0,42) }):Play()
            end)

            ToggleFunc(WindowSignal.SelectedTab == nil and true)
            table.insert(WindowSignal.Tabs, TabIden)
            WindowSignal.SelectedTab = TabIden
            task.delay(0.1, function() WindowSignal.SelectedTab = TabIden end)

            NeverZen:NewInput(TabButton, function()
                if not Content.Enabled or not Content.Parent then return end
                WindowSignal.SelectedTab = TabIden
                for i,v in next, WindowSignal.Tabs do
                    if v.target == TabButton then ToggleFunc(true) else if v.call then v.call(false) end end
                end
            end)

            function TabSignal:AddSection(Config)
                Config = Config or {}
                Config.Name = Config.Name or "Section"

                local SectionSignal = {}
                local Section = Instance.new("Frame")
                local UICorner = Instance.new("UICorner")
                local UIStroke = Instance.new("UIStroke")
                local head = Instance.new("Frame")
                local Label = Instance.new("TextLabel")
                local Frame = Instance.new("Frame")
                local UIListLayout = Instance.new("UIListLayout")

                Section.Parent = ContentFrame
                Section.BackgroundColor3 = NeverZen.Theme.SectionColor
                Section.BorderSizePixel = 0
                Section.ClipsDescendants = true
                Section.Size = UDim2.new(1,0,0,34)

                UICorner.CornerRadius = UDim.new(0,4)
                UICorner.Parent = Section
                UIStroke.Color = NeverZen.Theme.BackgroundColor
                UIStroke.Parent = Section

                head.Parent = Section
                head.BackgroundTransparency = 1
                head.Size = UDim2.new(1,0,0,32)
                if Config.Name == "" then head.Visible = false end

                Label.Parent = head
                Label.AnchorPoint = Vector2.new(0.5,0)
                Label.BackgroundTransparency = 1
                Label.Position = UDim2.new(0.5,0,0,4)
                Label.Size = UDim2.new(1,-12,0,24)
                Label.Font = Enum.Font.GothamMedium
                Label.Text = Config.Name
                Label.TextColor3 = Color3.fromRGB(254,254,254)
                Label.TextSize = 15
                Label.TextTransparency = 0.2
                Label.TextXAlignment = Enum.TextXAlignment.Left

                Frame.Parent = head
                Frame.AnchorPoint = Vector2.new(0,1)
                Frame.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                Frame.BorderSizePixel = 0
                Frame.Position = UDim2.new(0,0,1,0)
                Frame.Size = UDim2.new(1,0,0,1)
                Frame.ZIndex = 6

                UIListLayout.Parent = Section
                UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
                UIListLayout.SortOrder = Enum.SortOrder.LayoutOrder
                UIListLayout.Padding = UDim.new(0,6)
                UIListLayout:GetPropertyChangedSignal('AbsoluteContentSize'):Connect(function()
                    TweenService:Create(Section, TweenInfo.new(0.3, Enum.EasingStyle.Quint), {
                        Size = UDim2.new(1,0,0, UIListLayout.AbsoluteContentSize.Y + 6)
                    }):Play()
                end)

                function SectionSignal:AddDivider(cfg)
                    cfg = cfg or {}
                    local Divider = Instance.new("Frame")
                    local UICorner = Instance.new("UICorner")
                    Divider.Parent = Section
                    Divider.BackgroundColor3 = cfg.Color or NeverZen.Theme.LineColor
                    Divider.BorderSizePixel = 0
                    Divider.Size = UDim2.new(1,-10,0,cfg.Height or 1)
                    UICorner.CornerRadius = UDim.new(0,2)
                    UICorner.Parent = Divider
                    return { Destroy = function() Divider:Destroy() end }
                end

                function SectionSignal:AddToggle(cfg)
                    cfg = cfg or {}
                    cfg.Default = cfg.Default or false
                    cfg.Name = cfg.Name or "Toggle"
                    cfg.Callback = cfg.Callback or function() end

                    local Toggle = Instance.new("Frame")
                    local Label = Instance.new("TextLabel")
                    local sys = Instance.new("Frame")
                    local UICorner = Instance.new("UICorner")
                    local color = Instance.new("Frame")
                    local UICorner_2 = Instance.new("UICorner")
                    local UIStroke = Instance.new("UIStroke")

                    Toggle.Parent = Section
                    Toggle.BackgroundTransparency = 1
                    Toggle.Size = UDim2.new(1,-5,0,36)

                    Label.Parent = Toggle
                    Label.AnchorPoint = Vector2.new(0,0.5)
                    Label.BackgroundTransparency = 1
                    Label.Position = UDim2.new(0,8,0.5,0)
                    Label.Size = UDim2.new(1,-55,0.75,0)
                    Label.Font = Enum.Font.GothamMedium
                    Label.Text = cfg.Name
                    Label.TextColor3 = Color3.fromRGB(255,255,255)
                    Label.TextSize = 15
                    Label.TextTransparency = 0.1
                    Label.TextXAlignment = Enum.TextXAlignment.Left

                    sys.Parent = Toggle
                    sys.AnchorPoint = Vector2.new(1,0.5)
                    sys.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    sys.BorderSizePixel = 0
                    sys.Position = UDim2.new(1,-4,0.5,0)
                    sys.Size = UDim2.new(0,34,0,19)

                    UICorner.CornerRadius = UDim.new(1,0)
                    UICorner.Parent = sys

                    color.Parent = sys
                    color.AnchorPoint = Vector2.new(0.5,0.5)
                    color.BackgroundColor3 = NeverZen.Theme.Hightlight
                    color.BorderSizePixel = 0
                    color.Position = UDim2.new(0.75,0,0.5,0)
                    color.Size = UDim2.new(1,0,1,0)
                    color.SizeConstraint = Enum.SizeConstraint.RelativeYY

                    UICorner_2.CornerRadius = UDim.new(1,0)
                    UICorner_2.Parent = color
                    UIStroke.Color = NeverZen.Theme.StrokeColor
                    UIStroke.Parent = sys

                    local updateColor = function()
                        color.BackgroundColor3 = cfg.Default and NeverZen.Theme.Hightlight or Color3.fromRGB(152,152,152)
                    end
                    table.insert(NeverZen.HighlightUpdateFunctions, updateColor)

                    local setValue = function(value)
                        cfg.Default = value
                        updateColor()
                        if value then
                            TweenService:Create(color, TweenInfo.new(0.2), { Position = UDim2.new(0.75,0,0.5,0) }):Play()
                            TweenService:Create(Label, TweenInfo.new(0.4), { TextTransparency = 0.1 }):Play()
                        else
                            TweenService:Create(Label, TweenInfo.new(0.4), { TextTransparency = 0.4 }):Play()
                            TweenService:Create(color, TweenInfo.new(0.2), { Position = UDim2.new(0.25,0,0.5,0) }):Play()
                        end
                    end
                    setValue(cfg.Default)

                    NeverZen:NewInput(Toggle, function()
                        if not Content.Enabled or not Content.Parent then return end
                        cfg.Default = not cfg.Default
                        setValue(cfg.Default)
                        cfg.Callback(cfg.Default, cfg)
                    end)

                    return {
                        SetValue = function(self, v) cfg.Default = v setValue(v) cfg.Callback(v, cfg) end,
                        SetName = function(self, name) Label.Text = name end,
                        Visible = function(self, v) Toggle.Visible = v end,
                    }
                end

                function SectionSignal:AddLabel(name)
                    local Label = Instance.new("TextLabel")
                    Label.Parent = Section
                    Label.BackgroundTransparency = 1
                    Label.Size = UDim2.new(1,-12,0,28)
                    Label.ZIndex = 5
                    Label.Font = Enum.Font.GothamBold
                    Label.Text = name
                    Label.TextColor3 = Color3.fromRGB(255,255,255)
                    Label.TextSize = 14
                    Label.TextTransparency = 0.2
                    Label.TextXAlignment = Enum.TextXAlignment.Left
                    return {
                        SetValue = function(self, v) Label.Text = v end,
                        Visible = function(self, v) Label.Visible = v end,
                    }
                end

                function SectionSignal:AddButton(cfg)
                    cfg = cfg or {}
                    cfg.Name = cfg.Name or "Button"
                    cfg.Callback = cfg.Callback or function() end

                    local Button = Instance.new("Frame")
                    local Label = Instance.new("TextLabel")
                    local UICorner = Instance.new("UICorner")
                    local UIStroke = Instance.new("UIStroke")

                    Button.Parent = Section
                    Button.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    Button.BorderSizePixel = 0
                    Button.Size = UDim2.new(1,-10,0,36)

                    Label.Parent = Button
                    Label.AnchorPoint = Vector2.new(0.5,0.5)
                    Label.BackgroundTransparency = 1
                    Label.Position = UDim2.new(0.5,0,0.5,0)
                    Label.Size = UDim2.new(1,-25,0.75,0)
                    Label.Font = Enum.Font.GothamMedium
                    Label.Text = cfg.Name
                    Label.TextColor3 = Color3.fromRGB(255,255,255)
                    Label.TextSize = 15
                    Label.TextTransparency = 0.1

                    UICorner.CornerRadius = UDim.new(0,4)
                    UICorner.Parent = Button
                    UIStroke.Color = NeverZen.Theme.StrokeColor
                    UIStroke.Parent = Button

                    local button = NeverZen:NewInput(Button, function()
                        if not Content.Enabled or not Content.Parent then return end
                        cfg.Callback(cfg)
                    end)
                    button.MouseEnter:Connect(function()
                        TweenService:Create(Button, TweenInfo.new(0.1), { BackgroundColor3 = NeverZen.Theme.Hightlight }):Play()
                    end)
                    button.MouseLeave:Connect(function()
                        TweenService:Create(Button, TweenInfo.new(0.1), { BackgroundColor3 = NeverZen.Theme.BackgroundColor }):Play()
                    end)

                    return {
                        SetText = function(self, v) Label.Text = v end,
                        Fire = cfg.Callback,
                        Visible = function(self, v) Button.Visible = v end,
                    }
                end

                function SectionSignal:AddSlider(cfg)
                    cfg = cfg or {}
                    cfg.Name = cfg.Name or "Slider"
                    cfg.Min = cfg.Min or 0
                    cfg.Max = cfg.Max or 100
                    cfg.Default = cfg.Default or cfg.Min
                    cfg.Round = cfg.Round or 0
                    cfg.Step = cfg.Step or 0
                    cfg.Type = cfg.Type or ""
                    cfg.Callback = cfg.Callback or function() end

                    local Slider = Instance.new("Frame")
                    local value = Instance.new("Frame")
                    local UICorner = Instance.new("UICorner")
                    local LabelValue = Instance.new("TextLabel")
                    local UIStroke = Instance.new("UIStroke")
                    local Label = Instance.new("TextLabel")
                    local con = Instance.new("Frame")
                    local UICorner_2 = Instance.new("UICorner")
                    local UIStroke_2 = Instance.new("UIStroke")
                    local block = Instance.new("Frame")
                    local UICorner_3 = Instance.new("UICorner")

                    Slider.Parent = Section
                    Slider.BackgroundTransparency = 1
                    Slider.Size = UDim2.new(1,-5,0,48)

                    value.Parent = Slider
                    value.AnchorPoint = Vector2.new(1,0)
                    value.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    value.BorderSizePixel = 0
                    value.Position = UDim2.new(1,-4,0,2)
                    value.Size = UDim2.new(0,48,0,18)

                    UICorner.CornerRadius = UDim.new(0,4)
                    UICorner.Parent = value

                    LabelValue.Parent = value
                    LabelValue.BackgroundTransparency = 1
                    LabelValue.Size = UDim2.new(1,0,1,0)
                    LabelValue.Font = Enum.Font.GothamMedium
                    LabelValue.Text = tostring(cfg.Default) .. tostring(cfg.Type)
                    LabelValue.TextColor3 = Color3.fromRGB(255,255,255)
                    LabelValue.TextSize = 11
                    LabelValue.TextTransparency = 0.25

                    UIStroke.Color = NeverZen.Theme.StrokeColor
                    UIStroke.Parent = value

                    Label.Parent = Slider
                    Label.AnchorPoint = Vector2.new(0,0.5)
                    Label.BackgroundTransparency = 1
                    Label.Position = UDim2.new(0,8,0,4)
                    Label.Size = UDim2.new(1,-64,0,16)
                    Label.Font = Enum.Font.GothamMedium
                    Label.Text = cfg.Name
                    Label.TextColor3 = Color3.fromRGB(255,255,255)
                    Label.TextSize = 14
                    Label.TextTransparency = 0.25
                    Label.TextTruncate = Enum.TextTruncate.AtEnd
                    Label.TextXAlignment = Enum.TextXAlignment.Left

                    con.Parent = Slider
                    con.AnchorPoint = Vector2.new(0,1)
                    con.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    con.BorderSizePixel = 0
                    con.Position = UDim2.new(0,10,1,-8)
                    con.Size = UDim2.new(1,-20,0,8)

                    UICorner_2.CornerRadius = UDim.new(1,0)
                    UICorner_2.Parent = con
                    UIStroke_2.Color = NeverZen.Theme.StrokeColor
                    UIStroke_2.Parent = con

                    local hitArea = Instance.new("Frame")
                    hitArea.Parent = Slider
                    hitArea.BackgroundTransparency = 1
                    hitArea.AnchorPoint = Vector2.new(0,0.5)
                    hitArea.Position = UDim2.new(0,10,1,-12)
                    hitArea.Size = UDim2.new(1,-20,0,28)
                    hitArea.ZIndex = 20

                    block.Parent = con
                    block.BackgroundColor3 = NeverZen.Theme.Hightlight
                    block.BorderSizePixel = 0
                    block.Size = UDim2.new(((cfg.Default - cfg.Min) / (cfg.Max - cfg.Min)), 0, 1, 0)
                    block.ZIndex = 15
                    block.Active = true

                    UICorner_3.CornerRadius = UDim.new(1,0)
                    UICorner_3.Parent = block

                    table.insert(NeverZen.HighlightUpdateFunctions, function()
                        block.BackgroundColor3 = NeverZen.Theme.Hightlight
                    end)

                    local IsHold = false
                    local function update(Input)
                        local SizeScale = math.clamp((Input.Position.X - con.AbsolutePosition.X) / con.AbsoluteSize.X, 0, 1)
                        local Main = ((cfg.Max - cfg.Min) * SizeScale) + cfg.Min
                        local Value = Main
                        if cfg.Step and cfg.Step > 0 then
                            Value = math.floor(Value / cfg.Step + 0.5) * cfg.Step
                            Value = math.clamp(Value, cfg.Min, cfg.Max)
                        end
                        Value = NeverZen:Rounding(Value, cfg.Round)
                        local normalized = (Value - cfg.Min) / (cfg.Max - cfg.Min)
                        TweenService:Create(block, TweenInfo.new(0.04), { Size = UDim2.new(normalized, 0, 1, 0) }):Play()
                        LabelValue.Text = tostring(Value) .. tostring(cfg.Type)
                        cfg.Callback(Value, cfg)
                    end

                    local function onInputBegan(Input)
                        if Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.Touch then
                            IsHold = true
                            update(Input)
                        end
                    end
                    con.InputBegan:Connect(onInputBegan)
                    hitArea.InputBegan:Connect(onInputBegan)

                    NeverZen:Track(UserInputService.InputEnded:Connect(function(Input)
                        if Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.Touch then IsHold = false end
                    end))
                    NeverZen:Track(UserInputService.InputChanged:Connect(function(Input)
                        if IsHold and (Input.UserInputType == Enum.UserInputType.MouseMovement or Input.UserInputType == Enum.UserInputType.Touch) then update(Input) end
                    end))

                    return {
                        SetValue = function(self, v)
                            local snapped = v
                            if cfg.Step and cfg.Step > 0 then
                                snapped = math.floor(snapped / cfg.Step + 0.5) * cfg.Step
                                snapped = math.clamp(snapped, cfg.Min, cfg.Max)
                            end
                            snapped = NeverZen:Rounding(snapped, cfg.Round)
                            cfg.Default = snapped
                            block.Size = UDim2.new(((snapped - cfg.Min) / (cfg.Max - cfg.Min)), 0, 1, 0)
                            LabelValue.Text = tostring(snapped) .. tostring(cfg.Type)
                        end,
                        Fire = cfg.Callback,
                        Visible = function(self, v) Slider.Visible = v end,
                    }
                end

                function SectionSignal:AddKeybind(cfg)
                    cfg = cfg or {}
                    cfg.Name = cfg.Name or "Keybind"
                    cfg.Default = cfg.Default or nil
                    cfg.Callback = cfg.Callback or function() end

                    local Keys = {
                        One='1', Two='2', Three='3', Four='4', Five='5', Six='6', Seven='7', Eight='8', Nine='9', Zero='0',
                        Minus="-", Plus="+", BackSlash="\\", Slash="/", Period=".", Semicolon=";", Colon=":",
                        LeftControl="LCtrl", RightControl="RCtrl", LeftShift="LShift", RightShift="RShift"
                    }
                    local GetItem = function(item)
                        if item then
                            if typeof(item) == 'EnumItem' then return Keys[item.Name] or item.Name end
                            return Keys[tostring(item)] or string.upper(tostring(item))
                        end
                        return 'NONE'
                    end

                    local Keybind = Instance.new("Frame")
                    local sys = Instance.new("Frame")
                    local UICorner = Instance.new("UICorner")
                    local value = Instance.new("TextLabel")
                    local UIStroke = Instance.new("UIStroke")
                    local Label = Instance.new("TextLabel")

                    Keybind.Parent = Section
                    Keybind.BackgroundTransparency = 1
                    Keybind.Size = UDim2.new(1,-5,0,36)

                    sys.Parent = Keybind
                    sys.AnchorPoint = Vector2.new(1,0.5)
                    sys.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    sys.BorderSizePixel = 0
                    sys.Position = UDim2.new(1,-4,0.5,0)
                    sys.Size = UDim2.new(0,44,0,22)

                    UICorner.CornerRadius = UDim.new(0,4)
                    UICorner.Parent = sys

                    value.Parent = sys
                    value.BackgroundTransparency = 1
                    value.Size = UDim2.new(1,0,1,0)
                    value.Font = Enum.Font.GothamMedium
                    value.Text = GetItem(cfg.Default)
                    value.TextColor3 = NeverZen.Theme.Hightlight
                    value.TextSize = 13
                    value.TextTransparency = 0.25

                    UIStroke.Color = NeverZen.Theme.StrokeColor
                    UIStroke.Parent = sys

                    table.insert(NeverZen.HighlightUpdateFunctions, function()
                        value.TextColor3 = NeverZen.Theme.Hightlight
                    end)

                    Label.Parent = Keybind
                    Label.AnchorPoint = Vector2.new(0,0.5)
                    Label.BackgroundTransparency = 1
                    Label.Position = UDim2.new(0,8,0.5,0)
                    Label.Size = UDim2.new(1,-60,0.75,0)
                    Label.Font = Enum.Font.GothamMedium
                    Label.Text = cfg.Name
                    Label.TextColor3 = Color3.fromRGB(255,255,255)
                    Label.TextSize = 15
                    Label.TextTransparency = 0.25
                    Label.TextXAlignment = Enum.TextXAlignment.Left

                    local UpdateScale = function()
                        local s = TextService:GetTextSize(value.Text, value.TextSize, value.Font, Vector2.new(math.huge, math.huge))
                        TweenService:Create(sys, TweenInfo.new(0.1), { Size = UDim2.new(0, s.X + 14, 0, 22) }):Play()
                    end
                    UpdateScale()

                    local Button = NeverZen:NewInput(Keybind)
                    local IsBinding = false

                    Button.MouseButton1Click:Connect(function()
                        if not Content.Enabled or not Content.Parent then return end
                        if IsBinding then return end
                        IsBinding = true
                        NeverZen.Binding = true
                        value.Text = "..."
                        UpdateScale()
                        local Selected = nil
                        while not Selected do
                            local Key = UserInputService.InputBegan:Wait()
                            if Key.KeyCode ~= Enum.KeyCode.Unknown then Selected = Key.KeyCode end
                        end
                        cfg.Default = Selected
                        value.Text = GetItem(Selected)
                        UpdateScale()
                        IsBinding = false
                        NeverZen.Binding = false
                        if cfg.ChangedCallback then cfg.ChangedCallback(Selected, cfg) else cfg.Callback(Selected, cfg) end
                    end)

                    return {
                        SetValue = function(self, v)
                            cfg.Default = v
                            value.Text = GetItem(v)
                            UpdateScale()
                            
                            if cfg.ChangedCallback then
                                cfg.ChangedCallback(v, cfg)
                            else
                                cfg.Callback(v, cfg)
                            end
                        end,
                        Fire = cfg.Callback,
                        Visible = function(self, v) Keybind.Visible = v end,
                    }
                end

                function SectionSignal:AddInput(cfg)
                    cfg = cfg or {}
                    cfg.Name = cfg.Name or "Input"
                    cfg.Callback = cfg.Callback or function() end
                    local Row = Instance.new("Frame")
                    Row.Parent = Section
                    Row.BackgroundTransparency = 1
                    Row.Size = UDim2.new(1,-5,0,36)

                    local Label = Instance.new("TextLabel")
                    Label.Parent = Row
                    Label.AnchorPoint = Vector2.new(0,0.5)
                    Label.BackgroundTransparency = 1
                    Label.Position = UDim2.new(0,8,0.5,0)
                    Label.Size = UDim2.new(0.5,-12,0.75,0)
                    Label.Font = Enum.Font.GothamMedium
                    Label.Text = cfg.Name
                    Label.TextColor3 = Color3.fromRGB(255,255,255)
                    Label.TextSize = 15
                    Label.TextTransparency = 0.25
                    Label.TextXAlignment = Enum.TextXAlignment.Left

                    local Box = Instance.new("TextBox")
                    Box.Parent = Row
                    Box.AnchorPoint = Vector2.new(1,0.5)
                    Box.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    Box.BorderSizePixel = 0
                    Box.Position = UDim2.new(1,-4,0.5,0)
                    Box.Size = UDim2.new(0,150,0,24)
                    Box.Font = Enum.Font.GothamMedium
                    Box.Text = tostring(cfg.Default or "")
                    Box.PlaceholderText = cfg.Placeholder or ""
                    Box.PlaceholderColor3 = Color3.fromRGB(130,130,130)
                    Box.TextColor3 = Color3.fromRGB(255,255,255)
                    Box.TextSize = 11
                    Box.TextXAlignment = Enum.TextXAlignment.Left
                    Box.ClearTextOnFocus = false
                    local Corner = Instance.new("UICorner")
                    Corner.CornerRadius = UDim.new(0,4)
                    Corner.Parent = Box
                    local Stroke = Instance.new("UIStroke")
                    Stroke.Color = NeverZen.Theme.StrokeColor
                    Stroke.Parent = Box
                    local Padding = Instance.new("UIPadding")
                    Padding.PaddingLeft = UDim.new(0,7)
                    Padding.PaddingRight = UDim.new(0,7)
                    Padding.Parent = Box

                    local object = {Value = tostring(cfg.Default or "")}
                    Box.FocusLost:Connect(function(enterPressed)
                        object.Value = Box.Text
                        cfg.Callback(Box.Text, enterPressed, cfg)
                    end)
                    return {
                        GetValue = function() return object.Value end,
                        SetValue = function(self, value)
                            object.Value = tostring(value or "")
                            Box.Text = object.Value
                            cfg.Callback(object.Value, false, cfg)
                        end,
                        Visible = function(self, value) Row.Visible = value end,
                        _object = object,
                    }
                end

                function SectionSignal:AddDropdown(cfg)
                    cfg = cfg or {}
                    cfg.Name = cfg.Name or "Dropdown"
                    cfg.Callback = cfg.Callback or function() end
                    local values = cfg.Values or {}
                    local object = {Value = cfg.Default or values[1]}
                    local Row = Instance.new("Frame")
                    Row.Parent = Section
                    Row.BackgroundTransparency = 1
                    Row.Size = UDim2.new(1,-5,0,36)
                    Row.ZIndex = 20

                    local Label = Instance.new("TextLabel")
                    Label.Parent = Row
                    Label.AnchorPoint = Vector2.new(0,0.5)
                    Label.BackgroundTransparency = 1
                    Label.Position = UDim2.new(0,8,0.5,0)
                    Label.Size = UDim2.new(0.5,-12,0.75,0)
                    Label.Font = Enum.Font.GothamMedium
                    Label.Text = cfg.Name
                    Label.TextColor3 = Color3.fromRGB(255,255,255)
                    Label.TextSize = 15
                    Label.TextTransparency = 0.25
                    Label.TextXAlignment = Enum.TextXAlignment.Left
                    Label.ZIndex = 20

                    local Button = Instance.new("Frame")
                    Button.Parent = Row
                    Button.AnchorPoint = Vector2.new(1,0.5)
                    Button.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    Button.BorderSizePixel = 0
                    Button.Position = UDim2.new(1,-4,0.5,0)
                    Button.Size = UDim2.new(0,150,0,24)
                    Button.ZIndex = 20
                    local Corner = Instance.new("UICorner")
                    Corner.CornerRadius = UDim.new(0,4)
                    Corner.Parent = Button
                    local Stroke = Instance.new("UIStroke")
                    Stroke.Color = NeverZen.Theme.StrokeColor
                    Stroke.Parent = Button

                    local Value = Instance.new("TextLabel")
                    Value.Parent = Button
                    Value.BackgroundTransparency = 1
                    Value.Position = UDim2.new(0,7,0,0)
                    Value.Size = UDim2.new(1,-25,1,0)
                    Value.Font = Enum.Font.GothamMedium
                    Value.Text = tostring(object.Value or "")
                    Value.TextColor3 = Color3.fromRGB(255,255,255)
                    Value.TextSize = 11
                    Value.TextTransparency = 0.25
                    Value.TextTruncate = Enum.TextTruncate.AtEnd
                    Value.TextXAlignment = Enum.TextXAlignment.Left
                    Value.ZIndex = 21

                    local Arrow = Instance.new("TextLabel")
                    Arrow.Parent = Button
                    Arrow.AnchorPoint = Vector2.new(1,0)
                    Arrow.BackgroundTransparency = 1
                    Arrow.Position = UDim2.new(1,-5,0,0)
                    Arrow.Size = UDim2.new(0,15,1,0)
                    Arrow.Font = Enum.Font.GothamMedium
                    Arrow.Text = "v"
                    Arrow.TextColor3 = Color3.fromRGB(170,170,170)
                    Arrow.TextSize = 11
                    Arrow.ZIndex = 21

                    local List = Instance.new("ScrollingFrame")
                    List.Parent = Row
                    List.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                    List.BorderSizePixel = 0
                    List.Position = UDim2.new(0,8,1,2)
                    List.Size = UDim2.new(1,-16,0,0)
                    List.Visible = false
                    List.ZIndex = 100
                    List.ScrollBarThickness = 2
                    List.ScrollBarImageColor3 = NeverZen.Theme.StrokeColor2
                    List.ClipsDescendants = true
                    local ListCorner = Instance.new("UICorner")
                    ListCorner.CornerRadius = UDim.new(0,4)
                    ListCorner.Parent = List
                    local ListStroke = Instance.new("UIStroke")
                    ListStroke.Color = NeverZen.Theme.StrokeColor
                    ListStroke.Parent = List
                    local Layout = Instance.new("UIListLayout")
                    Layout.SortOrder = Enum.SortOrder.LayoutOrder
                    Layout.Parent = List

                    local function closeList() List.Visible = false end
                    local function openList()
                        for _, child in ipairs(List:GetChildren()) do
                            if child:IsA("TextButton") then child:Destroy() end
                        end
                        local height = math.min(#values * 26, 130)
                        List.Size = UDim2.new(1,-16,0,height)
                        List.CanvasSize = UDim2.new(0,0,0,#values * 26)
                        for index, itemValue in ipairs(values) do
                            local Item = Instance.new("TextButton")
                            Item.Parent = List
                            Item.BackgroundColor3 = NeverZen.Theme.BackgroundColor
                            Item.BackgroundTransparency = 1
                            Item.BorderSizePixel = 0
                            Item.Size = UDim2.new(1,0,0,26)
                            Item.Font = Enum.Font.GothamMedium
                            Item.Text = tostring(itemValue)
                            Item.TextColor3 = Color3.fromRGB(255,255,255)
                            Item.TextSize = 11
                            Item.TextTransparency = 0.2
                            Item.ZIndex = 101
                            Item.LayoutOrder = index
                            Item.MouseButton1Click:Connect(function()
                                object.Value = itemValue
                                Value.Text = tostring(itemValue)
                                closeList()
                                cfg.Callback(itemValue, cfg)
                            end)
                        end
                        List.Visible = not List.Visible
                    end
                    NeverZen:NewInput(Button, openList)

                    return {
                        GetValue = function() return object.Value end,
                        SetValue = function(self, value)
                            object.Value = value
                            Value.Text = tostring(value or "")
                            cfg.Callback(value, cfg)
                        end,
                        SetValues = function(self, newValues)
                            values = newValues or {}
                            closeList()
                        end,
                        Visible = function(self, value) Row.Visible = value end,
                        _object = object,
                    }
                end

                return SectionSignal
            end

            return TabSignal
        end

        WindowSignal.HideWhenMinimized = false
        local llk
        local ToggleWin = function(v)

            AspectRatio.Parent = v and WindowFrame or nil
            if llk then llk.Visible = (v and true) or false end
            if not v then
                if WindowSignal.HideWhenMinimized then
                    WindowFrame.Visible = false
                    Content.Enabled = false
                else
                    TweenService:Create(WindowFrame, TweenInfo.new(0.7, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Size = UDim2.fromOffset(210,50) }):Play()
                    TweenService:Create(BthFrames, TweenInfo.new(0.5, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), { Position = UDim2.new(-1,0,0,45) }):Play()
                    TweenService:Create(TabWin, TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), { Position = UDim2.new(1,170,0,45) }):Play()
                end
            else
                WindowFrame.Visible = true
                Content.Enabled = true
                TweenService:Create(BthFrames, TweenInfo.new(0.7, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), { Position = UDim2.new(0,0,0,45) }):Play()
                TweenService:Create(TabWin, TweenInfo.new(0.8, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), { Position = UDim2.new(0,170,0,45) }):Play()
                TweenService:Create(WindowFrame, TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = WindowSignal.Config.Scale }):Play()
            end
        end

        function WindowSignal:SetOpen(value)
            self.Toggle = not not value
            ToggleWin(self.Toggle)
        end

        MinButton.MouseButton1Click:Connect(function()
            WindowSignal:SetOpen(not WindowSignal.Toggle)
        end)

        NeverZen:Track(UserInputService.InputBegan:Connect(function(input, ty)
            if not ty and input.KeyCode == WindowSignal.Config.Keybind then
                WindowSignal:SetOpen(not WindowSignal.Toggle)
            end
        end))

        if config.Resizable then
            local Resize = Instance.new("TextButton")
            local IsHold = false
            Resize.Parent = WindowFrame
            Resize.AnchorPoint = Vector2.new(0.5,0.5)
            Resize.BackgroundTransparency = 1
            Resize.Position = UDim2.new(1,0,1,0)
            Resize.Size = UDim2.new(0.075,0,0.075,0)
            Resize.SizeConstraint = Enum.SizeConstraint.RelativeYY
            Resize.ZIndex = 100
            Resize.Text = ""
            Resize.Active = true
            llk = Resize

            local label = Instance.new('ImageLabel', Resize)
            label.BackgroundTransparency = 1
            label.Size = UDim2.fromOffset(10,10)
            label.ZIndex = Resize.ZIndex + 1
            label.Image = "rbxassetid://10734953073"
            label.Position = UDim2.fromScale(0.5,0.5)
            label.AnchorPoint = Vector2.new(0.5,0.5)

            Resize.InputBegan:Connect(function(std)
                if std.UserInputType == Enum.UserInputType.MouseButton1 or std.UserInputType == Enum.UserInputType.Touch then
                    IsHold = true
                end
            end)
            Resize.InputEnded:Connect(function(std)
                if std.UserInputType == Enum.UserInputType.MouseButton1 or std.UserInputType == Enum.UserInputType.Touch then
                    IsHold = false
                end
            end)
            NeverZen:Track(UserInputService.InputChanged:Connect(function(input)
                if IsHold and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) and WindowSignal.Toggle then
                    local pios = input.Position
                    local x = (pios.X - WindowFrame.AbsolutePosition.X)
                    local y = (pios.Y - WindowFrame.AbsolutePosition.Y)
                    if x < 390 then x = 390 end
                    if y < 240 then y = 240 end
                    local width = math.max(x, y * 16 / 9, 426)
                    local Offset = UDim2.new(0, width, 0, width * 9 / 16)
                    TweenService:Create(WindowFrame, TweenInfo.new(0.05), { Size = Offset }):Play()
                    WindowSignal.Config.Scale = Offset
                end
            end))
        end

        local dragToggle, dragSpeed = nil, 0.2
        local dragStart, startPos = nil, nil
        local function updateInput(input)
            local delta = input.Position - dragStart
            local position = UDim2.new(startPos.X.Scale, math.max(startPos.X.Offset + delta.X, -10), startPos.Y.Scale, startPos.Y.Offset + delta.Y)
            TweenService:Create(WindowFrame, TweenInfo.new(dragSpeed), { Position = position }):Play()
        end
        Header.InputBegan:Connect(function(input)
            if (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
                dragToggle = true
                dragStart = input.Position
                startPos = WindowFrame.Position
                input.Changed:Connect(function()
                    if input.UserInputState == Enum.UserInputState.End then dragToggle = false end
                end)
            end
        end)
        NeverZen:Track(UserInputService.InputChanged:Connect(function(input)
            if (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) and dragToggle then updateInput(input) end
        end))

        return WindowSignal
    end

    function NeverZen:UpdateHighlightColor()
        for _, func in ipairs(NeverZen.HighlightUpdateFunctions) do pcall(func) end
    end

    function NeverZen:CreateNotifier()
        local Content = Instance.new("ScreenGui")
        local Notification = Instance.new("Frame")
        local UIListLayout = Instance.new("UIListLayout")
        Content.Name = NeverZen:RandomString()
        Content.Parent = UI_PARENT
        Content.ResetOnSpawn = false
        Content.IgnoreGuiInset = true
        Content.ZIndexBehavior = Enum.ZIndexBehavior.Global
        table.insert(NeverZen.Guis, Content)
        NeverZen.ProtectGui(Content)
        Notification.Parent = Content
        Notification.AnchorPoint = Vector2.new(1,1)
        Notification.BackgroundTransparency = 1
        Notification.BorderSizePixel = 0
        Notification.Position = UDim2.new(1,-5,1,-5)
        Notification.Size = UDim2.new(0,220,0,65)
        Notification.ZIndex = 100
        UIListLayout.Parent = Notification
        UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
        UIListLayout.SortOrder = Enum.SortOrder.LayoutOrder
        UIListLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
        UIListLayout.Padding = UDim.new(0,5)
        return {
            new = function(head, body, duration)
                local Notify = Instance.new("Frame")
                local UICorner = Instance.new("UICorner")
                local UIStroke = Instance.new("UIStroke")
                local Header = Instance.new("TextLabel")
                local Body = Instance.new("TextLabel")
                Notify.Parent = Notification
                Notify.BackgroundColor3 = NeverZen.Theme.WindowBackgroundColor
                Notify.BackgroundTransparency = 0.1
                Notify.BorderSizePixel = 0
                Notify.Size = UDim2.new(0,0,0,0)
                Notify.ClipsDescendants = true
                UICorner.CornerRadius = UDim.new(0,4)
                UICorner.Parent = Notify
                UIStroke.Color = NeverZen.Theme.BackgroundColor
                UIStroke.Parent = Notify
                Header.Parent = Notify
                Header.BackgroundTransparency = 1
                Header.Position = UDim2.new(0,5,0,2)
                Header.Size = UDim2.new(1,-10,0,20)
                Header.Font = Enum.Font.GothamBold
                Header.Text = head
                Header.TextColor3 = Color3.fromRGB(255,255,255)
                Header.TextSize = 14
                Header.TextTransparency = 0.1
                Header.TextXAlignment = Enum.TextXAlignment.Left
                Body.Parent = Notify
                Body.BackgroundTransparency = 1
                Body.Position = UDim2.new(0,5,0,22)
                Body.Size = UDim2.new(1,-10,1,-25)
                Body.Font = Enum.Font.GothamMedium
                Body.Text = body
                Body.TextColor3 = Color3.fromRGB(255,255,255)
                Body.TextSize = 11
                Body.TextTransparency = 0.5
                Body.TextXAlignment = Enum.TextXAlignment.Left
                Body.TextYAlignment = Enum.TextYAlignment.Top

                local Min = TextService:GetTextSize(Header.Text, Header.TextSize, Header.Font, Vector2.new(math.huge, math.huge))
                local scale = TextService:GetTextSize(Body.Text, Body.TextSize, Body.Font, Vector2.new(math.huge, math.huge))
                Notify.Size = UDim2.new(0, math.clamp(scale.X + 25, Min.X + 10, 10000), 0, 0)
                TweenService:Create(Notify, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
                    Size = UDim2.new(0, math.clamp(scale.X + 25, Min.X + 10, 10000), 0, scale.Y + 25)
                }):Play()
                task.delay(((duration or 5) - 0.3), function()
                    TweenService:Create(Notify, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
                        Size = UDim2.new(0,0,0, scale.Y + 25)
                    }):Play()
                    task.wait(.3)
                    Notify:Destroy()
                end)
            end,
        }
    end

    function NeverZen:Unload()
        for i,v in next, NeverZen.Cleanups do pcall(v) end
        table.clear(NeverZen.Cleanups)
        for i,v in next, NeverZen.Connections do pcall(function() v:Disconnect() end) end
        table.clear(NeverZen.Connections)
        for i,v in next, NeverZen.Guis do pcall(function() v:Destroy() end) end
        table.clear(NeverZen.Guis)
    end
end

local NZNotification = NeverZen:CreateNotifier()
local function notify(head, message, duration)
    pcall(function() NZNotification.new(head, message, duration or 3) end)
end

local Macro_On = false
local macroSending = false
local OnNativeParry = nil
local SpamRPS = 200
local MacroKey = Enum.KeyCode.E
local MacroKeyMode = "Toggle"
local SafeMode = true
local AnimationFix = true

local legitSending = false
local LegitMode_On = false
local LegitModeCPS = 20
local LegitSafeMode = true
local LegitBlockKey = Enum.KeyCode.F
local LegitMode_TimeAccumulator = 0

local legitLastSent = 0

local R = (function()
    local on = false
    local startPPS, afterParries, speed, maxPPS = 10, 10, 20, 60
    local rate, parries = 10, 0

    local function ceiling()
        local startValue = math.clamp(tonumber(startPPS) or 10, 1, 1000)
        local maxValue = math.clamp(tonumber(maxPPS) or 60, 1, 1000)
        return math.max(maxValue, startValue)
    end

    local function reset()
        rate = math.clamp(tonumber(startPPS) or 10, 1, 1000)
        parries = 0
    end

    local function effectiveCPS()
        local target = math.clamp(SpamRPS or 200, 5, 500)
        if not on then return target end
        return math.clamp(rate, 1, ceiling())
    end

    local function fraction()
        if not on then return 1 end
        local top = ceiling()
        if top <= 0 then return 0 end
        return math.clamp(rate / top, 0, 1)
    end

    local function countParries(fires)
        if not on or type(fires) ~= "number" or fires <= 0 then return end
        parries += fires
    end

    local function update(dt)
        if not on then return end
        if not Macro_On then
            reset()
            return
        end
        if type(dt) ~= "number" or dt ~= dt or dt <= 0 then return end
        local startValue = math.clamp(tonumber(startPPS) or 10, 1, 1000)
        if parries < (tonumber(afterParries) or 0) then
            rate = startValue
            return
        end
        local step = math.min(dt, 0.25) * math.max(tonumber(speed) or 0, 0)
        rate = math.clamp(math.max(rate, startValue) + step, startValue, ceiling())
    end

    return {
        update = update,
        reset = reset,
        effectiveCPS = effectiveCPS,
        fraction = fraction,
        countParries = countParries,
        ceiling = ceiling,
        on = function() return on end,
        setOn = function(value) on = value == true end,
        startPPS = function() return startPPS end,
        setStartPPS = function(value)
            startPPS = math.clamp(math.floor((tonumber(value) or 10) + 0.5), 1, 500)
            if not Macro_On then rate = startPPS end
            return startPPS
        end,
        afterParries = function() return afterParries end,
        setAfterParries = function(value)
            afterParries = math.clamp(math.floor((tonumber(value) or 10) + 0.5), 0, 500)
            return afterParries
        end,
        speed = function() return speed end,
        setSpeed = function(value)
            speed = math.clamp(math.floor((tonumber(value) or 20) + 0.5), 1, 200)
            return speed
        end,
        maxPPS = function() return maxPPS end,
        setMaxPPS = function(value)
            maxPPS = math.clamp(math.floor((tonumber(value) or 60) / 5 + 0.5) * 5, 5, 500)
            if rate > ceiling() then rate = ceiling() end
            return maxPPS
        end,
        clampRate = function() if rate > ceiling() then rate = ceiling() end end,
    }
end)()

local TB_On = false
local TBKey = Enum.KeyCode.R
local TBKeyMode = "Toggle"
local AnimFix_TB = true

local RemoteStatusLabel, TokenStatusLabel
local _remote, _args, _fireServer = nil, nil, nil
-- Pry builds token/key/MAC/header itself, so the send gates below cannot rely
-- on the GC-scraped token any more: _token nil always meant "never send",
-- which is what silently killed bliss's MacroBurst.
local _token, _tokenFound = true, true
local _tokenAttempts = 0
local MAX_TOKEN_ATTEMPTS = 8

local function findToken()
    if _tokenFound then return true end
    pcall(function()
        if not getgc then return end
        for _, fn in getgc(true) do
            if type(fn) == "function" then
                local ok, source = pcall(debug.info, fn, "s")
                if ok and source and source:find("PRY", 1, true) then
                    local ok2, upvalues = pcall(getupvalues, fn)
                    if ok2 and type(upvalues) == "table" then
                        for _, value in pairs(upvalues) do
                            if type(value) == "function" then
                                _token = value
                                _tokenFound = true
                                return
                            end
                        end
                    end
                end
            end
        end
    end)
    return _tokenFound
end

local scheduleTokenRetry
function scheduleTokenRetry()
    if not alive or _tokenFound then return end
    if _tokenAttempts >= MAX_TOKEN_ATTEMPTS then
        if TokenStatusLabel then TokenStatusLabel:SetValue("AC: bypass failed after retries") end
        notify("BLISS", "AC bypass failed after retries", 4)
        return
    end
    _tokenAttempts += 1
    task.delay(1.5, function()
        if not alive then return end
        if findToken() then
            if TokenStatusLabel then TokenStatusLabel:SetValue("AC: bypassed") end
        else
            scheduleTokenRetry()
        end
    end)
end

task.defer(function()
    if not alive then return end
    if findToken() then
        if TokenStatusLabel then TokenStatusLabel:SetValue("AC: bypassed") end
    else
        scheduleTokenRetry()
    end
end)

local _tokenBuf = buffer.create(16)
local function tokenize(uid)
    if not _tokenFound or type(_token) ~= "function" then return "" end
    local time = tostring(math.floor(Workspace:GetServerTimeNow() * 100))
    local ok, key = pcall(_token, uid, "TIME")
    if not ok or type(key) ~= "string" or #key == 0 then return "" end
    local length, keyLength = #time, #key
    for i = 1, length do
        local byte = (string.byte(time, i) + i) % 256
        local keyByte = string.byte(key, (i - 1) % keyLength + 1)
        buffer.writeu8(_tokenBuf, i - 1, bit32.bxor(byte, keyByte))
    end
    return buffer.readstring(_tokenBuf, 0, length)
end

local function captureRemote(remote, args)
    -- only reachable if something else replays a parry through game's metatable;
    -- bliss no longer hooks it, so this is a no-op safety net
    if _remote or type(args) ~= "table" or #args < 8 then return end
    if typeof(args[5]) ~= "CFrame" or type(args[6]) ~= "table" or type(args[7]) ~= "table" then
        return
    end
    _remote = remote
    _args = args
    pcall(function() _fireServer = oldIndex and oldIndex(remote, "FireServer") or remote.FireServer end)
    pcall(function()
        if RemoteStatusLabel then RemoteStatusLabel:SetValue("Remote: hooked — " .. remote.Name) end
        notify("BLISS", "Remote hooked: " .. remote.Name, 2)
    end)
end

-- The remote hook that used to live here is gone. It sat on game's metatable,
-- waited for a real parry to go past and copied the remote out of it; Pry
-- resolves the same module by reflection, so nothing has to be sniffed.
-- These three stay nil/0 because captureRemote and the send sites still read
-- them, and `oldIndex` must stay nil so no call site tries to call it.
local hookedMT, oldIndex, indexHook = nil, nil, nil

local function GetCharacter()
    return LocalPlayer.Character
end

local function IsBlockLegit()
    local character = GetCharacter()
    if not character or not character.Parent then return false end
    if character:GetAttribute("Stunned") then return false end
    if character:GetAttribute("DoNotParry") then return false end
    local aliveFolder = Workspace:FindFirstChild("Alive")
    local deadFolder = Workspace:FindFirstChild("Dead")
    local inAlive = aliveFolder and character.Parent == aliveFolder
    local inDead = deadFolder and character.Parent == deadFolder
    local lobbyParry = LocalPlayer:GetAttribute("LobbyParry")
    local lobbyTraining = LocalPlayer:GetAttribute("LobbyTraining")
    if not inAlive and not (lobbyParry or (lobbyTraining and inDead)) then return false end
    if lobbyParry and LocalPlayer:GetAttribute("InLobbyParryCooldown") then return false end
    return true
end

-- ===================== PRY protocol backend (spliced) =====================
-- The hook is gone: no getrawmetatable, no waiting for a parry to copy. Pry
-- resolves the game's PRY module by reflection and builds each parry itself --
-- header args packed, key32 from xorBuf(k1, k2), blake2sMac, base32, then the
-- box_k1/box_k2/box_seq rotation after a successful fire. bliss keeps deciding
-- when and where to aim; Pry is what puts it on the wire.
local _prySend, _pryRemote, _pryReady
do
--!nonstrict
-- made entirely by @eltxq - completely open-source for everyone.
-- resolves the blade ball PRY module and parry remote.

if not game:IsLoaded() then
    game.Loaded:Wait()
end

type GenericMap = { [string]: any }

local env: GenericMap = (getgenv and getgenv()) or _G

do
    local previous = rawget(env, 'RemoteTesting')
    if type(previous) == 'table' and type(previous.Destroy) == 'function' then
        pcall(previous.Destroy)
    end
end

local clone_ref: (instance: any) -> any = cloneref or function(instance: any): any
    return instance
end

local Services = setmetatable({} :: GenericMap, {
    __index = function(self: GenericMap, name: string): any
        local service = clone_ref(game:GetService(name))
        rawset(self, name, service)
        return service
    end,
})

local table_unpack: (...any) -> ...any = table.unpack or (unpack :: any)
local table_create: (count: number) -> { any } = table.create or function(_count: number): { any }
    return {}
end
local table_pack: (...any) -> { n: number, [number]: any } = table.pack or function(...): { n: number, [number]: any }
    return { n = select('#', ...), ... }
end

export type ConnectionLike = {
    Disconnect: (self: ConnectionLike) -> (),
}

export type FnMeta = {
    present: boolean,
    kind: string,
    name: string?,
    source: string?,
    linedefined: number?,
    nups: number?,
    upvalueEntries: number?,
    constantCount: number?,
}

export type TopClosureMeta = FnMeta & {
    expectedCaller: string?,
    expectedCallerEscaped: string?,
    watchlist: { string }?,
    tamperCodes: { string }?,
}

export type BoxSummary = {
    value: any,
    isBox: boolean,
    boxIndex: any,
    rawType: string,
}

export type MacInfo = {
    macMode: string,
    alphabet: string?,
    macFormat: string?,
}

export type FmtInfo = {
    msgSeparator: string?,
    msgSeparatorEscaped: string?,
    msgFormat: string?,
}

export type HeaderInfo = {
    headerMode: string,
    headerArity: number?,
    headerProbeSource: string,
    headerPackFormat: string?,
}

export type BlockInputReportInfo = {
    found: boolean,
    path: string?,
    requiredOk: boolean,
    _lastSentInputType: any,
    hasSend: boolean,
    error: any?,
}

export type SlotSummary = {
    rawType: string,
    isBox: boolean,
    boxIndex: any,
    valueType: string,
}

export type PryRefs = {
    swordsController: Instance?,
    pryMod: Instance?,
    birMod: Instance?,
    pryReq: ((...any) -> ...any)?,
    pryReqErr: string?,
    top: { any }?,
    topSlot: any,
    topFoundBy: string?,
    u5: ((...any) -> ...any)?,
    u5_31: { any }?,
    u5Slot: any,
    u5FoundBy: string?,
    top1: ((...any) -> ...any)?,
    top3: ((...any) -> ...any)?,
    top4Raw: any,
    top6Raw: any,
    boxSeq: { any }?,
    xorBuf: ((a: buffer, b: buffer) -> buffer)?,
    boxK1: { any }?,
    boxK2: { any }?,
    serializeArgs: ((...any) -> string)?,
    toBase32: ((digest: buffer) -> string)?,
    blake2sMac: ((key: buffer, message: string) -> buffer)?,
    fmtMsg: ((seq: number, ts: number, token: string, ser: string) -> string)?,
    randBuf: ((size: number) -> buffer)?,
    reorder: ((seq: number, ts: number, mac: string, ser: string) -> ...any)?,
    slot11: any,
    rng: any,
    remoteBox: { any }?,
    boxSeed: any,
}

export type ExtractInfo = {
    placeId: number,
    placeVersion: number,
    jobId: string,
    swordsControllerNameEscaped: string?,
    swordsControllerPathEscaped: string?,
    pryPathEscaped: string?,
    pryReqPresent: boolean,
    pryReqError: string?,
    topSlot: any,
    topFoundBy: string?,
    u5Slot: any,
    u5FoundBy: string?,
    top: { [number]: TopClosureMeta | BoxSummary | FnMeta },
    top1: TopClosureMeta,
    top3: TopClosureMeta,
    top4: any,
    top6: any,
    u3_watchlist: { string }?,
    u3_expectedCaller: string?,
    u3_expectedCallerEscaped: string?,
    tamperCodes: { string }?,
    remoteName: string?,
    remoteFullName: string?,
    remoteClass: string?,
    k1Hex: string?,
    k2Hex: string?,
    key32Hex: string?,
    seq: any,
    seed: any,
    slot11: any,
    macMode: string,
    macFormat: string?,
    alphabet: string?,
    msgSeparatorEscaped: string?,
    msgFormat: string?,
    headerMode: string,
    headerArity: number?,
    headerProbeSource: string,
    headerPackFormat: string?,
    blake2sIV: { number }?,
    token: string,
    tokenSource: string,
    useBall2: boolean,
    useBall2Source: string,
    blockInputReport: BlockInputReportInfo,
    u5Slots: { [number]: SlotSummary },
}

export type ParryOptions = {
    useBall2: boolean?,
    camCF: CFrame?,
    lookRayCF: CFrame?,
    mouseVec: (Vector2 | { number })?,
    isVR: boolean?,
    targets: { [string]: Vector3 }?,
    parryArg1: number?,
    parryDuration: number?,
    token: string?,
    dryRun: boolean?,
    syncInputReport: boolean?,
    reason: string?,
}

export type InputSyncResult = {
    attempted: boolean,
    synced: boolean,
    alreadySet: boolean,
    arg: string?,
    argSource: string?,
    err: string?,
}

export type ParryResult = {
    ok: boolean,
    error: string?,
    dryRun: boolean?,
    reason: string?,
    mode: string?,
    useBall2: boolean?,
    useBall2Source: string?,
    remoteName: string?,
    remoteFullName: string?,
    seq: number?,
    prevSeq: number?,
    ts: number?,
    token: string?,
    mac: string?,
    msg: string?,
    escapedMsg: string?,
    serialized: string?,
    escapedSerialized: string?,
    key32Hex: string?,
    prevK1Hex: string?,
    prevK2Hex: string?,
    nextK1Hex: string?,
    nextK2Hex: string?,
    headerCount: number?,
    headerSource: string?,
    headerArgs: { any }?,
    totalArgCount: number?,
    payloadN: number?,
    payloadArgs: { any }?,
    parryDuration: number?,
    targetsCount: number?,
    mouseVec: { number }?,
    mouseSource: string?,
    camCF: CFrame?,
    lookRayCF: CFrame?,
    isVR: boolean?,
    inputReportSync: InputSyncResult?,
    fireOk: boolean?,
    fireErr: string?,
}

export type StateSnapshot = {
    initialized: boolean,
    destroyed: boolean,
    parryCount: number,
    lastParryClock: number,
    lastExtract: ExtractInfo?,
    lastParryResult: ParryResult?,
    connectionCount: number,
    liveSeq: any,
    liveK1Hex: string?,
    liveK2Hex: string?,
    liveKey32Hex: string?,
    remoteName: string?,
    jobId: string,
}

export type RemoteTestingApi = {
    Extract: () -> ExtractInfo,
    PrintDetails: (info: ExtractInfo?) -> ExtractInfo,
    Parry: (opts: ParryOptions?) -> ParryResult,
    GetState: () -> StateSnapshot,
    Destroy: () -> (),
}

local Constants = {
    DEFAULT_TOKEN = 'OK',
    DEFAULT_PARRY_DURATION = 0.5,
    TAMPER_CODES = {
        P1 = true,
        P2 = true,
        P3 = true,
    } :: { [string]: boolean },
    WATCHLIST_KNOWN = {
        writefile = true,
        getupvalues = true,
        getrenv = true,
        cloneref = true,
        hookfunction = true,
        getgc = true,
        getconnections = true,
    } :: { [string]: boolean },
    KNOWN_MSG_SEPARATORS = {
        ['\030'] = true,
        ['|'] = true,
        [':'] = true,
        [';'] = true,
        [','] = true,
        ['\t'] = true,
    } :: { [string]: boolean },
}

local RuntimeState = {
    destroyed = false,
    parry_count = 0,
    last_parry_clock = 0,
    last_extract = nil :: ExtractInfo?,
    last_parry_result = nil :: ParryResult?,
    connections = {} :: { ConnectionLike },
    cached_refs = nil :: PryRefs?,
    api = nil :: RemoteTestingApi?,
    verbose = type(rawget(env, 'RemoteTestingOpts')) == 'table'
        and rawget(env, 'RemoteTestingOpts').verbose == true,
}

function RuntimeState.add_connection(conn: ConnectionLike?): ConnectionLike?
    if not conn then
        return nil
    end

    table.insert(RuntimeState.connections, conn)
    return conn
end

function RuntimeState.clear_connections()
    for i = #RuntimeState.connections, 1, -1 do
        local conn = RuntimeState.connections[i]
        RuntimeState.connections[i] = nil
        if conn then
            pcall(function()
                conn:Disconnect()
            end)
        end
    end
end

local Utils = {}

function Utils.type_of_safe(value: any): string
    if typeof then
        local ok, resolved = pcall(typeof, value)
        if ok then
            return resolved
        end
    end

    return type(value)
end

function Utils.escape_printable(value: any): string
    if type(value) ~= 'string' then
        return tostring(value)
    end

    return (string.gsub(value, '[%c\\\127-\255]', function(ch: string): string
        if ch == '\\' then
            return '\\\\'
        end
        return string.format('\\%03d', string.byte(ch))
    end))
end

function Utils.get_full_name_safe(instance: Instance?): string?
    if not instance then
        return nil
    end

    local ok, full_name = pcall(function(): string
        return instance:GetFullName()
    end)

    return if ok then full_name else instance.Name
end

function Utils.is_buffer(value: any): boolean
    if value == nil then
        return false
    end
    if Utils.type_of_safe(value) == 'buffer' then
        return true
    end
    if buffer and buffer.len then
        local ok, len = pcall(buffer.len, value)
        return ok and type(len) == 'number'
    end

    return false
end

function Utils.buffer_to_hex(buf: any): string?
    if not Utils.is_buffer(buf) or not (buffer and buffer.len and buffer.readu8) then
        return nil
    end

    local ok_len, len = pcall(buffer.len, buf)
    if not ok_len or type(len) ~= 'number' then
        return nil
    end

    local hex = table_create(len) :: { string }
    for i = 0, len - 1 do
        hex[i + 1] = string.format('%02x', buffer.readu8(buf, i))
    end

    return table.concat(hex)
end

function Utils.xor_buffers_pure(buf_a: any, buf_b: any): buffer?
    if not (Utils.is_buffer(buf_a) and Utils.is_buffer(buf_b)) then
        return nil
    end
    if not (buffer and buffer.len and buffer.readu8 and buffer.create and buffer.writeu8 and bit32 and bit32.bxor) then
        return nil
    end

    local ok_a, len_a = pcall(buffer.len, buf_a)
    local ok_b, len_b = pcall(buffer.len, buf_b)
    if not ok_a or not ok_b or len_a ~= len_b or len_a <= 0 then
        return nil
    end

    local out = buffer.create(len_a)
    for i = 0, len_a - 1 do
        buffer.writeu8(out, i, bit32.bxor(buffer.readu8(buf_a, i), buffer.readu8(buf_b, i)))
    end

    return out
end

function Utils.read_box(value: any): (any, any, boolean)
    if type(value) ~= 'table' then
        return value, nil, false
    end

    local slot4 = rawget(value, 4)
    if slot4 ~= nil then
        return slot4, 4, true
    end

    for k, item in pairs(value) do
        if item ~= nil then
            return item, k, true
        end
    end

    return nil, 4, true
end

function Utils.format_value(value: any, depth: number?, visited: { [any]: boolean }?): string
    local current_depth = depth or 0
    local seen = visited or {}
    local value_type = Utils.type_of_safe(value)

    if value_type == 'nil' then
        return 'nil'
    end
    if value_type == 'boolean' or value_type == 'number' then
        return tostring(value)
    end
    if value_type == 'string' then
        return '"' .. Utils.escape_printable(value) .. '"'
    end
    if value_type == 'Vector3' then
        local v3 = value :: Vector3
        return string.format('Vector3(%.3f, %.3f, %.3f)', v3.X, v3.Y, v3.Z)
    end
    if value_type == 'CFrame' then
        local cf = value :: CFrame
        local p, lv = cf.Position, cf.LookVector
        return string.format('CFrame(pos=(%.3f, %.3f, %.3f), look=(%.3f, %.3f, %.3f))', p.X, p.Y, p.Z, lv.X, lv.Y, lv.Z)
    end
    if value_type ~= 'table' then
        return tostring(value)
    end
    if seen[value] then
        return '<cycle>'
    end
    if current_depth >= 2 then
        return '<table:' .. tostring(#value) .. '>'
    end

    seen[value] = true
    local parts: { string } = {}
    local count = 0

    for k, entry in pairs(value) do
        count += 1
        if count > 12 then
            table.insert(parts, '...')
            break
        end
        local key_str = if type(k) == 'string' then Utils.escape_printable(k) else tostring(k)
        table.insert(parts, key_str .. '=' .. Utils.format_value(entry, current_depth + 1, seen))
    end

    seen[value] = nil
    return '{ ' .. table.concat(parts, ', ') .. ' }'
end

function Utils.format_blake2s_iv(iv: { number }?): string
    if type(iv) ~= 'table' then
        return 'nil'
    end

    local parts = table_create(#iv) :: { string }
    for i, n in ipairs(iv) do
        if type(n) == 'number' then
            local unsigned = if n < 0 then n + 4294967296 else n
            parts[i] = string.format('0x%08x(%d)', unsigned, n)
        else
            parts[i] = tostring(n)
        end
    end

    return '[ ' .. table.concat(parts, ', ') .. ' ]'
end

local Reflection = {}

function Reflection.get_info(fn: any): GenericMap?
    if type(fn) ~= 'function' then
        return nil
    end

    if getinfo then
        local ok, res = pcall(getinfo, fn)
        if ok and type(res) == 'table' then
            return res
        end
    end

    if debug and debug.getinfo then
        local ok, res = pcall(debug.getinfo, fn)
        if ok and type(res) == 'table' then
            return res
        end
    end

    if debug and debug.info then
        local ok, src, line, name = pcall(debug.info, fn, 'sln')
        if ok then
            local ok_a, nparams, is_vararg = pcall(debug.info, fn, 'a')
            return {
                source = src,
                currentline = line,
                name = name,
                nparams = if ok_a then nparams else nil,
                is_vararg = if ok_a then is_vararg else nil,
            }
        end
    end

    return nil
end

function Reflection.get_upvalues(fn: any): { [number]: any }
    if type(fn) ~= 'function' then
        return {}
    end

    if getupvalues then
        local ok, res = pcall(getupvalues, fn)
        if ok and type(res) == 'table' then
            return res
        end
    end

    if debug and debug.getupvalues then
        local ok, res = pcall(debug.getupvalues, fn)
        if ok and type(res) == 'table' then
            return res
        end
    end

    local out: { [number]: any } = {}
    local get_up = getupvalue or (debug and debug.getupvalue)
    if not get_up then
        return out
    end

    local info = Reflection.get_info(fn)
    local max_up = if info and type(info.nups) == 'number' and info.nups > 0 then info.nups else 64

    for i = 1, max_up do
        local packed = table_pack(pcall(get_up, fn, i))
        if not packed[1] then
            continue
        end

        local val_count = packed.n - 1
        if val_count >= 2 and packed[2] ~= nil then
            out[i] = packed[3]
        elseif val_count == 1 and packed[2] ~= nil then
            out[i] = packed[2]
        end
    end

    return out
end

function Reflection.get_constants(fn: any): { [number]: any }
    if type(fn) ~= 'function' then
        return {}
    end

    local get_consts = getconstants or (debug and debug.getconstants)
    if get_consts then
        local ok, res = pcall(get_consts, fn)
        if ok and type(res) == 'table' then
            return res
        end
    end

    local out: { [number]: any } = {}
    local get_const = getconstant or (debug and debug.getconstant)
    if not get_const then
        return out
    end

    for i = 1, 256 do
        local ok, val = pcall(get_const, fn, i)
        if not ok then
            break
        end
        if val ~= nil then
            out[i] = val
        end
    end

    return out
end

function Reflection.safe_require(mod: Instance?): (boolean, any)
    if not mod or not mod:IsA('ModuleScript') then
        return false, 'missing or not a ModuleScript'
    end

    local ok, res = pcall(require, mod)
    if ok then
        return true, res
    end

    if getthreadidentity and setthreadidentity then
        local ok_id, prev_id = pcall(getthreadidentity)
        if ok_id and type(prev_id) == 'number' and prev_id < 7 then
            pcall(setthreadidentity, 8)
            local ok2, res2 = pcall(require, mod)
            pcall(setthreadidentity, prev_id)
            if ok2 then
                return true, res2
            end
            return false, tostring(res2)
        end
    end

    return false, tostring(res)
end

local PryLocator = {}

function PryLocator.find_swords_controller(): Instance?
    local controllers = Services.ReplicatedStorage:FindFirstChild('Controllers')
    if not controllers then
        return nil
    end

    for _, child in ipairs(controllers:GetChildren()) do
        if string.match(child.Name, '^SwordsController') then
            return child
        end
    end

    return nil
end

function PryLocator.score_u5_table(tbl: any): number
    if type(tbl) ~= 'table' then
        return 0
    end

    local score = 0
    if type(Utils.read_box(rawget(tbl, 1))) == 'number' then
        score += 2
    end
    if type(rawget(tbl, 2)) == 'function' then
        score += 1
    end
    if Utils.is_buffer(Utils.read_box(rawget(tbl, 3))) then
        score += 3
    end
    if Utils.is_buffer(Utils.read_box(rawget(tbl, 4))) then
        score += 3
    end

    for idx = 5, 10 do
        if type(rawget(tbl, idx)) == 'function' then
            score += 1
        end
    end

    if Utils.type_of_safe(rawget(tbl, 12)) == 'Random' then
        score += 1
    end

    local remote_val = Utils.read_box(rawget(tbl, 13))
    if Utils.type_of_safe(remote_val) == 'Instance' and remote_val:IsA('RemoteEvent') then
        score += 3
    end
    if type(Utils.read_box(rawget(tbl, 14))) == 'number' then
        score += 1
    end

    return score
end

function PryLocator.is_u5_table(tbl: any): boolean
    if type(tbl) ~= 'table' then
        return false
    end

    local seq_val = Utils.read_box(rawget(tbl, 1))
    local k1_val = Utils.read_box(rawget(tbl, 3))
    local k2_val = Utils.read_box(rawget(tbl, 4))
    local remote_val = Utils.read_box(rawget(tbl, 13))

    return type(seq_val) == 'number'
        and type(rawget(tbl, 2)) == 'function'
        and Utils.is_buffer(k1_val)
        and Utils.is_buffer(k2_val)
        and type(rawget(tbl, 5)) == 'function'
        and type(rawget(tbl, 6)) == 'function'
        and type(rawget(tbl, 7)) == 'function'
        and type(rawget(tbl, 8)) == 'function'
        and type(rawget(tbl, 9)) == 'function'
        and Utils.type_of_safe(remote_val) == 'Instance'
        and remote_val:IsA('RemoteEvent')
end

function PryLocator.find_u5_table(u5_fn: any): ({ any }?, any, string)
    if type(u5_fn) ~= 'function' then
        return nil, nil, 'u5_not_function'
    end

    local upvalues = Reflection.get_upvalues(u5_fn)
    local primary = upvalues[31]
    if PryLocator.is_u5_table(primary) then
        return primary, 31, 'primary_slot_31'
    end

    local best_tbl: { any }? = nil
    local best_slot: any = nil
    local best_score = 0

    for slot, val in pairs(upvalues) do
        if PryLocator.is_u5_table(val) then
            return val, slot, 'structural_scan'
        end

        local score = PryLocator.score_u5_table(val)
        if score > best_score then
            best_score = score
            best_tbl = val
            best_slot = slot
        end
    end

    if best_tbl and best_score >= 11 then
        return best_tbl, best_slot, 'structural_partial_score_' .. tostring(best_score)
    end

    return nil, nil, 'not_found'
end

function PryLocator.find_top_table(pry_req: any): ({ any }?, any, string, { any }?, any, string)
    if type(pry_req) ~= 'function' then
        return nil, nil, 'pryReq_not_function', nil, nil, 'not_found'
    end

    local upvalues = Reflection.get_upvalues(pry_req)
    local primary = upvalues[31]
    if type(primary) == 'table' and type(rawget(primary, 5)) == 'function' then
        local u5_tbl, u5_slot, u5_mode = PryLocator.find_u5_table(rawget(primary, 5))
        if u5_tbl then
            return primary, 31, 'primary_slot_31', u5_tbl, u5_slot, u5_mode
        end
    end

    for slot, val in pairs(upvalues) do
        if type(val) ~= 'table' or type(rawget(val, 5)) ~= 'function' then
            continue
        end

        local u5_tbl, u5_slot, u5_mode = PryLocator.find_u5_table(rawget(val, 5))
        if u5_tbl then
            return val, slot, 'structural_scan', u5_tbl, u5_slot, u5_mode
        end
    end

    if type(primary) == 'table' and type(rawget(primary, 1)) == 'function' and type(rawget(primary, 3)) == 'function' then
        return primary, 31, 'primary_slot_31_unverified_u5', nil, nil, 'not_found'
    end

    return nil, nil, 'not_found', nil, nil, 'not_found'
end

function PryLocator.resolve_refs(force_refresh: boolean?): PryRefs
    if not force_refresh and RuntimeState.cached_refs then
        local cached = RuntimeState.cached_refs
        if cached.u5_31 and cached.pryMod and cached.pryMod.Parent ~= nil then
            return cached
        end
    end

    local swords_controller = PryLocator.find_swords_controller()
    local pry_mod = if swords_controller then swords_controller:FindFirstChild('PRY') else nil
    local bir_mod = if swords_controller then swords_controller:FindFirstChild('BlockInputReport') else nil

    local refs: PryRefs = {
        swordsController = swords_controller,
        pryMod = pry_mod,
        birMod = bir_mod,
        pryReq = nil,
        pryReqErr = nil,
        top = nil,
        topSlot = nil,
        topFoundBy = nil,
        u5 = nil,
        u5_31 = nil,
        u5Slot = nil,
        u5FoundBy = nil,
        top1 = nil,
        top3 = nil,
        top4Raw = nil,
        top6Raw = nil,
        boxSeq = nil,
        xorBuf = nil,
        boxK1 = nil,
        boxK2 = nil,
        serializeArgs = nil,
        toBase32 = nil,
        blake2sMac = nil,
        fmtMsg = nil,
        randBuf = nil,
        reorder = nil,
        slot11 = nil,
        rng = nil,
        remoteBox = nil,
        boxSeed = nil,
    }

    if not pry_mod or not pry_mod:IsA('ModuleScript') then
        refs.pryReqErr = 'PRY ModuleScript not found under SwordsController'
        return refs
    end

    local ok_req, pry_req = Reflection.safe_require(pry_mod)
    if not ok_req or type(pry_req) ~= 'function' then
        refs.pryReqErr = 'require(PRY) failed: ' .. tostring(pry_req)
        return refs
    end
    refs.pryReq = pry_req

    local top, top_slot, top_found_by, u5_31, u5_slot, u5_found_by = PryLocator.find_top_table(pry_req)
    refs.top = top
    refs.topSlot = top_slot
    refs.topFoundBy = top_found_by
    refs.u5_31 = u5_31
    refs.u5Slot = u5_slot
    refs.u5FoundBy = u5_found_by

    if type(top) == 'table' then
        refs.top1 = rawget(top, 1)
        refs.top3 = rawget(top, 3)
        refs.top4Raw = rawget(top, 4)
        refs.u5 = rawget(top, 5)
        refs.top6Raw = rawget(top, 6)
    end

    if type(u5_31) == 'table' then
        refs.boxSeq = rawget(u5_31, 1)
        refs.xorBuf = rawget(u5_31, 2)
        refs.boxK1 = rawget(u5_31, 3)
        refs.boxK2 = rawget(u5_31, 4)
        refs.serializeArgs = rawget(u5_31, 5)
        refs.toBase32 = rawget(u5_31, 6)
        refs.blake2sMac = rawget(u5_31, 7)
        refs.fmtMsg = rawget(u5_31, 8)
        refs.randBuf = rawget(u5_31, 9)
        refs.reorder = rawget(u5_31, 10)
        refs.slot11 = rawget(u5_31, 11)
        refs.rng = rawget(u5_31, 12)
        refs.remoteBox = rawget(u5_31, 13)
        refs.boxSeed = rawget(u5_31, 14)
    end

    RuntimeState.cached_refs = refs
    return refs
end

local PryInspector = {}

function PryInspector.inspect_fn_meta(fn: any): FnMeta
    if type(fn) ~= 'function' then
        return { present = false, kind = Utils.type_of_safe(fn) }
    end

    local info = Reflection.get_info(fn) or {}
    local up_count = 0
    for _ in pairs(Reflection.get_upvalues(fn)) do
        up_count += 1
    end

    local const_count = 0
    for _ in pairs(Reflection.get_constants(fn)) do
        const_count += 1
    end

    return {
        present = true,
        kind = 'function',
        name = info.name or info.n or '',
        source = info.source or info.short_src or '',
        linedefined = info.linedefined or info.currentline,
        nups = info.nups or up_count,
        upvalueEntries = up_count,
        constantCount = const_count,
    }
end

function PryInspector.collect_watchlist(tbl: any): ({ string }?, number)
    if type(tbl) ~= 'table' then
        return nil, 0
    end

    local list: { string } = {}
    local seen: { [string]: boolean } = {}
    local known_hits = 0
    local total_strings = 0

    for k, v in pairs(tbl) do
        if type(v) == 'string' and not Constants.TAMPER_CODES[v] then
            total_strings += 1
            if Constants.WATCHLIST_KNOWN[v] then
                known_hits += 1
            end
        elseif type(k) == 'string' and not Constants.TAMPER_CODES[k] and (v == true or type(v) == 'number') then
            total_strings += 1
            if Constants.WATCHLIST_KNOWN[k] then
                known_hits += 1
            end
        end
    end

    if known_hits == 0 and total_strings < 3 then
        return nil, 0
    end

    local dict_entries: { string } = {}
    for k, v in pairs(tbl) do
        if type(v) == 'string' and not Constants.TAMPER_CODES[v] and not seen[v] then
            seen[v] = true
            table.insert(list, v)
        elseif type(k) == 'string' and not Constants.TAMPER_CODES[k] and (v == true or type(v) == 'number') and not seen[k] then
            seen[k] = true
            table.insert(dict_entries, k)
        end
    end

    table.sort(dict_entries)
    for _, entry in ipairs(dict_entries) do
        table.insert(list, entry)
    end

    if #list == 0 then
        return nil, 0
    end

    return list, known_hits
end

function PryInspector.inspect_top_closure(fn: any, collect_security: boolean): TopClosureMeta
    local meta = PryInspector.inspect_fn_meta(fn) :: TopClosureMeta
    if type(fn) ~= 'function' then
        return meta
    end

    local expected_caller: string? = nil
    local watchlist: { string }? = nil
    local best_known_hits = -1
    local tamper_codes: { string } = {}
    local tamper_seen: { [string]: boolean } = {}
    local visited: { [any]: boolean } = {}

    local function record_string(str: any)
        if type(str) ~= 'string' then
            return
        end
        if not expected_caller and string.find(str, 'SwordsController', 1, true) then
            expected_caller = str
            return
        end
        if collect_security and Constants.TAMPER_CODES[str] and not tamper_seen[str] then
            tamper_seen[str] = true
            table.insert(tamper_codes, str)
        end
    end

    local function scan_table(tbl: any, depth: number)
        if type(tbl) ~= 'table' or visited[tbl] or depth > 2 then
            return
        end
        visited[tbl] = true

        if collect_security then
            local list, hits = PryInspector.collect_watchlist(tbl)
            if list and hits > best_known_hits then
                best_known_hits = hits
                watchlist = list
            end
        end

        for k, v in pairs(tbl) do
            if collect_security and type(k) == 'string' and Constants.TAMPER_CODES[k] then
                record_string(k)
            end
            if type(v) == 'string' then
                record_string(v)
            elseif type(v) == 'table' then
                scan_table(v, depth + 1)
            end
            if not collect_security and expected_caller then
                return
            end
        end
    end

    local function scan_fn(target_fn: any, depth: number)
        if type(target_fn) ~= 'function' or visited[target_fn] or depth > 1 then
            return
        end
        visited[target_fn] = true

        for _, val in pairs(Reflection.get_upvalues(target_fn)) do
            local val_type = type(val)
            if val_type == 'string' then
                record_string(val)
            elseif val_type == 'table' then
                scan_table(val, 0)
            elseif val_type == 'function' and depth == 0 then
                scan_fn(val, 1)
            end
            if not collect_security and expected_caller then
                return
            end
        end

        for _, c in pairs(Reflection.get_constants(target_fn)) do
            record_string(c)
            if not collect_security and expected_caller then
                return
            end
        end
    end

    scan_fn(fn, 0)

    if collect_security and not watchlist then
        local const_matches: { string } = {}
        local seen_const: { [string]: boolean } = {}
        for _, c in pairs(Reflection.get_constants(fn)) do
            if type(c) == 'string' and Constants.WATCHLIST_KNOWN[c] and not seen_const[c] then
                seen_const[c] = true
                table.insert(const_matches, c)
            end
        end
        if #const_matches > 0 then
            table.sort(const_matches)
            watchlist = const_matches
        end
    end

    meta.expectedCaller = expected_caller
    meta.expectedCallerEscaped = if expected_caller then Utils.escape_printable(expected_caller) else nil

    if collect_security then
        if #tamper_codes > 0 then
            table.sort(tamper_codes)
            meta.tamperCodes = tamper_codes
        end
        meta.watchlist = watchlist
    end

    return meta
end

function PryInspector.inspect_mac_encoder(mac_fn: any): MacInfo
    local result: MacInfo = {
        macMode = 'unknown',
        alphabet = nil,
        macFormat = nil,
    }
    if type(mac_fn) ~= 'function' then
        return result
    end

    local upvalues = Reflection.get_upvalues(mac_fn)
    local u1 = upvalues[1]
    if type(u1) == 'string' and #u1 == 32 then
        result.macMode = 'Base32'
        result.alphabet = u1
        return result
    end

    for _, v in pairs(upvalues) do
        if type(v) == 'string' and #v == 32 and string.match(v, '^[0-9a-zA-Z]+$') then
            result.macMode = 'Base32'
            result.alphabet = v
            return result
        end
        if type(v) == 'table' then
            for _, sub in pairs(v) do
                if type(sub) == 'string' and #sub == 32 and string.match(sub, '^[0-9a-zA-Z]+$') then
                    result.macMode = 'Base32'
                    result.alphabet = sub
                    return result
                end
            end
        end
    end

    for _, c in pairs(Reflection.get_constants(mac_fn)) do
        if type(c) ~= 'string' then
            continue
        end
        if string.find(c, '%08x-%04x', 1, true) or string.find(c, '%08x', 1, true) then
            result.macMode = 'UUID_hex'
            result.macFormat = c
            return result
        end
        if #c == 32 and string.match(c, '^[0-9a-zA-Z]+$') then
            result.macMode = 'Base32'
            result.alphabet = c
            return result
        end
    end

    return result
end

function PryInspector.inspect_fmt_msg(fmt_msg_fn: any): FmtInfo
    local result: FmtInfo = {
        msgSeparator = nil,
        msgSeparatorEscaped = nil,
        msgFormat = nil,
    }
    if type(fmt_msg_fn) ~= 'function' then
        return result
    end

    local function check_str(s: any)
        if type(s) ~= 'string' then
            return
        end
        if (string.find(s, '%s', 1, true) or string.find(s, '%d', 1, true))
            and (not result.msgFormat or #s > #result.msgFormat)
        then
            result.msgFormat = s
        end
        if not result.msgSeparator and Constants.KNOWN_MSG_SEPARATORS[s] then
            result.msgSeparator = s
            result.msgSeparatorEscaped = Utils.escape_printable(s)
        end
        if not result.msgSeparator then
            for sep in pairs(Constants.KNOWN_MSG_SEPARATORS) do
                if string.find(s, sep, 1, true) and (string.find(s, '%s', 1, true) or #s <= 4) then
                    result.msgSeparator = sep
                    result.msgSeparatorEscaped = Utils.escape_printable(sep)
                    break
                end
            end
        end
    end

    for _, v in pairs(Reflection.get_upvalues(fmt_msg_fn)) do
        if type(v) == 'string' then
            check_str(v)
        elseif type(v) == 'table' then
            for _, sub in pairs(v) do
                check_str(sub)
            end
        end
    end

    for _, c in pairs(Reflection.get_constants(fmt_msg_fn)) do
        check_str(c)
    end

    if not result.msgFormat and result.msgSeparatorEscaped then
        result.msgFormat = result.msgSeparatorEscaped
    end

    return result
end

function PryInspector.inspect_header_mode(reorder_fn: any): HeaderInfo
    local result: HeaderInfo = {
        headerMode = 'unknown',
        headerArity = nil,
        headerProbeSource = 'none',
        headerPackFormat = nil,
    }
    if type(reorder_fn) ~= 'function' then
        return result
    end

    for _, c in pairs(Reflection.get_constants(reorder_fn)) do
        if type(c) == 'string' and (string.find(c, '%08x%010x', 1, true) or string.find(c, '%08x', 1, true)) then
            result.headerMode = 'packed_1arg'
            result.headerArity = 1
            result.headerProbeSource = 'constants'
            result.headerPackFormat = c
            return result
        end
    end

    local up_count = 0
    for _ in pairs(Reflection.get_upvalues(reorder_fn)) do
        up_count += 1
    end

    if up_count ~= 0 then
        result.headerMode = 'unprobed_has_upvalues'
        result.headerProbeSource = 'skipped_has_upvalues'
        return result
    end

    local packed = table_pack(pcall(reorder_fn, 1, 0, '00000000-0000-0000-0000-000000000000', ''))
    if packed[1] == true then
        local total_ret = (packed.n or #packed) - 1
        local trimmed_n = 0
        for i = total_ret, 1, -1 do
            if packed[i + 1] ~= nil then
                trimmed_n = i
                break
            end
        end

        result.headerMode = if trimmed_n == 1
            then 'packed_1arg'
            elseif trimmed_n == 4 then 'split_4arg'
            else 'arity_' .. tostring(trimmed_n)
        result.headerArity = trimmed_n
        result.headerProbeSource = 'pure_probe'
    end

    return result
end

function PryInspector.is_iv_table(tbl: any): boolean
    if type(tbl) ~= 'table' then
        return false
    end

    for i = 1, 8 do
        if type(rawget(tbl, i)) ~= 'number' then
            return false
        end
    end

    return rawget(tbl, 9) == nil
end

function PryInspector.extract_blake2s_iv(blake2s_fn: any): { number }?
    if type(blake2s_fn) ~= 'function' then
        return nil
    end

    local upvalues = Reflection.get_upvalues(blake2s_fn)
    local candidate: { any }? = if PryInspector.is_iv_table(upvalues[1]) then upvalues[1] else nil

    if not candidate then
        for _, v in pairs(upvalues) do
            if PryInspector.is_iv_table(v) then
                candidate = v
                break
            end
        end
    end

    if not candidate then
        return nil
    end

    local out = table_create(8) :: { number }
    for i = 1, 8 do
        out[i] = rawget(candidate, i)
    end

    return out
end

function PryInspector.inspect_bir(bir_mod: Instance?): BlockInputReportInfo
    local info: BlockInputReportInfo = {
        found = bir_mod ~= nil,
        path = Utils.get_full_name_safe(bir_mod),
        requiredOk = false,
        _lastSentInputType = nil,
        hasSend = false,
    }
    if not bir_mod then
        return info
    end

    local ok_req, bir_val = Reflection.safe_require(bir_mod)
    info.requiredOk = ok_req
    if not ok_req then
        info.error = bir_val
        return info
    end

    if type(bir_val) == 'table' then
        info._lastSentInputType = rawget(bir_val, '_lastSentInputType')
        info.hasSend = type(rawget(bir_val, 'Send')) == 'function'
    end

    return info
end

function PryInspector.uses_ball2(override: boolean?): (boolean, string)
    if type(override) == 'boolean' then
        return override, 'override'
    end

    local shared_folder = Services.ReplicatedStorage:FindFirstChild('Shared')
    local use_ball2_mod = if shared_folder then shared_folder:FindFirstChild('UseBall2') else nil
    if not use_ball2_mod then
        return false, 'default_false'
    end

    local ok_req, res = Reflection.safe_require(use_ball2_mod)
    if not ok_req then
        return false, 'require_error'
    end

    if type(res) == 'function' then
        local ok_call, flag = pcall(res)
        return ok_call and flag == true, 'function'
    end
    if type(res) == 'boolean' then
        return res, 'boolean'
    end
    if type(res) == 'table' and type(res.Enabled) == 'boolean' then
        return res.Enabled, 'table.Enabled'
    end

    return res == true, Utils.type_of_safe(res)
end

function PryInspector.extract(): ExtractInfo
    local refs = PryLocator.resolve_refs(true)

    local top1_meta = PryInspector.inspect_top_closure(refs.top1, false)
    local top3_meta = PryInspector.inspect_top_closure(refs.top3, true)
    local top4_val, top4_box_idx, top4_is_box = Utils.read_box(refs.top4Raw)
    local top6_val, top6_box_idx, top6_is_box = Utils.read_box(refs.top6Raw)

    local seq_val = if refs.boxSeq then select(1, Utils.read_box(refs.boxSeq)) else nil
    local k1_buf = if refs.boxK1 then select(1, Utils.read_box(refs.boxK1)) else nil
    local k2_buf = if refs.boxK2 then select(1, Utils.read_box(refs.boxK2)) else nil
    local key32_buf = Utils.xor_buffers_pure(k1_buf, k2_buf)

    local remote = if refs.remoteBox then select(1, Utils.read_box(refs.remoteBox)) else nil
    local remote_name: string? = nil
    local remote_full_name: string? = nil
    local remote_class: string? = nil
    if Utils.type_of_safe(remote) == 'Instance' then
        local remote_inst = remote :: Instance
        remote_name = remote_inst.Name
        remote_class = remote_inst.ClassName
        remote_full_name = Utils.get_full_name_safe(remote_inst)
    end

    local u5_slots: { [number]: SlotSummary } = {}
    if type(refs.u5_31) == 'table' then
        for i = 1, 14 do
            local v = rawget(refs.u5_31, i)
            if v == nil then
                continue
            end
            local val, box_idx, is_box = Utils.read_box(v)
            u5_slots[i] = {
                rawType = Utils.type_of_safe(v),
                isBox = is_box,
                boxIndex = box_idx,
                valueType = Utils.type_of_safe(val),
            }
        end
    end

    local mac_info = PryInspector.inspect_mac_encoder(refs.toBase32)
    local fmt_info = PryInspector.inspect_fmt_msg(refs.fmtMsg)
    local header_info = PryInspector.inspect_header_mode(refs.reorder)
    local use_ball2, use_ball2_source = PryInspector.uses_ball2(nil)

    local sc_path = Utils.get_full_name_safe(refs.swordsController)
    local pry_path = Utils.get_full_name_safe(refs.pryMod)

    local info: ExtractInfo = {
        placeId = game.PlaceId,
        placeVersion = game.PlaceVersion,
        jobId = game.JobId,
        swordsControllerNameEscaped = if refs.swordsController then Utils.escape_printable(refs.swordsController.Name) else nil,
        swordsControllerPathEscaped = if sc_path then Utils.escape_printable(sc_path) else nil,
        pryPathEscaped = if pry_path then Utils.escape_printable(pry_path) else nil,
        pryReqPresent = type(refs.pryReq) == 'function',
        pryReqError = refs.pryReqErr,
        topSlot = refs.topSlot,
        topFoundBy = refs.topFoundBy,
        u5Slot = refs.u5Slot,
        u5FoundBy = refs.u5FoundBy,
        top = {
            [1] = top1_meta,
            [3] = top3_meta,
            [4] = { value = top4_val, isBox = top4_is_box, boxIndex = top4_box_idx, rawType = Utils.type_of_safe(refs.top4Raw) },
            [5] = PryInspector.inspect_fn_meta(refs.u5),
            [6] = { value = top6_val, isBox = top6_is_box, boxIndex = top6_box_idx, rawType = Utils.type_of_safe(refs.top6Raw) },
        },
        top1 = top1_meta,
        top3 = top3_meta,
        top4 = top4_val,
        top6 = top6_val,
        u3_watchlist = top3_meta.watchlist,
        u3_expectedCaller = top3_meta.expectedCaller,
        u3_expectedCallerEscaped = top3_meta.expectedCallerEscaped,
        tamperCodes = top3_meta.tamperCodes,
        remoteName = remote_name,
        remoteFullName = remote_full_name,
        remoteClass = remote_class,
        k1Hex = Utils.buffer_to_hex(k1_buf),
        k2Hex = Utils.buffer_to_hex(k2_buf),
        key32Hex = Utils.buffer_to_hex(key32_buf),
        seq = seq_val,
        seed = if refs.boxSeed ~= nil then select(1, Utils.read_box(refs.boxSeed)) else nil,
        slot11 = if refs.slot11 ~= nil then select(1, Utils.read_box(refs.slot11)) else nil,
        macMode = mac_info.macMode,
        macFormat = mac_info.macFormat,
        alphabet = mac_info.alphabet,
        msgSeparatorEscaped = fmt_info.msgSeparatorEscaped,
        msgFormat = fmt_info.msgFormat,
        headerMode = header_info.headerMode,
        headerArity = header_info.headerArity,
        headerProbeSource = header_info.headerProbeSource,
        headerPackFormat = header_info.headerPackFormat,
        blake2sIV = PryInspector.extract_blake2s_iv(refs.blake2sMac),
        token = Constants.DEFAULT_TOKEN,
        tokenSource = 'verified_clean_OK',
        useBall2 = use_ball2,
        useBall2Source = use_ball2_source,
        blockInputReport = PryInspector.inspect_bir(refs.birMod),
        u5Slots = u5_slots,
    }

    RuntimeState.last_extract = info
    return info
end

local Display = {}

function Display.print_section(title: string)
    print('--------------------------------------------------------------------')
    print('[' .. title .. ']')
end

function Display.print_details(info: ExtractInfo?): ExtractInfo
    if not RuntimeState.verbose then return info end
    local resolved = if type(info) == 'table' then info :: ExtractInfo else PryInspector.extract()

    print(string.format('Game: placeId=%s | placeVersion=%s | jobId=%s', tostring(resolved.placeId), tostring(resolved.placeVersion), tostring(resolved.jobId)))
    print(string.format('SwordsController: %s (%s)', tostring(resolved.swordsControllerNameEscaped), tostring(resolved.swordsControllerPathEscaped)))
    print(string.format('PRY Path: %s | pryReq=%s%s', tostring(resolved.pryPathEscaped), tostring(resolved.pryReqPresent), if resolved.pryReqError then ' | err=' .. tostring(resolved.pryReqError) else ''))
    print(string.format('Upvalue Slots: top=[%s] (%s) | u5=[%s] (%s)', tostring(resolved.topSlot), tostring(resolved.topFoundBy), tostring(resolved.u5Slot), tostring(resolved.u5FoundBy)))

    Display.print_section('Parry Remote & Crypto State')
    print(string.format('Remote: %s (%s)', tostring(resolved.remoteName), tostring(resolved.remoteClass)))
    print('FullName: ' .. tostring(resolved.remoteFullName))

    local tamper_suffix = if type(resolved.tamperCodes) == 'table' and #resolved.tamperCodes > 0
        then ' | tamperCodes={' .. table.concat(resolved.tamperCodes, ', ') .. '}'
        else ''
    print(string.format('seq=%s | slot11=%s | seed=%s | token=%s (%s)%s', tostring(resolved.seq), tostring(resolved.slot11), tostring(resolved.seed), tostring(resolved.token), tostring(resolved.tokenSource), tamper_suffix))
    print('k1Hex   : ' .. tostring(resolved.k1Hex))
    print('k2Hex   : ' .. tostring(resolved.k2Hex))
    print('key32Hex: ' .. tostring(resolved.key32Hex))
    print(string.format('macMode : %s | format=%s | alphabet=%s', tostring(resolved.macMode), tostring(resolved.macFormat), tostring(resolved.alphabet)))
    print(string.format('msgFormat: sep=%s | pattern=%s', tostring(resolved.msgSeparatorEscaped), tostring(if resolved.msgFormat then Utils.escape_printable(resolved.msgFormat) else nil)))
    print(string.format('headerMode: %s | arity=%s | probe=%s%s', tostring(resolved.headerMode), tostring(resolved.headerArity), tostring(resolved.headerProbeSource), if resolved.headerPackFormat then ' | fmt=' .. Utils.escape_printable(resolved.headerPackFormat) else ''))
    print('blake2sIV: ' .. Utils.format_blake2s_iv(resolved.blake2sIV))

    Display.print_section('PRY top[1..6] & BlockInputReport')
    local t4 = (resolved.top and resolved.top[4] or {}) :: BoxSummary
    local t6 = (resolved.top and resolved.top[6] or {}) :: BoxSummary
    print(string.format('top[1]: present=%s name=%s nups=%s expectedCaller=%s', tostring(resolved.top1.present), tostring(resolved.top1.name), tostring(resolved.top1.nups), tostring(resolved.top1.expectedCallerEscaped)))
    print(string.format('top[3]: present=%s name=%s nups=%s expectedCaller=%s', tostring(resolved.top3.present), tostring(resolved.top3.name), tostring(resolved.top3.nups), tostring(resolved.u3_expectedCallerEscaped)))
    print('u3_watchlist: ' .. if type(resolved.u3_watchlist) == 'table' then '{ ' .. table.concat(resolved.u3_watchlist, ', ') .. ' }' else 'nil')
    print(string.format('top[4] (bool box): value=%s | isBox=%s (idx=%s)', tostring(t4.value), tostring(t4.isBox), tostring(t4.boxIndex)))
    print(string.format('top[6] (int box) : value=%s | isBox=%s (idx=%s)', tostring(t6.value), tostring(t6.isBox), tostring(t6.boxIndex)))
    print(string.format('useBall2=%s (%s) | BlockInputReport: found=%s _lastSentInputType=%s hasSend=%s', tostring(resolved.useBall2), tostring(resolved.useBall2Source), tostring(resolved.blockInputReport.found), tostring(resolved.blockInputReport._lastSentInputType), tostring(resolved.blockInputReport.hasSend)))

    return resolved
end

function Display.print_parry_summary(res: ParryResult, targets: { [string]: Vector3 }?)
    if not RuntimeState.verbose then return end
    print('--------------------------------------------------------------------')
    print(string.format('Parry (%s) | mode=%s | dryRun=%s | ok=%s', tostring(res.reason), tostring(res.mode), tostring(res.dryRun), tostring(res.ok)))
    print(string.format('Remote: %s (%s)', tostring(res.remoteName), tostring(res.remoteFullName)))
    print(string.format('Packet: seq=%d (prev=%d) | ts=%d | token=%s | mac=%s | totalArgs=%d (header=%d [%s] + payload=%d)', res.seq :: number, res.prevSeq :: number, res.ts :: number, tostring(res.token), tostring(res.mac), res.totalArgCount :: number, res.headerCount :: number, tostring(res.headerSource), res.payloadN :: number))

    if res.headerCount == 1 and res.headerArgs then
        print('header [1]   : ' .. Utils.escape_printable(tostring(res.headerArgs[1])))
    end

    local ser = res.serialized or ''
    print('msg (escaped): ' .. tostring(res.escapedMsg))
    print('serialized   : ' .. tostring(res.escapedSerialized) .. string.format(' (len=%d)', #ser))
    print('key32Hex     : ' .. tostring(res.key32Hex))

    if not res.dryRun then
        print('rotated K1   : ' .. tostring(res.nextK1Hex))
        print('rotated K2   : ' .. tostring(res.nextK2Hex))
    end

    if res.useBall2 then
        print('Payload [1] camCF     : ' .. Utils.format_value(res.camCF))
        print('Payload [2] lookRayCF : ' .. Utils.format_value(res.lookRayCF))
        print('Payload [3] isVR      : ' .. tostring(res.isVR))
    elseif res.mouseVec then
        print('Payload [1] duration  : ' .. tostring(res.parryDuration))
        print('Payload [2] camCF     : ' .. Utils.format_value(res.camCF))
        print(string.format('Payload [3] targets   : count=%d | data=%s', res.targetsCount :: number, Utils.format_value(targets)))
        print(string.format('Payload [4] mouseVec  : { %.2f, %.2f } (%s)', res.mouseVec[1], res.mouseVec[2], tostring(res.mouseSource)))
        print('Payload [5] isVR      : ' .. tostring(res.isVR))
    end

    local sync_res = res.inputReportSync
    if sync_res then
        print(string.format('BlockInputReport sync : attempted=%s synced=%s alreadySet=%s arg=%s%s', tostring(sync_res.attempted), tostring(sync_res.synced), tostring(sync_res.alreadySet), tostring(sync_res.arg), if sync_res.err then ' err=' .. tostring(sync_res.err) else ''))
    end
    if res.fireErr then
        warn('FireServer error: ' .. tostring(res.fireErr))
    end
    print('--------------------------------------------------------------------')
end

local InputSync = {}

function InputSync.map_last_input_to_name(): string
    local last_input = Enum.UserInputType.None
    pcall(function()
        last_input = Services.UserInputService:GetLastInputType()
    end)

    if last_input == Enum.UserInputType.Touch then
        return 'Touch'
    end
    if last_input == Enum.UserInputType.Keyboard then
        return 'Keyboard'
    end
    if Utils.type_of_safe(last_input) == 'EnumItem' and string.find(last_input.Name, 'Gamepad', 1, true) ~= nil then
        return 'Gamepad'
    end
    if last_input == Enum.UserInputType.None and Services.UserInputService.TouchEnabled and not Services.UserInputService.MouseEnabled then
        return 'Touch'
    end

    return 'Mouse'
end

function InputSync.pick_input_report_arg(bir: GenericMap): (string, string)
    if type(rawget(bir, 'GetLastInputTypeName')) == 'function' then
        local ok_name, res_name = pcall(bir.GetLastInputTypeName, bir)
        if ok_name and type(res_name) == 'string' and #res_name > 0 then
            return res_name, 'bir:GetLastInputTypeName()'
        end
    end

    return InputSync.map_last_input_to_name(), 'UserInputService:GetLastInputType()'
end

function InputSync.sync_block_input_report(refs: PryRefs?): InputSyncResult
    local result: InputSyncResult = {
        attempted = false,
        synced = false,
        alreadySet = false,
        arg = nil,
        argSource = nil,
        err = nil,
    }
    if not refs or not refs.birMod then
        return result
    end

    local ok_req, bir = Reflection.safe_require(refs.birMod)
    if not ok_req or type(bir) ~= 'table' then
        result.err = tostring(bir)
        return result
    end

    if rawget(bir, '_lastSentInputType') ~= nil then
        result.alreadySet = true
        result.arg = tostring(rawget(bir, '_lastSentInputType'))
        return result
    end

    if type(rawget(bir, 'Send')) ~= 'function' then
        result.err = 'BlockInputReport.Send missing'
        return result
    end

    local input_arg, arg_source = InputSync.pick_input_report_arg(bir)
    result.attempted = true
    result.arg = tostring(input_arg)
    result.argSource = arg_source

    local ok_send, send_err = pcall(function()
        bir:Send(input_arg)
    end)
    if not ok_send then
        result.err = tostring(send_err)
    else
        result.synced = rawget(bir, '_lastSentInputType') ~= nil
    end

    return result
end

local Parry = {}

function Parry.abort(err_msg: string): ParryResult
    local fail_res: ParryResult = { ok = false, error = tostring(err_msg) }
    warn('Parry failed: ' .. (fail_res.error :: string))
    RuntimeState.last_parry_result = fail_res
    return fail_res
end

function Parry.get_mouse_vec(camera: Camera?, opts: ParryOptions): ({ number }, string)
    if opts.mouseVec ~= nil then
        local mv = opts.mouseVec
        if Utils.type_of_safe(mv) == 'Vector2' then
            local v2 = mv :: Vector2
            return { v2.X, v2.Y }, 'opts.mouseVec(Vector2)'
        end
        if type(mv) == 'table' then
            local tbl = mv :: { number }
            return { tonumber(tbl[1]) or 0, tonumber(tbl[2]) or 0 }, 'opts.mouseVec(table)'
        end
    end

    local ok, loc = pcall(function(): Vector2
        return Services.UserInputService:GetMouseLocation()
    end)
    if ok and loc then
        return { loc.X, loc.Y }, 'GetMouseLocation'
    end

    if camera then
        local vp = camera.ViewportSize
        return { vp.X * 0.5, vp.Y * 0.5 }, 'viewport_center'
    end

    return { 0, 0 }, 'zero_fallback'
end

function Parry.collect_alive_targets(camera: Camera?, opts: ParryOptions): ({ [string]: Vector3 }, number)
    if type(opts.targets) == 'table' then
        local count = 0
        for _ in pairs(opts.targets) do
            count += 1
        end
        return opts.targets, count
    end

    local targets: { [string]: Vector3 } = {}
    local count = 0
    local alive_folder = Services.Workspace:FindFirstChild('Alive')
    if not alive_folder or not camera then
        return targets, count
    end

    for _, child in ipairs(alive_folder:GetChildren()) do
        if not child:IsA('Model') then
            continue
        end
        local hrp = child:FindFirstChild('HumanoidRootPart')
        if not hrp or not hrp:IsA('BasePart') then
            continue
        end
        local ok_sp, sp = pcall(function(): Vector3
            return camera:WorldToScreenPoint(hrp.Position)
        end)
        if ok_sp and Utils.type_of_safe(sp) == 'Vector3' then
            targets[child.Name] = sp
            count += 1
        end
    end

    return targets, count
end

function Parry.pack_header_args(
    reorder_fn: ((seq: number, ts: number, mac: string, ser: string) -> ...any)?,
    next_seq: number,
    ts: number,
    mac: string,
    ser: string
): ({ any }, number, string)
    local fallback: { any } = { next_seq, mac, ser, ts }
    if type(reorder_fn) ~= 'function' then
        return fallback, 4, 'fallback_4arg'
    end

    local packed = table_pack(pcall(reorder_fn, next_seq, ts, mac, ser))
    if packed[1] ~= true then
        return fallback, 4, 'fallback_4arg'
    end

    local total_ret = (packed.n or #packed) - 1
    local trimmed_n = 0
    for i = total_ret, 1, -1 do
        if packed[i + 1] ~= nil then
            trimmed_n = i
            break
        end
    end

    if trimmed_n <= 0 then
        return fallback, 4, 'fallback_4arg'
    end

    local extracted = table_create(trimmed_n)
    for i = 1, trimmed_n do
        extracted[i] = packed[i + 1]
    end

    local source = if trimmed_n == 1
        then 'reorder_packed_1arg'
        else 'reorder_' .. tostring(trimmed_n) .. 'arg'
    return extracted, trimmed_n, source
end

function Parry.execute(opts: ParryOptions?): ParryResult
    local options: ParryOptions = if type(opts) == 'table' then opts :: ParryOptions else {}
    if RuntimeState.destroyed then
        return Parry.abort('RemoteTesting instance is destroyed')
    end

    local refs = PryLocator.resolve_refs(false)
    if not refs.u5_31 then
        return Parry.abort(refs.pryReqErr or 'PRY u5_31 table not resolved')
    end

    local box_seq, xor_buf = refs.boxSeq, refs.xorBuf
    local box_k1, box_k2 = refs.boxK1, refs.boxK2
    local serialize_args, to_base32 = refs.serializeArgs, refs.toBase32
    local blake2s_mac, fmt_msg, rand_buf = refs.blake2sMac, refs.fmtMsg, refs.randBuf

    local _, seq_idx = Utils.read_box(box_seq)
    local k1_buf, k1_idx = Utils.read_box(box_k1)
    local k2_buf, k2_idx = Utils.read_box(box_k2)
    local remote_raw = Utils.read_box(refs.remoteBox)

    if type(box_seq) ~= 'table'
        or type(box_k1) ~= 'table'
        or type(box_k2) ~= 'table'
        or not Utils.is_buffer(k1_buf)
        or not Utils.is_buffer(k2_buf)
        or type(xor_buf) ~= 'function'
        or type(serialize_args) ~= 'function'
        or type(to_base32) ~= 'function'
        or type(blake2s_mac) ~= 'function'
        or type(fmt_msg) ~= 'function'
        or type(rand_buf) ~= 'function'
        or Utils.type_of_safe(remote_raw) ~= 'Instance'
        or not (remote_raw :: Instance):IsA('RemoteEvent')
    then
        return Parry.abort('incomplete PRY protocol references')
    end

    local remote = remote_raw :: RemoteEvent
    local camera = Services.Workspace.CurrentCamera
    local cam_cf: CFrame = options.camCF or (if camera then camera.CFrame else CFrame.identity)
    local mouse_vec, mouse_source = Parry.get_mouse_vec(camera, options)
    local is_vr = (options.isVR == true)
    local use_ball2, use_ball2_source = PryInspector.uses_ball2(options.useBall2)

    local payload_args: { any }
    local payload_n: number
    local parry_duration: number? = nil
    local targets: { [string]: Vector3 }? = nil
    local targets_count = 0
    local look_ray_cf: CFrame? = nil

    if use_ball2 then
        if options.lookRayCF then
            look_ray_cf = options.lookRayCF
        elseif camera then
            local ray = camera:ScreenPointToRay(mouse_vec[1], mouse_vec[2], 0)
            look_ray_cf = CFrame.lookAt(ray.Origin, ray.Origin + ray.Direction)
        else
            look_ray_cf = cam_cf
        end
        payload_args = { cam_cf, look_ray_cf, is_vr }
        payload_n = 3
    else
        parry_duration = tonumber(options.parryArg1 or options.parryDuration) or Constants.DEFAULT_PARRY_DURATION
        targets, targets_count = Parry.collect_alive_targets(camera, options)
        payload_args = { parry_duration, cam_cf, targets, mouse_vec, is_vr }
        payload_n = 5
    end

    local token = tostring(options.token or Constants.DEFAULT_TOKEN)
    if Constants.TAMPER_CODES[token] then
        warn('WARNING: explicit opts.token=' .. token .. " is an anti-tamper trap code ([CODE HSH-P1]); expected clean token is 'OK'.")
    end

    local dry_run = (options.dryRun == true)
    local key32: buffer
    if dry_run then
        local pure_key = Utils.xor_buffers_pure(k1_buf, k2_buf)
        if not pure_key or not Utils.is_buffer(pure_key) then
            return Parry.abort('xorBuffersPure(k1, k2) failed')
        end
        key32 = pure_key
    else
        local ok_key, key_res = pcall(xor_buf, k1_buf, k2_buf)
        if not ok_key or not Utils.is_buffer(key_res) then
            return Parry.abort('xorBuf(k1, k2) failed: ' .. tostring(key_res))
        end
        key32 = key_res
    end

    local prev_seq = tonumber(rawget(box_seq, seq_idx or 4)) or 0
    local next_seq = prev_seq + 1
    local ts = math.floor(Services.Workspace:GetServerTimeNow() * 100)

    local ok_ser, ser = pcall(serialize_args, table_unpack(payload_args, 1, payload_n))
    if not ok_ser or type(ser) ~= 'string' then
        return Parry.abort('serializeArgs failed: ' .. tostring(ser))
    end

    local ok_msg, msg = pcall(fmt_msg, next_seq, ts, token, ser)
    if not ok_msg or type(msg) ~= 'string' then
        return Parry.abort('fmtMsg failed: ' .. tostring(msg))
    end

    local ok_digest, digest32 = pcall(blake2s_mac, key32, msg)
    if not ok_digest or not Utils.is_buffer(digest32) then
        return Parry.abort('blake2sMac failed: ' .. tostring(digest32))
    end

    local ok_mac, mac = pcall(to_base32, digest32)
    if not ok_mac or type(mac) ~= 'string' then
        return Parry.abort('toBase32 failed: ' .. tostring(mac))
    end

    local r32: buffer? = nil
    local new_k1: buffer? = nil
    if not dry_run then
        local ok_rand, rand_res = pcall(rand_buf, 32)
        if not ok_rand or not Utils.is_buffer(rand_res) then
            return Parry.abort('randBuf(32) failed: ' .. tostring(rand_res))
        end
        r32 = rand_res

        local ok_new_k1, k1_res = pcall(xor_buf, key32, rand_res)
        if not ok_new_k1 or not Utils.is_buffer(k1_res) then
            return Parry.abort('xorBuf(key32, r32) rotation failed: ' .. tostring(k1_res))
        end
        new_k1 = k1_res
    end

    local header_args, header_count, header_source = Parry.pack_header_args(refs.reorder, next_seq, ts, mac, ser)
    local total_arg_count = header_count + payload_n
    local fire_args = table_create(total_arg_count)

    for i = 1, header_count do
        fire_args[i] = header_args[i]
    end
    for i = 1, payload_n do
        fire_args[header_count + i] = payload_args[i]
    end

    local input_report_sync: InputSyncResult? = nil
    local fire_ok = false
    local fire_err: any = nil
    local remote_full_name = Utils.get_full_name_safe(remote) or remote.Name

    local prev_k1_hex = Utils.buffer_to_hex(k1_buf)
    local prev_k2_hex = Utils.buffer_to_hex(k2_buf)

    if not dry_run then
        fire_ok, fire_err = pcall(function()
            remote:FireServer(table_unpack(fire_args, 1, total_arg_count))
        end)

        if fire_ok then
            rawset(box_seq, seq_idx or 4, next_seq)
            rawset(box_k1, k1_idx or 4, new_k1)
            rawset(box_k2, k2_idx or 4, r32)

            RuntimeState.parry_count += 1
            RuntimeState.last_parry_clock = os.clock()

            if options.syncInputReport ~= false then
                input_report_sync = InputSync.sync_block_input_report(refs)
            end
        end
    end

    local res: ParryResult = {
        ok = if dry_run then true else fire_ok,
        dryRun = dry_run,
        reason = options.reason or 'manual',
        mode = if use_ball2 then 'UseBall2(3-arg)' else 'Standard(5-arg)',
        useBall2 = use_ball2,
        useBall2Source = use_ball2_source,
        remoteName = remote.Name,
        remoteFullName = remote_full_name,
        seq = next_seq,
        prevSeq = prev_seq,
        ts = ts,
        token = token,
        mac = mac,
        msg = msg,
        escapedMsg = Utils.escape_printable(msg),
        serialized = ser,
        escapedSerialized = Utils.escape_printable(ser),
        key32Hex = Utils.buffer_to_hex(key32),
        prevK1Hex = prev_k1_hex,
        prevK2Hex = prev_k2_hex,
        nextK1Hex = if new_k1 then Utils.buffer_to_hex(new_k1) else prev_k1_hex,
        nextK2Hex = if r32 then Utils.buffer_to_hex(r32) else prev_k2_hex,
        headerCount = header_count,
        headerSource = header_source,
        headerArgs = header_args,
        totalArgCount = total_arg_count,
        payloadN = payload_n,
        payloadArgs = payload_args,
        parryDuration = parry_duration,
        targetsCount = targets_count,
        mouseVec = mouse_vec,
        mouseSource = mouse_source,
        camCF = cam_cf,
        lookRayCF = look_ray_cf,
        isVR = is_vr,
        inputReportSync = input_report_sync,
        fireOk = fire_ok,
        fireErr = if fire_err then tostring(fire_err) else nil,
    }

    Display.print_parry_summary(res, targets)
    RuntimeState.last_parry_result = res
    return res
end

local Lifecycle = {}

function Lifecycle.get_state(): StateSnapshot
    local refs = RuntimeState.cached_refs
    local live_seq = if refs and refs.boxSeq then select(1, Utils.read_box(refs.boxSeq)) else nil
    local k1_buf = if refs and refs.boxK1 then select(1, Utils.read_box(refs.boxK1)) else nil
    local k2_buf = if refs and refs.boxK2 then select(1, Utils.read_box(refs.boxK2)) else nil
    local remote = if refs and refs.remoteBox then select(1, Utils.read_box(refs.remoteBox)) else nil

    return {
        initialized = not RuntimeState.destroyed,
        destroyed = RuntimeState.destroyed,
        parryCount = RuntimeState.parry_count,
        lastParryClock = RuntimeState.last_parry_clock,
        lastExtract = RuntimeState.last_extract,
        lastParryResult = RuntimeState.last_parry_result,
        connectionCount = #RuntimeState.connections,
        liveSeq = live_seq,
        liveK1Hex = Utils.buffer_to_hex(k1_buf),
        liveK2Hex = Utils.buffer_to_hex(k2_buf),
        liveKey32Hex = Utils.buffer_to_hex(Utils.xor_buffers_pure(k1_buf, k2_buf)),
        remoteName = if Utils.type_of_safe(remote) == 'Instance' then (remote :: Instance).Name else nil,
        jobId = game.JobId,
    }
end

function Lifecycle.destroy()
    if RuntimeState.destroyed then
        return
    end

    RuntimeState.destroyed = true
    RuntimeState.clear_connections()

    if rawget(env, 'RemoteTesting') == RuntimeState.api then
        rawset(env, 'RemoteTesting', nil)
    end

end

function Lifecycle.should_auto_print(): boolean
    local env_opts = rawget(env, 'RemoteTestingOpts') or rawget(env, 'RemoteTestingConfig')
    if type(env_opts) == 'table' and env_opts.autoPrint ~= nil then
        return env_opts.autoPrint == true
    end
    return true
end

function Lifecycle.is_auto_fire_suppressed(): boolean
    if rawget(env, 'RemoteTesting_NoAutoParry') == true
        or rawget(env, 'REMOTE_TESTING_NO_AUTO_PARRY') == true
        or rawget(env, 'RemoteTestingNoAutoFire') == true
        or rawget(env, 'RemoteTesting_AutoParry') == false
    then
        return true
    end

    local env_opts = rawget(env, 'RemoteTestingOpts') or rawget(env, 'RemoteTestingConfig')
    if type(env_opts) == 'table' then
        return env_opts.autoParry == false or env_opts.autoFire == false or env_opts.suppressAutoFire == true
    end

    return false
end

function Lifecycle.is_initial_dry_run(): boolean
    if rawget(env, 'RemoteTesting_DryRun') == true then
        return true
    end

    local env_opts = rawget(env, 'RemoteTestingOpts') or rawget(env, 'RemoteTestingConfig')
    return type(env_opts) == 'table' and env_opts.dryRun == true
end

function Lifecycle.bind_hotkey()
    RuntimeState.add_connection(Services.UserInputService.InputBegan:Connect(function(input: InputObject, game_processed: boolean)
        if game_processed or RuntimeState.destroyed then
            return
        end
        if input.KeyCode ~= Enum.KeyCode.F6 then
            return
        end

        local ok, err = pcall(Parry.execute, { reason = 'Hotkey_F6' })
        if not ok then
            warn('Hotkey_F6 error: ' .. tostring(err))
        end
    end))
end

function Lifecycle.init(): RemoteTestingApi
    local api: RemoteTestingApi = {
        Extract = PryInspector.extract,
        PrintDetails = Display.print_details,
        Parry = Parry.execute,
        GetState = Lifecycle.get_state,
        Destroy = Lifecycle.destroy,
    }
    RuntimeState.api = api
    rawset(env, 'RemoteTesting', api)

    -- hotkey and auto-parry belong to bliss; Pry only sends

    local init_ok, init_info = pcall(PryInspector.extract)
    if init_ok and type(init_info) == 'table' then
        if Lifecycle.should_auto_print() then
            local print_ok, print_err = pcall(Display.print_details, init_info)
            if not print_ok then
                warn('PrintDetails error: ' .. tostring(print_err))
            end
        end
    else
        warn('Initial Extract error: ' .. tostring(init_info))
    end

    if false then
        local fire_ok, fire_err = false, nil
        if not fire_ok then
            warn('Initial Parry error: ' .. tostring(fire_err))
        end
    end

    if RuntimeState.verbose then
        print('Ready. F6 = Parry anywhere (even Lobby). API exposed at getgenv().RemoteTesting.')
    end
    return api
end

local function _pryStart() return Lifecycle.init() end


    _pryRemote = function()
        local ok, refs = pcall(PryLocator.resolve_refs, false)
        if ok and refs and refs.remoteBox then
            local raw = Utils.read_box(refs.remoteBox)
            if raw then return raw end
        end
        return nil
    end

    -- bliss's payload in Pry's terms: rcf -> camCF, positions -> targets,
    -- mouse -> mouseVec. The token and header are Pry's business now.
    _prySend = function(rcf, positions, mouse)
        local opts = {reason = 'bliss'}
        if typeof(rcf) == 'CFrame' then opts.camCF = rcf end
        if type(positions) == 'table' then opts.targets = positions end
        if type(mouse) == 'table' and mouse[1] and mouse[2] then
            opts.mouseVec = {mouse[1], mouse[2]}
        end
        local ok, res = pcall(Parry.execute, opts)
        if not ok or type(res) ~= 'table' then
            _pryReady = tostring(res)
            return false
        end
        if not res.ok then _pryReady = tostring(res.error or 'send failed') return false end
        return true
    end

    -- fill in what captureRemote used to: the resolved remote and the real parry
    -- arguments. Called at load and whenever a send has nothing to send to.
    _refreshPryRemote = nil
end

-- keep the status label honest without waiting for a manual parry
local function refreshPryRemote()
    local resolved = _pryRemote()
    if resolved then
        _remote = resolved
        if not _args then _args = {'parry', LocalPlayer.UserId} end
        -- the plain method, no hook needed: bliss calls it with an explicit self
        pcall(function() _fireServer = _remote.FireServer end)
    end
    return resolved ~= nil
end
_refreshPryRemote = refreshPryRemote

task.defer(function()
    if not alive then return end
    local ok, err = pcall(function() return _pryStart() end)
    if not ok then
        notify('BLISS', 'Pry init failed: ' .. tostring(err), 5)
        return
    end
    if refreshPryRemote() then
        notify('BLISS', 'Pry sender ready — ' .. tostring(_remote and _remote.Name), 3)
    else
        notify('BLISS', 'Pry unresolved: no PRY module', 5)
    end
end)
-- =================== end PRY protocol backend (spliced) ===================

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SwordAPIModule = Shared:WaitForChild("SwordAPI")
local SwordModule = require(Shared:WaitForChild("ReplicatedInstances"):WaitForChild("Swords"))
local SwordAPI = require(SwordAPIModule)
local AnimationController = require(ReplicatedStorage:WaitForChild("Controllers"):WaitForChild("AnimationController"))

local BypassCd = false
local AnimLastPlayed = 0

local function PlayParryAnimation()
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
    if not animator then return end
    local attribute = character:GetAttribute("CurrentlyEquippedSword")
        or LocalPlayer:GetAttribute("CurrentlyEquippedSword")
    if not attribute then return end
    local swordInfo = SwordModule:GetSword(attribute)
    if not swordInfo or character ~= LocalPlayer.Character then return end

    for _, animationTrack in AnimationController:GetPlayingAnimationTracks(animator) do
        if animationTrack:GetAttribute("GrabParry") or animationTrack:GetAttribute("Parry")
            or animationTrack.Name == "GrabParry" or animationTrack.Name == "Grab"
            or animationTrack.Name == "Parry" or animationTrack.Name == "SuccessParry"
            or animationTrack.Name == "Success" then
            animationTrack:Stop(animationTrack:GetAttribute("StopFadeTime") or 0.1)
        end
    end

    for _, animation in SwordAPI:GetAnimations(
        character, {"Parry", "GrabParry"}, swordInfo.AnimationType, swordInfo.SwordType
    ) do
        local animationTrack = AnimationController:LoadAnimation(animator, animation, true)
        local speed = animationTrack:GetAttribute("PlaySpeed") or 1
        animationTrack:Play(
            animationTrack:GetAttribute("PlayFadeTime") or 0.1,
            animationTrack:GetAttribute("PlayWeight") or 1,
            speed
        )
        character:SetAttribute("ParryTime", math.max(
            character:GetAttribute("ParryTime") or 0,
            animationTrack.Length == 0 and 1
                or (animationTrack.Length - animationTrack.TimePosition) * speed
        ))
    end
end

local function PlaySingleParryAnimation()
    if os.clock() - AnimLastPlayed >= 1.2 or BypassCd then
        AnimLastPlayed = os.clock()
        BypassCd = false
        PlayParryAnimation()
    end
end

local function StopParryGrabTracks()
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
    if not animator then return end
    for _, animationTrack in pairs(animator:GetPlayingAnimationTracks()) do
        if animationTrack:GetAttribute("GrabParry") or animationTrack:GetAttribute("Parry")
            or animationTrack.Name == "GrabParry" or animationTrack.Name == "Grab" then
            animationTrack:Stop(animationTrack:GetAttribute("StopFadeTime") or 0.1)
        end
    end
end

spawnTracked(function()
    local remotes = ReplicatedStorage:WaitForChild("Remotes")
    local success = remotes:WaitForChild("ParrySuccess")
    if not alive then return end
    track(success.OnClientEvent:Connect(function()
        if not alive then return end
        BypassCd = true
        StopParryGrabTracks()
    end))
end)

local _ballCache = {}
local _ballCacheDirty = true
local _ballCanCollideSet = setmetatable({}, {__mode = "k"})
local _ballAttributeConns = setmetatable({}, {__mode = "k"})

local function unhookBallAttribute(ball)
    local connection = _ballAttributeConns[ball]
    if connection then
        connection:Disconnect()
        _ballAttributeConns[ball] = nil
    end
end

spawnTracked(function()
    local function watchFolder(folder)
        if not folder then return end
        local function hookRealBall(ball)
            if ball and ball:IsA("Instance") and not _ballAttributeConns[ball] then
                _ballAttributeConns[ball] = ball:GetAttributeChangedSignal("realBall"):Connect(function()
                    _ballCacheDirty = true
                end)
            end
        end
        track(folder.ChildAdded:Connect(function(ball)
            _ballCacheDirty = true
            hookRealBall(ball)
        end))
        track(folder.ChildRemoved:Connect(function(ball)
            _ballCacheDirty = true
            unhookBallAttribute(ball)
        end))
        track(folder.DescendantAdded:Connect(function(descendant)
            if descendant:IsA("Ball") or descendant:IsA("BasePart") then
                _ballCacheDirty = true
                hookRealBall(descendant)
            end
        end))
        track(folder.DescendantRemoving:Connect(unhookBallAttribute))
        for _, ball in ipairs(folder:GetChildren()) do hookRealBall(ball) end
    end
    watchFolder(Workspace:WaitForChild("Balls"))
    watchFolder(Workspace:WaitForChild("TrainingBalls", 30))
end)

local function scanBallsInto(folder, start)
    if not folder then return start end
    local count = start
    for _, ball in ipairs(folder:GetChildren()) do
        if ball:GetAttribute("realBall") then
            if _ballCanCollideSet[ball] == nil then
                _ballCanCollideSet[ball] = ball.CanCollide
                ball.CanCollide = false
            end
            count += 1
            _ballCache[count] = ball
        end
    end
    return count
end

local function RefreshBallCache()
    if not _ballCacheDirty then return end
    _ballCacheDirty = false
    local count = scanBallsInto(Workspace:FindFirstChild("Balls"), 0)
    count = scanBallsInto(Workspace:FindFirstChild("TrainingBalls"), count)
    for i = count + 1, #_ballCache do _ballCache[i] = nil end
end

local function GetBall()
    RefreshBallCache()
    if #_ballCache <= 1 then return _ballCache[1] end
    for _, ball in ipairs(_ballCache) do
        if ball:GetAttribute("target") == LocalPlayer.Name then return ball end
    end
    return _ballCache[1]
end

local function GetAllBalls()
    RefreshBallCache()
    return _ballCache
end

local LockDropdown
local L = (function()
    local enabled, target = false, "None"
    local applied = 0
    local lookup = {}

    local function playerFor(name)
        if not name or name == "" then return nil end
        local clean = name:match("^(.-)%s*%(") or name
        local exact = Players:FindFirstChild(clean)
        if exact and exact:IsA("Player") and exact ~= LocalPlayer then return exact end
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl ~= LocalPlayer and (pl.Name == name or pl.Name == clean
                or pl.DisplayName == name or pl.DisplayName == clean) then
                return pl
            end
        end
        local direct = Players:FindFirstChild(clean)
        if direct and direct:IsA("Player") and direct ~= LocalPlayer then return direct end
    end

    local function partOf(character)
        if not character then return nil end
        return character.PrimaryPart
            or character:FindFirstChild("HumanoidRootPart")
            or character:FindFirstChild("Head", true)
    end

    local function findPart(name)
        if not name or name == "" or name == LocalPlayer.Name or name == "None" then return nil end
        local pl = playerFor(name)
        if not pl then return nil end
        for _, folderName in ipairs({"Alive", "Dead"}) do
            local folder = Workspace:FindFirstChild(folderName)
            local character = folder and folder:FindFirstChild(pl.Name)
            local part = character and partOf(character)
            if part then return part end
        end
        return partOf(pl.Character)
    end

    local function isRealPlayerModel(model)
        if not model then return false end
        return Players:GetPlayerFromCharacter(model) ~= nil
    end

    local function roots()
        local list, seen = {}, {}
        local function add(model)
            if not model or seen[model] or model == LocalPlayer.Character then return end
            if not Players:GetPlayerFromCharacter(model) then return end
            local part = partOf(model)
            if not part then return end
            seen[model] = true
            table.insert(list, part)
        end
        for _, folderName in ipairs({"Alive", "Dead"}) do
            local folder = Workspace:FindFirstChild(folderName)
            if folder then
                for _, v in ipairs(folder:GetChildren()) do
                    if v:IsA("Model") then add(v) end
                end
            end
        end
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl ~= LocalPlayer then add(pl.Character) end
        end
        return list
    end

    local lastPart, lastStamp

    local sender = setmetatable({}, {__mode = "k"})
    local function trackBall(ball)
        if not ball or sender[ball] then return end
        local state = {prev = ball:GetAttribute("target")}
        sender[ball] = state
        state.conn = track(ball:GetAttributeChangedSignal("target"):Connect(function()
            local nt = ball:GetAttribute("target")
            if nt == LocalPlayer.Name and state.prev and state.prev ~= LocalPlayer.Name then
                state.last = state.prev
            end
            state.prev = nt
        end))
        track(ball.Destroying:Once(function()
            if state.conn then pcall(function() state.conn:Disconnect() end) end
            sender[ball] = nil
        end))
    end

    local function playerList()
        local list = {"None"}; lookup = {["None"] = "None"}
        for _, pl in pairs(Players:GetPlayers()) do
            if pl ~= LocalPlayer then
                local d = pl.DisplayName ~= pl.Name and (pl.Name .. " (" .. pl.DisplayName .. ")") or pl.Name
                table.insert(list, d); lookup[d] = pl.Name
            end
        end
        table.sort(list, function(a, b) return a:lower() < b:lower() end)
        return list
    end

    local function displayFor(name)
        if not name or name == "None" then return "None" end
        if lookup[name] == name then return name end
        for d, n in pairs(lookup) do if n == name then return d end end
        return "None"
    end

    local function closestToCursor()
        local ml; pcall(function() ml = UserInputService:GetMouseLocation() end)
        local cam = Workspace.CurrentCamera
        if not cam then return nil end
        local c = ml or Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
        local best, bp = math.huge, nil
        local af = Workspace:FindFirstChild("Alive")
        if af then
            for _, v in pairs(af:GetChildren()) do
                if v ~= LocalPlayer.Character and v.PrimaryPart and isRealPlayerModel(v) then
                    local sp, on = cam:WorldToScreenPoint(v.PrimaryPart.Position)
                    if on then
                        local d = (Vector2.new(sp.X, sp.Y) - c).Magnitude
                        if d < best then best = d; bp = v.Name end
                    end
                end
            end
        end
        return bp
    end

    local sync
    function sync()
        if not LockDropdown then return end
        task.defer(function() pcall(function()
            if not alive or not LockDropdown then return end
            LockDropdown:SetValues(playerList())
            LockDropdown:SetValue(displayFor(target))
        end) end)
    end

    local function resolvePart(ball, rp)
        if enabled and target=="None" then return nil end
        local tp = nil
        if target ~= "None" then
            tp = findPart(target)
            lastPart, lastStamp = tp, tp and os.clock() or nil
            return tp
        end
        local state = ball and sender[ball]
        if not tp and state and state.last then tp = findPart(state.last) end
        if not tp then
            local cam = Workspace.CurrentCamera
            local candidates = roots()
            if cam and #candidates > 0 then
                local ml; pcall(function() ml = UserInputService:GetMouseLocation() end)
                local c = ml or Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
                local bs, bw = math.huge, math.huge
                local st2, wt = nil, nil
                for _, part in ipairs(candidates) do
                    local pos = part.Position
                    local sp, on = cam:WorldToScreenPoint(pos)
                    if on then
                        local d = (Vector2.new(sp.X, sp.Y) - c).Magnitude
                        if d < bs then bs = d; st2 = part end
                    end
                    local wd = (pos - rp).Magnitude
                    if wd < bw then bw = wd; wt = part end
                end
                tp = st2 or wt
            elseif #candidates > 0 then
                tp = candidates[1]
            end
        end
        
        if not tp and lastPart and lastPart.Parent and lastStamp
            and (os.clock() - lastStamp) < 2 then
            tp = lastPart
        end
        if tp then lastPart, lastStamp = tp, os.clock() end
        return tp
    end

    local function apply(rcf, mouse, ball, positions, batch)
    if not alive then return nil end
    if not enabled then return rcf,mouse,positions end
    if target=="None" or type(target)~="string" or target=="" then return nil end
    local player=Players:FindFirstChild(target)
    if not player or player==LocalPlayer or not player:IsA("Player") then return nil end
    local character=player.Character
    if not character or not character:IsDescendantOf(Workspace) then return nil end
    local humanoid=character:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid.Health<=0 then return nil end
    local dead=Workspace:FindFirstChild("Dead")
    if dead and character:IsDescendantOf(dead) and not
        (LocalPlayer:GetAttribute("LobbyTraining") and player:GetAttribute("LobbyTraining")) then return nil end
    local part=character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
    if not part or not part:IsA("BasePart") or not part:IsDescendantOf(character) then return nil end
    local camera=Workspace.CurrentCamera
    if not camera then return nil end
    local own=LocalPlayer.Character
    local root=own and own:FindFirstChild("HumanoidRootPart")
    local origin=root and root.Position or rcf.Position
    local aim=part.Position
    if (aim-origin).Magnitude<=0.001 then return nil end
    local ok,screen=pcall(camera.WorldToScreenPoint,camera,aim)
    if not ok or not screen or screen.X~=screen.X or screen.Y~=screen.Y
        or math.abs(screen.X)==math.huge or math.abs(screen.Y)==math.huge then return nil end
    applied+=(batch or 1)
    return CFrame.new(origin,aim),{math.floor(screen.X),math.floor(screen.Y)},{[player.Name]=screen}
    end

    return {
        findPart = findPart,
        resolvePart = resolvePart,
        roots = roots,
        apply = apply,
        playerList = playerList,
        displayFor = displayFor,
        closestToCursor = closestToCursor,
        sync = sync,
        lookup = function(key) return lookup[key] end,
        ensureList = function() if next(lookup) == nil then playerList() end end,
        on = function() return enabled end,
        setOn = function(value) enabled = value == true; lastPart,lastStamp=nil,nil end,
        get = function() return target end,
        set = function(value) target = type(value)=="string" and value or "None"; lastPart,lastStamp=nil,nil end,
        applied = function() return applied end,
    }
end)()

local LockKey = Enum.KeyCode.L
local CursorKey = Enum.KeyCode.T

local updateLockHighlight, clearLockHighlight = (function()
    local current, owner, suppressed = nil, nil, {}

    local function restore()
        for highlight, previous in pairs(suppressed) do
            if highlight and highlight.Parent then
                pcall(function() highlight.Enabled = previous end)
            end
            suppressed[highlight] = nil
        end
    end

    local function clear()
        restore()
        if current then pcall(function() current:Destroy() end) end
        current, owner = nil, nil
    end

    local function suppress(character)
        if not character then return end
        for _, object in ipairs(character:GetDescendants()) do
            if object:IsA("Highlight") and object ~= current and object.Enabled then
                suppressed[object] = true
                pcall(function() object.Enabled = false end)
            end
        end
    end

    local function update()
        if not L.on() or not alive then clear() return end
        local part
        local chosen = L.get()
        if chosen ~= "None" then part = L.findPart(chosen) end
        if not part then
            local character = LocalPlayer.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            part = L.resolvePart(GetBall(), root and root.Position or Vector3.zero)
        end
        if not part or not part.Parent then clear() return end
        local character = part.Parent
        if not character or not character:IsA("Model") then clear() return end

        if owner == character and current and current.Parent then
            
            suppress(character)
            return
        end

        clear()
        local highlight = Instance.new("Highlight")
        highlight.Name = "MacroLockHighlight"
        highlight.Adornee = character
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.FillColor = Color3.fromRGB(255, 60, 60)
        highlight.OutlineColor = Color3.fromRGB(255, 160, 160)
        highlight.FillTransparency = 0.55
        highlight.OutlineTransparency = 0
        highlight.Parent = character
        current, owner = highlight, character
        suppress(character)
    end

    return update, clear
end)()

local lockStatusClock = 0
track(RunService.RenderStepped:Connect(function(dt)
    if not alive then return end
    updateLockHighlight()
    lockStatusClock += dt
    if lockStatusClock < 0.2 or not LockStatusLabel then return end
    lockStatusClock = 0
    local resolved = L.get()
    if resolved == "None" then
        local character = LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        local part = L.resolvePart(GetBall(), root and root.Position or Vector3.zero)
        resolved = part and part.Parent and part.Parent.Name or (L.on() and "None (paused)" or "None")
    end
    LockStatusLabel:SetValue(string.format("Lock: %s • Target: %s • Locked parries: %d",
        L.on() and "ON" or "OFF", tostring(resolved), L.applied()))
end))

local FrameCount = 0
local FrameBlockOk = nil
local FrameEd, FrameEdFrame = nil, -1

local ArenaAim = {targetRefresh = 0, targets = {}, positionsFrame = -1}
function ArenaAim.area()
    local spawn = Workspace:FindFirstChild("Spawn")
    return spawn and spawn:FindFirstChild("LobbyTraining")
end

function ArenaAim.active()
    local training = ArenaAim.area()
    local character = LocalPlayer.Character
    local dead = Workspace:FindFirstChild("Dead")
    if not training or not character or not dead or character.Parent ~= dead then return false end
    if LocalPlayer:GetAttribute("LobbyTraining") then return true end
    local root = character:FindFirstChild("HumanoidRootPart")
    local area = training:FindFirstChild("TrainingArea")
    if not root or not area or not area:IsA("BasePart") then return false end
    local relative = area.CFrame:PointToObjectSpace(root.Position)
    local half = area.Size * 0.5
    return math.abs(relative.X) <= half.X + 3
        and math.abs(relative.Z) <= half.Z + 3
        and math.abs(relative.Y) <= math.max(half.Y + 12, 32)
end

function ArenaAim.mouse(camera)
    if UserInputService.MouseEnabled then
        local ok, x, y = pcall(function()
            local mouse = LocalPlayer:GetMouse()
            return mouse.X, mouse.Y
        end)
        if ok and type(x) == "number" and type(y) == "number" then return Vector2.new(x, y) end
    end
    local viewport = camera.ViewportSize
    return Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
end

function ArenaAim.positions(camera)
    if ArenaAim.positionsFrame == FrameCount
        and ArenaAim.positionsCamera == camera then
        return ArenaAim.positionsCache
    end
    local positions = {}
    local dead = Workspace:FindFirstChild("Dead")
    if dead then
        for _, character in ipairs(dead:GetChildren()) do
            if character:IsA("Model") then
                local player = Players:GetPlayerFromCharacter(character)
                local root = character.PrimaryPart
                if player and player:GetAttribute("LobbyTraining") and root then
                    positions[character.Name] = camera:WorldToScreenPoint(root.Position)
                end
            end
        end
    end
    local training = ArenaAim.area()
    local now = os.clock()
    if training ~= ArenaAim.targetArea or now >= ArenaAim.targetRefresh then
        ArenaAim.targetArea = training
        ArenaAim.targetRefresh = now + 1
        ArenaAim.targets = {}
        for _, target in ipairs(CollectionService:GetTagged("LobbyTrainingTarget")) do
            if target:IsA("BasePart") and training and target:IsDescendantOf(training) then
                table.insert(ArenaAim.targets, target)
            end
        end
        if #ArenaAim.targets == 0 and training then
            for _, target in ipairs(training:GetDescendants()) do
                if target:IsA("BasePart") and target.Name:match("^Target<.+>$") then
                    table.insert(ArenaAim.targets, target)
                end
            end
        end
    end
    for _, target in ipairs(ArenaAim.targets) do
        if target.Parent and training and target:IsDescendantOf(training) then
            positions[target.Name] = camera:WorldToScreenPoint(target.Position)
        end
    end
    ArenaAim.positionsFrame = FrameCount
    ArenaAim.positionsCamera = camera
    ArenaAim.positionsCache = positions
    return positions
end

local function PrepareParryPayload()
    local camera = Workspace.CurrentCamera
    local inArena = ArenaAim.active()
    if not inArena and FrameEdFrame ~= FrameCount then
        FrameEdFrame = FrameCount
        local positions = {}
        local aliveFolder = Workspace:FindFirstChild("Alive")
        if aliveFolder then
            for _, character in pairs(aliveFolder:GetChildren()) do
                if character.PrimaryPart then
                    local ok, screenPoint = pcall(camera.WorldToScreenPoint, camera, character.PrimaryPart.Position)
                    if ok then positions[character.Name] = screenPoint end
                end
            end
        end
        FrameEd = positions
    end
    local positions = inArena and ArenaAim.positions(camera) or FrameEd
    local viewport = camera.ViewportSize
    local mousePosition = Vector2.new(viewport.X / 2, viewport.Y / 2)
    if inArena then
        mousePosition = ArenaAim.mouse(camera)
    else
        local ok, location = pcall(UserInputService.GetMouseLocation, UserInputService)
        if ok and location then mousePosition = location end
    end
    return camera.CFrame, positions, {math.floor(mousePosition.X), math.floor(mousePosition.Y)}
end

local function SendPreparedParry(rcf, positions, mouse, ball)
    if not alive then return false end
    if not _remote then refreshPryRemote() end
    if not _remote or not _args then return false end
    rcf, mouse, positions = L.apply(rcf, mouse, ball, positions)
    if not rcf then return false end
    -- macroSending exists so the old hook could tell our own sends from real ones.
    -- There is no hook now, but the flag is still set around the call so nothing
    -- that reads it (legit-mode suppression) changes behaviour.
    macroSending = true
    local ok = _prySend(rcf, positions, mouse)
    macroSending = false
    return ok
end

local _tbLastFire = 0
local _tbLocked = false
local _tbLockedUntil = 0
local _tbLockedBall = nil
local _tbLockedConn = nil

local function clearTBLockout()
    _tbLocked = false
    _tbLockedUntil = 0
    _tbLockedBall = nil
    if _tbLockedConn then
        pcall(function() _tbLockedConn:Disconnect() end)
        _tbLockedConn = nil
    end
end

local function setTBLockout(ball)
    clearTBLockout()
    _tbLocked = true
    _tbLockedUntil = os.clock() + 1.0
    _tbLockedBall = ball
    if ball then
        _tbLockedConn = track(ball:GetAttributeChangedSignal("target"):Connect(function()
            if ball:GetAttribute("target") ~= LocalPlayer.Name then clearTBLockout() end
        end))
    end
end

local function isTBLocked()
    if not _tbLocked then return false end
    if os.clock() >= _tbLockedUntil then
        clearTBLockout()
        return false
    end
    return true
end

local function FireTriggerbot(ball)
    if not alive or not ball or not ball.Parent then return false end
    if not _remote or not _args or not _tokenFound then return false end
    local rcf, positions, mouse = PrepareParryPayload()
    return SendPreparedParry(rcf, positions, mouse, ball)
end

local function checkTBForBall(ball)
    if not alive or not TB_On or Macro_On or not ball or not ball.Parent then return end
    if isTBLocked() then return end
    if ball:GetAttribute("target") ~= LocalPlayer.Name then return end
    if not IsBlockLegit() then return end
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root or root:FindFirstChild("SingularityCape") then return end
    local slashVFX = ball:FindFirstChild("AeroDynamicSlashVFX")
    if slashVFX then slashVFX:Destroy() end
    if ball:FindFirstChild("ComboCounter") then return end
    local fired = FireTriggerbot(ball)
    if fired then
        _tbLastFire = os.clock()
        setTBLockout(ball)
        if AnimFix_TB then PlaySingleParryAnimation() end
    end
end

local tbBusy, tbLastWarning = false, -math.huge
local function tryTBForBall(ball)
    if not alive or tbBusy then return end
    tbBusy = true
    local ok, err = pcall(checkTBForBall, ball)
    tbBusy = false
    if not ok and os.clock()-tbLastWarning >= 5 then
        tbLastWarning = os.clock()
        warn("[BLISS] TB event: "..tostring(err))
    end
end
local function checkTBNow()
    if not alive or not TB_On or Macro_On then return end
    for _,ball in ipairs(GetAllBalls()) do tryTBForBall(ball) end
end

local _tbConns = setmetatable({}, {__mode = "k"})
local function attachTB(ball)
    if not alive or not ball or _tbConns[ball] then return end
    if not ball:GetAttribute("realBall") then
        local waitConn
        waitConn = track(ball:GetAttributeChangedSignal("realBall"):Connect(function()
            if ball:GetAttribute("realBall") then
                if waitConn then pcall(function() waitConn:Disconnect() end) end
                if _tbConns[ball] == waitConn then _tbConns[ball] = nil end
                attachTB(ball)
            end
        end))
        _tbConns[ball] = waitConn
        track(ball.Destroying:Once(function()
            if waitConn then pcall(function() waitConn:Disconnect() end) end
            if _tbConns[ball] == waitConn then _tbConns[ball] = nil end
        end))
        return
    end
    local conn
    conn = track(ball:GetAttributeChangedSignal("target"):Connect(function()
        if ball:GetAttribute("target") == LocalPlayer.Name then
            tryTBForBall(ball)
            task.defer(function()
                if alive and TB_On and ball and ball.Parent
                    and ball:GetAttribute("target") == LocalPlayer.Name then
                    tryTBForBall(ball)
                end
            end)
        end
    end))
    _tbConns[ball] = conn
    task.defer(function() if alive then tryTBForBall(ball) end end)
    track(ball.Destroying:Once(function()
        if conn then pcall(function() conn:Disconnect() end) end
        if _tbConns[ball] == conn then _tbConns[ball] = nil end
    end))
end

spawnTracked(function()
    local function watchFolder(folder)
        if not folder then return end
        for _, ball in ipairs(folder:GetChildren()) do attachTB(ball) end
        track(folder.ChildAdded:Connect(function(child) task.defer(attachTB, child) end))
    end
    watchFolder(Workspace:WaitForChild("Balls", 9e9))
    watchFolder(Workspace:WaitForChild("TrainingBalls", 30))
end)

MacroLoop.jobs.prepare = function(dt)
    FrameCount += 1
    FrameBlockOk = nil
    R.update(dt)
end

local function IsClashing(rootPos)
    if not rootPos then
        local character = GetCharacter()
        if not character or not character.PrimaryPart then return false, nil end
        rootPos = character.PrimaryPart.Position
    end
    local myName = LocalPlayer.Name
    for _, ball in ipairs(GetAllBalls()) do
        if ball.Parent and ball:GetAttribute("target") == myName then
            if (rootPos - ball.Position).Magnitude <= 12 then
                return true, ball
            end
        end
    end
    return false, nil
end

local function GetParryData(character)
    local camera = Workspace.CurrentCamera
    local cameraCFrame = camera.CFrame
    if L.on() then
        return {CFrame = cameraCFrame, Positions = {}, Mouse = {0, 0}}
    end
    local playerPositions = {}
    local isMobile = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
    local mousePosition
    if not isMobile then
        mousePosition = {Mouse.X, Mouse.Y}
    else
        local viewport = camera.ViewportSize
        mousePosition = {viewport.X / 2, viewport.Y / 2}
    end

    character = character or LocalPlayer.Character
    local isInLobbyTraining = LocalPlayer:GetAttribute("LobbyTraining")
        and character and character.Parent == Workspace.Dead

    if isInLobbyTraining then
        local dead = Workspace:FindFirstChild("Dead")
        if dead then
            for _, entity in ipairs(dead:GetChildren()) do
                local player = Players:GetPlayerFromCharacter(entity)
                local root = player and player:GetAttribute("LobbyTraining") and entity.PrimaryPart
                if root then
                    playerPositions[entity.Name] = camera:WorldToScreenPoint(root.Position)
                end
            end
        end
        for _, target in CollectionService:GetTagged("LobbyTrainingTarget") do
            playerPositions[target.Name] = camera:WorldToScreenPoint(target.Position)
        end
    else
        local aliveFolder = Workspace:FindFirstChild("Alive")
        if aliveFolder then
            for _, entity in ipairs(aliveFolder:GetChildren()) do
                local root = entity.PrimaryPart
                if root then
                    playerPositions[entity.Name] = camera:WorldToScreenPoint(root.Position)
                end
            end
        end
    end

    local clashing, clashBall = IsClashing(character and character.PrimaryPart and character.PrimaryPart.Position)
    if clashing and clashBall then
        cameraCFrame = CFrame.new(cameraCFrame.Position, clashBall.Position)
    end
    return {CFrame = cameraCFrame, Positions = playerPositions, Mouse = mousePosition}
end

local MacroParryData = nil
local MacroDataStamp = 0

local function MacroBurst(fires)
    if not alive or type(fires)~="number" or fires<1 then return false end
    if not _remote then refreshPryRemote() end
    if not _remote or not _args then return false end
    local data = MacroParryData
    if not data or typeof(data.CFrame)~="CFrame" or type(data.Positions)~="table" or type(data.Mouse)~="table" then return false end
    local ball = GetBall()
    local cf, mouse, positions = L.apply(data.CFrame, data.Mouse, ball, data.Positions, fires)
    if not cf then return false end
    -- Pry rebuilds the packet per send, which is what keeps the box rotation
    -- correct across a burst; replaying one captured token could not.
    macroSending = true
    local count = 0
    for _ = 1, fires do
        if not alive or not Macro_On then break end
        if _prySend(cf, positions, mouse) then count += 1 end
    end
    macroSending = false
    return count > 0, count
end

local TimeAccumulator = -1
MacroLoop.jobs.Spam = function(dt)
    if MacroLoop.heldByKey and MacroKey and not UserInputService:IsKeyDown(MacroKey) then
        MacroLoop.heldByKey = false
        Macro_On = false
        TimeAccumulator = -1
        MacroDataStamp = 0
        if SpamToggle then SpamToggle:SetValue(false) end
        return
    end
    if not Macro_On then
        TimeAccumulator = -1
        MacroDataStamp = 0
        return
    end
    if SafeMode and not IsBlockLegit() then
        TimeAccumulator = -1
        MacroDataStamp = 0
        return
    end

    local character = LocalPlayer.Character
    if not character or not character.PrimaryPart
        or character.PrimaryPart:FindFirstChild("SingularityCape") then
        TimeAccumulator = -1
        MacroDataStamp = 0
        return
    end

    local now = os.clock()
    local targetCPS = R.effectiveCPS()
    local interval = 1 / targetCPS
    if TimeAccumulator < 0 or MacroDataStamp <= 0 then
        TimeAccumulator = interval
    else
        TimeAccumulator += math.min(math.max(now - MacroDataStamp, 0), 0.05)
    end
    MacroDataStamp = now
    if TimeAccumulator >= interval then
        local fires = math.floor(TimeAccumulator / interval)
        TimeAccumulator -= fires * interval
        if TimeAccumulator > interval * 2 then TimeAccumulator = 0 end
        if fires > 200 then fires = 200 end
        MacroParryData = GetParryData(character)
        local fired, count = MacroBurst(fires)
        if fired then R.countParries(count) end
        if AnimationFix and fired then PlaySingleParryAnimation() end
    end
end

local LegitVirtualInput = Instance.new("VirtualInputManager")

local function detectNativeBlockKey()
    local ok, result = pcall(function()
        local block = PlayerGui.Settings.Frame.Frame["Keybinds/Block"]
        for i = 1, 3 do
            local text = block["Keybind" .. i].TextBox.Text
            if text and text ~= "" then
                local keyOk, key = pcall(function() return Enum.KeyCode[text] end)
                if keyOk and key then return key end
            end
        end
        return nil
    end)
    return ok and result or nil
end
LegitBlockKey = detectNativeBlockKey() or Enum.KeyCode.F

local LegitLoop = {name="Macro_LegitBeforeInput",busy=false,lastWarning=-math.huge,pending={},focused=true}
function LegitLoop.consume(input,down)
    local event=LegitLoop.pending[input.KeyCode]
    if not event then return false end
    if os.clock()>event.untilAt then LegitLoop.pending[input.KeyCode]=nil;return false end
    local field=down and "down" or "up"
    if event[field]<=0 then return false end
    event[field]-=1
    if event.down==0 and event.up==0 then LegitLoop.pending[input.KeyCode]=nil end
    return true
end
function LegitLoop.reset()
    LegitMode_TimeAccumulator=0
end
local function LegitMode_Burst(fires)
    local key=LegitBlockKey
    if not key or key==Enum.KeyCode.Unknown then return end
    local identity,changed,held
    local event=LegitLoop.pending[key]
    if not event or os.clock()>event.untilAt then event={down=0,up=0};LegitLoop.pending[key]=event end
    event.untilAt=os.clock()+0.5
    legitSending=true
    local ok,err=pcall(function()
        identity=type(getthreadidentity)=="function" and getthreadidentity() or nil
        if type(setthreadidentity)=="function" and identity and identity~=8 then
            setthreadidentity(8);changed=true
        end
        for _=1,fires do
            if not alive or not LegitMode_On or not Macro_On or L.on() then break end
            legitLastSent=os.clock()
            LegitLoop.pending[key]=event
            event.untilAt=legitLastSent+0.5
            event.down+=1;event.up+=1
            held=true
            LegitVirtualInput:SendKeyEvent(true,key,false,game)
            LegitVirtualInput:SendKeyEvent(false,key,false,game)
            held=false
        end
    end)
    if held then pcall(function() LegitVirtualInput:SendKeyEvent(false,key,false,game) end) end
    if changed then pcall(setthreadidentity,identity) end
    legitSending=false
    if not ok then error(err,0) end
end
function LegitLoop.step(dt)
    if not alive or not LegitMode_On or not Macro_On or L.on() then LegitLoop.reset();return end
    if not LegitLoop.focused or NeverZen.Binding or UserInputService:GetFocusedTextBox() then LegitLoop.reset();return end
    if LegitSafeMode and not IsBlockLegit() then LegitLoop.reset();return end
    local character=LocalPlayer.Character
    if not character or not character.PrimaryPart or character.PrimaryPart:FindFirstChild("SingularityCape") then
        LegitLoop.reset();return
    end
    local interval=1/math.clamp(LegitModeCPS or 20,1,200)
    LegitMode_TimeAccumulator+=dt
    if LegitMode_TimeAccumulator>=interval then
        local fires=math.floor(LegitMode_TimeAccumulator/interval)
        LegitMode_TimeAccumulator-=fires*interval
        if LegitMode_TimeAccumulator>interval*2 then LegitMode_TimeAccumulator=0 end
        LegitMode_Burst(math.min(fires,50))
    end
end
function LegitLoop.run(dt)
    if not alive or LegitLoop.busy then return end
    LegitLoop.busy=true
    local ok,err=pcall(LegitLoop.step,dt)
    LegitLoop.busy=false
    if not ok and os.clock()-LegitLoop.lastWarning>=5 then
        LegitLoop.lastWarning=os.clock()
        warn("[BLISS] Legit input: "..tostring(err))
    end
end
function LegitLoop.stop()
    LegitMode_On=false
    LegitLoop.reset()
    table.clear(LegitLoop.pending)
    pcall(function() RunService:UnbindFromRenderStep(LegitLoop.name) end)
end
track(UserInputService.WindowFocusReleased:Connect(function()
    LegitLoop.focused = false
    LegitLoop.reset()
    if MacroLoop.heldByKey and Macro_On then
        MacroLoop.heldByKey = false
        Macro_On = false
        TimeAccumulator = -1
        MacroDataStamp = 0
        if SpamToggle then SpamToggle:SetValue(false) end
    end
end))
track(UserInputService.WindowFocused:Connect(function() LegitLoop.focused=true;LegitLoop.reset() end))

local function Rearm(reason)
    TimeAccumulator = -1
    MacroParryData = nil
    MacroDataStamp = 0
    FrameEdFrame = -1
    FrameBlockOk = nil
    R.reset()
    pcall(function() clearTBLockout() end)
end

local Window = NeverZen.new({
    Name = "BLISS",
    SubTitle = "",
    Keybind = Enum.KeyCode.LeftControl,
    Scale = UDim2.new(0, 704, 0, 396), 
    Resizable = true,
    Shadow = false,
    Acrylic = false,
    ShowProfile = false,
})

local MacroTab = Window:AddTab({Name = "Macro", Icon = "cycle"})
local TriggerbotTab = Window:AddTab({Name = "Triggerbot", Icon = "cycle"})
local ParryLockTab = Window:AddTab({Name = "Parry Lock", Icon = "cycle"})
local SettingsTab = Window:AddTab({Name = "Settings", Icon = "settings"})
local MacroSection = MacroTab:AddSection({Name = "Bliss"})

local SpamToggle
local loadingConfig = false
local function setMacro(value)
    local nextOn = value == true
    Macro_On = nextOn
    if not nextOn then MacroLoop.heldByKey = false end
    Rearm("macro")
    if not nextOn then
        LegitLoop.reset()
        if TB_On then task.defer(checkTBNow) end
        return
    end
    if loadingConfig then return end
    if SafeMode and not IsBlockLegit() then return end
    local character = LocalPlayer.Character
    if not character or not character.PrimaryPart
        or character.PrimaryPart:FindFirstChild("SingularityCape") then
        return
    end
    MacroParryData = GetParryData(character)
    local fired, count = MacroBurst(1)
    if fired then
        TimeAccumulator = 0
        MacroDataStamp = os.clock()
        R.countParries(count)
        if AnimationFix then PlaySingleParryAnimation() end
    end
end

SpamToggle = MacroSection:AddToggle({
    Name = "Active",
    Default = false,
    Callback = function(value)
        setMacro(value)
        if loadingConfig then return end
        if value and (not _remote or not _args) then
            refreshPryRemote()
        end
        if value and (not _remote or not _args) then
            notify("BLISS", "Pry has no remote — resolve failed", 4)
        else
            notify("BLISS", value and "ACTIVATED" or "RELEASED", 2)
        end
    end,
})

OnNativeParry = function()
    if Macro_On then
        SpamToggle:SetValue(false)
        notify("BLISS", "Manual parry — macro released", 1)
    end
end

local SafeToggle = MacroSection:AddToggle({
    Name = "Safe Mode",
    Default = SafeMode,
    Callback = function(value) SafeMode = value end,
})

local MacroAnimFix = MacroSection:AddToggle({
    Name = "Animation Fix",
    Default = AnimationFix,
    Callback = function(value) AnimationFix = value end,
})

MacroSection:AddDivider({Color = Color3.fromRGB(50, 50, 50), Height = 1})

local CpsLabel, CpsSlider
local function refreshCPSUI()
    if CpsLabel then CpsLabel:SetValue("CPS: " .. tostring(SpamRPS)) end
end
local function setCPS(value)
    value=tonumber(value) or 200
    if value~=value or value==math.huge or value==-math.huge then return end
    SpamRPS=math.clamp(math.floor((value+2.5)/5)*5,5,500)
    refreshCPSUI()
    return SpamRPS
end

CpsLabel = MacroSection:AddLabel("CPS: 200")
CpsSlider = MacroSection:AddSlider({
    Name = "CPS", Min = 5, Max = 500, Round = 0, Step = 5,
    Default = SpamRPS,
    Callback = function(value) setCPS(value) end,
})

MacroSection:AddDivider({Color = Color3.fromRGB(50, 50, 50), Height = 1})
local MacroKeybind = MacroSection:AddKeybind({
    Name = "Keybind",
    Default = MacroKey,
    Callback = function(key) MacroKey = key end,
})

local KeyModeButton
local function setKeyMode(value)
    MacroKeyMode = value == "Hold" and "Hold" or "Toggle"
    if KeyModeButton then KeyModeButton:SetText("Key Mode: " .. MacroKeyMode) end
end
KeyModeButton = MacroSection:AddButton({
    Name = "Key Mode: Toggle",
    Callback = function()
        setKeyMode(MacroKeyMode == "Toggle" and "Hold" or "Toggle")
        if SpamToggle then SpamToggle:SetValue(false) end
    end,
})

MacroSection:AddDivider({Color = Color3.fromRGB(50, 50, 50), Height = 1})

local LegitBlockKeybind
local LegitModeToggle = MacroSection:AddToggle({
    Name = "Legit Mode",
    Default = LegitMode_On,
    Callback = function(value)
        LegitMode_On = value == true
        LegitMode_TimeAccumulator = 0
        if LegitMode_On then

            if not LegitBlockKey or LegitBlockKey == Enum.KeyCode.Unknown then
                LegitBlockKey = detectNativeBlockKey() or Enum.KeyCode.F
                if LegitBlockKeybind then pcall(function() LegitBlockKeybind:SetValue(LegitBlockKey) end) end
            end
            if not loadingConfig then notify("BLISS", "Legit Mode adds block binds alongside Active, at its own CPS", 3) end
        end
    end,
})
local LegitSafeToggle=MacroSection:AddToggle({Name="Legit Safe Mode",Default=true,Callback=function(value)
    LegitSafeMode=value==true
end})
local LegitModeCpsLabel = MacroSection:AddLabel("Block Binds/sec: " .. tostring(LegitModeCPS))
local LegitModeCpsSlider
local function setLegitModeCPS(value)
    LegitModeCPS = math.clamp(math.floor((tonumber(value) or 20) + 0.5), 1, 200)
    if LegitModeCpsSlider then LegitModeCpsSlider:SetValue(LegitModeCPS) end
    if LegitModeCpsLabel then LegitModeCpsLabel:SetValue("Block Binds/sec: " .. tostring(LegitModeCPS)) end
end
LegitModeCpsSlider = MacroSection:AddSlider({
    Name = "Block Binds/sec", Min = 1, Max = 200, Round = 0, Step = 1,
    Default = LegitModeCPS,
    Callback = setLegitModeCPS,
})
LegitBlockKeybind = MacroSection:AddKeybind({
    Name = "Block Key",
    Default = LegitBlockKey,
    Callback = function(key) LegitBlockKey = key;LegitLoop.reset() end,
})

MacroSection:AddDivider({Color = Color3.fromRGB(50, 50, 50), Height = 1})

local RampToggle = MacroSection:AddToggle({
    Name = "Ramp Up",
    Default = R.on(),
    Callback = function(value)
        R.setOn(value)
        R.reset()
    end,
})

local RampStartPPSlider
local function setRampStartPPS(value)
    R.setStartPPS(value)
    if RampStartPPSlider then RampStartPPSlider:SetValue(R.startPPS()) end
end
RampStartPPSlider = MacroSection:AddSlider({
    Name = "Start Parries Per Second", Min = 1, Max = 500, Round = 0, Step = 1,
    Default = R.startPPS(),
    Callback = setRampStartPPS,
})

local RampAfterSlider
local function setRampAfterParries(value)
    R.setAfterParries(value)
    if RampAfterSlider then RampAfterSlider:SetValue(R.afterParries()) end
end
RampAfterSlider = MacroSection:AddSlider({
    Name = "Ramp After Parries", Min = 0, Max = 500, Round = 0, Step = 1,
    Default = R.afterParries(),
    Callback = setRampAfterParries,
})

local RampSpeedSlider
local function setRampSpeed(value)
    R.setSpeed(value)
    if RampSpeedSlider then RampSpeedSlider:SetValue(R.speed()) end
end
RampSpeedSlider = MacroSection:AddSlider({
    Name = "Ramp Speed (Parries Per Second / sec)", Min = 1, Max = 200, Round = 0, Step = 1,
    Default = R.speed(),
    Callback = setRampSpeed,
})

local RampMaxSlider
local function setRampMaxPPS(value)
    R.setMaxPPS(value)
    if RampMaxSlider then RampMaxSlider:SetValue(R.maxPPS()) end
end
RampMaxSlider = MacroSection:AddSlider({
    Name = "Max Parries Per Second", Min = 5, Max = 500, Round = 0, Step = 5,
    Default = R.maxPPS(),
    Callback = setRampMaxPPS,
})

MacroSection:AddButton({
    Name = "Reset Ramp",
    Callback = function() R.reset() end,
})

local LockSection = ParryLockTab:AddSection({Name = "Parry Lock"})
LockSection:AddLabel("Strict remote lock: no valid selection = no scripted parries.")
LockSection:AddLabel("Legit key presses pause while locked. Manual game input is not redirected.")
LockStatusLabel = LockSection:AddLabel("Lock: OFF • Target: None • Locked parries: 0")
local LockToggle
local function setLockEnabled(value)
    L.setOn(value)
    return L.on()
end
LockToggle = LockSection:AddToggle({
    Name = "Enabled",
    Default = L.on(),
    Callback = function(value)
        setLockEnabled(value)
        if not loadingConfig then notify("Lock", value and "On" or "Off", 2) end
    end,
})
local LockKeybind = LockSection:AddKeybind({
    Name = "Toggle Key",
    Default = LockKey,
    Callback = function()
        if LockToggle then LockToggle:SetValue(not L.on()) end
    end,
    ChangedCallback = function(key) LockKey = key end,
})
local function setLockTarget(display)
    if type(display) ~= "string" then return end
    L.ensureList()
    L.set(L.lookup(display) or display:match("^(.-)%s*%(") or display)
    if LockDropdown then
        local shown = L.displayFor(L.get())
        if LockDropdown:GetValue() ~= shown then LockDropdown:SetValue(shown) end
    end
    return L.get()
end
LockDropdown = LockSection:AddDropdown({
    Name = "Target",
    Values = L.playerList(),
    Default = "None",
    Callback = function(display)
        if loadingConfig then return end
        L.set(L.lookup(display) or "None")
    end,
})
local CursorKeybind = LockSection:AddKeybind({
    Name = "Cursor Lock",
    Default = CursorKey,
    Callback = function()
        local t = L.closestToCursor()
        if t then
            L.set(t)
            L.sync()
            if not loadingConfig then notify("Lock", t, 2) end
        end
    end,
    ChangedCallback = function(key) CursorKey = key end,
})
LockSection:AddButton({Name = "Refresh List", Callback = function() L.sync() end})
track(Players.PlayerAdded:Connect(function() if alive then L.sync() end end))
track(Players.PlayerRemoving:Connect(function(player)
    if not alive then return end
    if L.get()==player.Name then L.set("None") end
    task.defer(function() if alive then L.sync() end end)
end))

local TriggerbotSection = TriggerbotTab:AddSection({Name = "Triggerbot"})
TriggerbotSection:AddLabel("Target-change response — no polling loop")
local TBToggle
local function setTB(value)
    TB_On = value == true
    if TB_On then
        Rearm("triggerbot")
        task.defer(checkTBNow)
    else clearTBLockout() end
end

TBToggle = TriggerbotSection:AddToggle({
    Name = "Enabled",
    Default = false,
    Callback = function(value)
        setTB(value)
        if not loadingConfig then notify("TB", value and "On" or "Off", 2) end
    end,
})
local TBKeybind = TriggerbotSection:AddKeybind({
    Name = "Keybind",
    Default = TBKey,
    Callback = function(key) TBKey = key end,
})
local TBModeButton
local function setTBKeyMode(value)
    TBKeyMode = value == "Hold" and "Hold" or "Toggle"
    if TBModeButton then TBModeButton:SetText("Key Mode: " .. TBKeyMode) end
end
TBModeButton = TriggerbotSection:AddButton({
    Name = "Key Mode: Toggle",
    Callback = function()
        setTBKeyMode(TBKeyMode == "Toggle" and "Hold" or "Toggle")
    end,
})
local TBAnimFix = TriggerbotSection:AddToggle({
    Name = "Anim Fix",
    Default = AnimFix_TB,
    Callback = function(value) AnimFix_TB = value end,
})

local StatusSection = SettingsTab:AddSection({Name = "Status"})
RemoteStatusLabel = StatusSection:AddLabel(_remote and ("Remote: Pry — " .. tostring(_remote.Name))
    or "Remote: Pry unresolved")
TokenStatusLabel = StatusSection:AddLabel("AC: Pry (token built per send)")
StatusSection:AddLabel("UI: 704 × 396  |  16:9")
StatusSection:AddButton({
    Name = "Refetch Remote",
    Callback = function()
        _remote, _args, _fireServer = nil, nil, nil
        if refreshPryRemote() then
            RemoteStatusLabel:SetValue("Remote: Pry — " .. tostring(_remote and _remote.Name))
            notify("BLISS", "Pry remote re-resolved", 3)
        else
            RemoteStatusLabel:SetValue("Remote: Pry unresolved")
            notify("BLISS", "Pry could not resolve the module", 4)
        end
    end,
})

local cleanup
StatusSection:AddButton({
    Name = "Unload",
    Callback = function()
        if cleanup then cleanup() end
    end,
})

local Cosmetics = (function()
    local headlessOn, korbloxOn = false, false
    local headSaved, korbloxSaved = nil, nil
    local KORBLOX_UPPER_MESH = "rbxassetid://902942096"
    local KORBLOX_LOWER_MESH = "rbxassetid://902942093"
    local KORBLOX_FOOT_MESH = "rbxassetid://902942089"
    local KORBLOX_TEXTURE = "rbxassetid://902843398"
    local _setHidden = sethiddenproperty or set_hidden_property

    local function setMeshId(part, meshId)
        if not part or not part:IsA("MeshPart") or not meshId then return false end
        pcall(function() part.MeshId = meshId end)
        local idNum = tostring(meshId):match("%d+")
        if idNum and tostring(part.MeshId):find(idNum, 1, true) then return true end
        if _setHidden then
            pcall(_setHidden, part, "MeshId", meshId)
            if idNum and tostring(part.MeshId):find(idNum, 1, true) then return true end
        end
        return false
    end

    local function restoreHeadless()
        local saved = headSaved
        if not saved then return end
        headSaved = nil
        if saved.conn then pcall(function() saved.conn:Disconnect() end) end
        if saved.head and saved.head.Parent then
            pcall(function() saved.head.Transparency = saved.transparency end)
        end
        for decal, orig in pairs(saved.decals) do
            if decal and decal.Parent then
                pcall(function() decal.Transparency = orig end)
            end
        end
    end

    local function applyHeadless(character)
        if not headlessOn or not character or not character.Parent then return end
        local head = character:FindFirstChild("Head")
        if not head or not head:IsA("BasePart") then return end
        if headSaved and headSaved.head ~= head then restoreHeadless() end
        if not headSaved then
            local saved = {head = head, transparency = head.Transparency, decals = {}}
            saved.conn = head.ChildAdded:Connect(function(child)
                if headlessOn and child:IsA("Decal") then
                    if saved.decals[child] == nil then saved.decals[child] = child.Transparency end
                    pcall(function() child.Transparency = 1 end)
                end
            end)
            headSaved = saved
        end
        pcall(function() head.Transparency = 1 end)
        for _, child in ipairs(head:GetChildren()) do
            if child:IsA("Decal") then
                if headSaved.decals[child] == nil then headSaved.decals[child] = child.Transparency end
                pcall(function() child.Transparency = 1 end)
            end
        end
    end

    local function restoreKorblox()
        local saved = korbloxSaved
        if not saved then return end
        korbloxSaved = nil
        if saved.fallbackPart then pcall(function() saved.fallbackPart:Destroy() end) end
        if saved.charMesh then pcall(function() saved.charMesh:Destroy() end) end
        if saved.detachedAppearances then
            for _, entry in ipairs(saved.detachedAppearances) do
                if entry.obj and entry.parent and entry.parent.Parent then
                    pcall(function() entry.obj.Parent = entry.parent end)
                end
            end
        end
        if saved.detachedCharMeshes then
            for _, entry in ipairs(saved.detachedCharMeshes) do
                if entry.obj and entry.parent and entry.parent.Parent then
                    pcall(function() entry.obj.Parent = entry.parent end)
                end
            end
        end
        if saved.parts then
            for _, info in ipairs(saved.parts) do
                if info.part and info.part.Parent then
                    if info.meshId and info.meshId ~= "" then setMeshId(info.part, info.meshId) end
                    if info.textureId ~= nil then pcall(function() info.part.TextureID = info.textureId end) end
                    pcall(function() info.part.Transparency = info.transparency end)
                end
            end
        end
    end

    local function applyKorblox(character)
        if not korbloxOn or not character or not character.Parent then return end
        local upper = character:FindFirstChild("RightUpperLeg")
        if upper and upper:IsA("BasePart") then
            if korbloxSaved and korbloxSaved.character ~= character then restoreKorblox() end
            local lower = character:FindFirstChild("RightLowerLeg")
            local foot = character:FindFirstChild("RightFoot")
            if not korbloxSaved then
                korbloxSaved = {character = character, parts = {}, seen = {}, detachedAppearances = {}}
            end
            for _, part in ipairs({upper, lower, foot}) do
                if part and part:IsA("BasePart") and not korbloxSaved.seen[part] then
                    korbloxSaved.seen[part] = true
                    local entry = {part = part, transparency = part.Transparency}
                    if part:IsA("MeshPart") then
                        entry.meshId = part.MeshId
                        entry.textureId = part.TextureID
                    end
                    table.insert(korbloxSaved.parts, entry)
                end
            end
            if lower and lower:IsA("BasePart") then
                setMeshId(lower, KORBLOX_LOWER_MESH)
                pcall(function() lower.Transparency = 1 end)
            end
            if foot and foot:IsA("BasePart") then
                setMeshId(foot, KORBLOX_FOOT_MESH)
                pcall(function() foot.Transparency = 1 end)
            end
            local appliedDirect = setMeshId(upper, KORBLOX_UPPER_MESH)
            if appliedDirect then
                for _, child in ipairs(upper:GetChildren()) do
                    if child:IsA("SurfaceAppearance") then
                        table.insert(korbloxSaved.detachedAppearances, {obj = child, parent = upper})
                        pcall(function() child.Parent = nil end)
                    end
                end
                pcall(function()
                    upper.TextureID = KORBLOX_TEXTURE
                    upper.Transparency = 0
                end)
            else
                pcall(function() upper.Transparency = 1 end)
                if not (korbloxSaved.fallbackPart and korbloxSaved.fallbackPart.Parent == character) then
                    local fake = Instance.new("Part")
                    fake.Name = "Bliss_KorbloxLeg"
                    fake.Size = upper.Size
                    fake.CFrame = upper.CFrame
                    fake.Anchored = false
                    fake.CanCollide = false
                    fake.CanTouch = false
                    fake.CanQuery = false
                    fake.Massless = true
                    fake.Transparency = 0
                    local mesh = Instance.new("SpecialMesh")
                    mesh.MeshType = Enum.MeshType.FileMesh
                    mesh.MeshId = KORBLOX_UPPER_MESH
                    mesh.TextureId = KORBLOX_TEXTURE
                    mesh.Parent = fake
                    local weld = Instance.new("WeldConstraint")
                    weld.Part0 = upper
                    weld.Part1 = fake
                    weld.Parent = fake
                    fake.Parent = character
                    korbloxSaved.fallbackPart = fake
                end
            end
            return
        end
        local rleg = character:FindFirstChild("Right Leg")
        if rleg and rleg:IsA("BasePart") then
            if korbloxSaved and korbloxSaved.character ~= character then restoreKorblox() end
            if not korbloxSaved then
                korbloxSaved = {character = character, detachedCharMeshes = {}}
            end
            for _, child in ipairs(character:GetChildren()) do
                if child:IsA("CharacterMesh") and child.BodyPart == Enum.BodyPart.RightLeg
                    and child ~= korbloxSaved.charMesh then
                    table.insert(korbloxSaved.detachedCharMeshes, {obj = child, parent = character})
                    pcall(function() child.Parent = nil end)
                end
            end
            if not (korbloxSaved.charMesh and korbloxSaved.charMesh.Parent == character) then
                local cm = Instance.new("CharacterMesh")
                cm.Name = "Bliss_KorbloxRightLeg"
                cm.BodyPart = Enum.BodyPart.RightLeg
                cm.MeshId = 101851696
                cm.OverlayTextureId = 101851254
                cm.Parent = character
                korbloxSaved.charMesh = cm
            end
        end
    end

    local function apply(character)
        character = character or LocalPlayer.Character
        if not character then return end
        if headlessOn then applyHeadless(character) end
        if korbloxOn then applyKorblox(character) end
    end

    local function setHeadless(value)
        headlessOn = value == true
        if headlessOn then applyHeadless(LocalPlayer.Character) else restoreHeadless() end
    end

    local function setKorblox(value)
        korbloxOn = value == true
        if korbloxOn then applyKorblox(LocalPlayer.Character) else restoreKorblox() end
    end

    local function buildSection(tab, registerOpt)
        local section = tab:AddSection({Name = "Cosmetics"})
        local headlessToggle = section:AddToggle({
            Name = "Headless",
            Default = headlessOn,
            Callback = setHeadless,
        })
        local korbloxToggle = section:AddToggle({
            Name = "Korblox",
            Default = korbloxOn,
            Callback = setKorblox,
        })
        if registerOpt then
            registerOpt("Headless", headlessToggle, function() return headlessOn end)
            registerOpt("Korblox", korbloxToggle, function() return korbloxOn end)
        end
    end

    return {
        apply = apply,
        setHeadless = setHeadless,
        setKorblox = setKorblox,
        buildSection = buildSection,
        cleanup = function()
            headlessOn, korbloxOn = false, false
            restoreHeadless()
            restoreKorblox()
        end,
    }
end)()

local Options = {}
local function registerOption(id, handle, getter, setter)
    local object = {
        SetValue = function(self, value)
            if setter then
                setter(value)
            elseif handle and handle.SetValue then
                handle:SetValue(value)
            end
        end,
        SetValues = function(self, values)
            if handle and handle.SetValues then handle:SetValues(values) end
        end,
    }
    setmetatable(object, {__index = function(self, key)
        if key == "Value" then return getter() end
        return rawget(self, key)
    end})
    Options[id] = object
    return object
end

registerOption("SpamRPS", CpsSlider, function() return SpamRPS end, function(value)
    local rate=setCPS(value)
    if rate and CpsSlider then CpsSlider:SetValue(rate) end
end)
registerOption("SafeMode", SafeToggle, function() return SafeMode end)
registerOption("AnimFixSpam", MacroAnimFix, function() return AnimationFix end)
registerOption("SpamKey", MacroKeybind, function() return MacroKey end)
registerOption("SpamMode", nil, function() return MacroKeyMode end, setKeyMode)
registerOption("LegitMode", LegitModeToggle, function() return LegitMode_On end)
registerOption("LegitSafeMode", LegitSafeToggle, function() return LegitSafeMode end)
registerOption("LegitModeCPS", nil, function() return LegitModeCPS end, setLegitModeCPS)
registerOption("LegitBlockKey", LegitBlockKeybind, function() return LegitBlockKey end)
registerOption("RampOn", RampToggle, function() return R.on() end)
registerOption("RampStartPPS", nil, function() return R.startPPS() end, setRampStartPPS)
registerOption("RampAfterParries", nil, function() return R.afterParries() end, setRampAfterParries)
registerOption("RampSpeed", nil, function() return R.speed() end, setRampSpeed)
registerOption("RampMaxPPS", nil, function() return R.maxPPS() end, setRampMaxPPS)
registerOption("SpamToggle", SpamToggle, function() return Macro_On end)
registerOption("TBToggle", TBToggle, function() return TB_On end)
registerOption("TBKey", TBKeybind, function() return TBKey end)
registerOption("TBMode", nil, function() return TBKeyMode end, setTBKeyMode)
registerOption("AnimFixTB", TBAnimFix, function() return AnimFix_TB end)
registerOption("LockToggle", LockToggle, function() return L.on() end)
registerOption("LockKey", LockKeybind, function() return LockKey end)
registerOption("LockTarget", nil, function() return L.displayFor(L.get()) end, setLockTarget)
registerOption("CursorKey", CursorKeybind, function() return CursorKey end)

local SaveManager = {}
local InterfaceManager = {}

function SaveManager:SetLibrary(library) self.Library = library end
function SaveManager:IgnoreThemeSettings() end
function SaveManager:SetFolder(folder)
    self.folder = folder
    pcall(function()
        if makefolder then
            local path = ""
            for _, part in ipairs(string.split(folder, "/")) do
                path = path == "" and part or (path .. "/" .. part)
                if not isfolder(path) then makefolder(path) end
            end
        end
    end)
end

function SaveManager:AutoloadName()
    local folder = self.folder or "qzxp/configs"
    local ok, name = pcall(function() return readfile(folder .. "/_autoload.txt") end)
    if not ok or type(name) ~= "string" then return "" end
    name = name:gsub("%s+$", "")
    return name
end

function SaveManager:SetConfigDisplay(name)
    name = tostring(name or "")
    if name == "" then return end
    self.currentName = name
    if self._syncConfig then pcall(self._syncConfig, name) end
end

function SaveManager:Save(name)
    name = tostring(name or "")
    if name == "" then name = "default" end
    self.currentName = name
    local data = {}
    for id, option in pairs(Options) do
        if type(id) == "string" and id:sub(1,2) ~= "__" then
            local value = option.Value
            if typeof(value) == "EnumItem" then
                data[id] = {t = "EnumItem", c = tostring(value.EnumType), v = value.Name}
            elseif value ~= nil then
                data[id] = {t = type(value), v = value}
            end
        end
    end
    local ok = pcall(function()
        writefile((self.folder or "qzxp/configs") .. "/" .. name .. ".json", HttpService:JSONEncode(data))
    end)
    notify("Config", ok and ("Saved: " .. name) or "Save failed", 3)
    if ok then self:SetConfigDisplay(name) end
    return ok
end

local LOAD_PRIORITY = {
    SpamRPS = 20, LegitModeCPS = 20,
    RampStartPPS = 20, RampAfterParries = 20, RampSpeed = 20, RampMaxPPS = 20,
    SafeMode = 30, AnimFixSpam = 30,
    LegitMode = 30, LegitSafeMode = 30, RampOn = 30, AnimFixTB = 30,
    HideWhenMinimized = 35, Headless = 35, Korblox = 35,
    SpamKey = 40, SpamMode = 40, GUIToggleKey = 40,
    LegitBlockKey = 40, TBKey = 40, TBMode = 40,
    LockKey = 40, CursorKey = 40,
    SpamToggle = 90, TBToggle = 90,
}
function SaveManager:Load(name)
    name = tostring(name or "")
    if name == "" then name = "default" end
    local ok, contents = pcall(function()
        return readfile((self.folder or "qzxp/configs") .. "/" .. name .. ".json")
    end)
    if not ok or not contents then
        notify("Config", "Not found: " .. name, 3)
        return false
    end
    local okDecode, data = pcall(function() return HttpService:JSONDecode(contents) end)
    if not okDecode or type(data) ~= "table" then
        notify("Config", "Invalid config: " .. name, 3)
        return false
    end

    if type(data["TsukuyomiCPS"])=="table" then
        data.SpamRPS=data["TsukuyomiCPS"]
        data["TsukuyomiCPS"]=nil
    end
    local entries = {}
    for id, entry in pairs(data) do
        local option = Options[id]
        if option and option.SetValue and type(entry) == "table" and entry.v ~= nil then
            table.insert(entries, {id = id, entry = entry, priority = LOAD_PRIORITY[id] or 50})
        end
    end
    table.sort(entries, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.id < b.id
    end)

    loadingConfig = true
    local applied, failed = 0, 0
    for _, item in ipairs(entries) do
        local value = item.entry.v
        if item.entry.t == "EnumItem" and type(item.entry.c) == "string" and type(value) == "string" then
            local okEnum, enumItem = pcall(function()
                local enumType = item.entry.c:gsub("^Enum%.", "")
                return Enum[enumType][value]
            end)
            if okEnum and enumItem then value = enumItem end
        end
        if pcall(function() Options[item.id]:SetValue(value) end) then
            applied += 1
        else
            failed += 1
        end
    end
    loadingConfig = false
    refreshCPSUI()
    self:SetConfigDisplay(name)
    notify("Config", string.format("Loaded: %s (%d applied%s)", name, applied,
        failed > 0 and (", " .. failed .. " failed") or ""), 3)
    return true
end

function SaveManager:SetAutoload(name)
    local folder = self.folder or "qzxp/configs"
    name = tostring(name or "")
    pcall(function()
        if makefolder and not isfolder(folder) then
            local path = ""
            for _, part in ipairs(string.split(folder, "/")) do
                path = path == "" and part or (path .. "/" .. part)
                if not isfolder(path) then makefolder(path) end
            end
        end
        writefile(folder .. "/_autoload.txt", name)
    end)
    notify("Config", name ~= "" and ("Autoload: " .. name) or "Autoload cleared", 3)
end

function SaveManager:LoadAutoloadConfig()
    local folder = self.folder or "qzxp/configs"
    local ok, name = pcall(function() return readfile(folder .. "/_autoload.txt") end)
    if not ok or type(name) ~= "string" then return end
    name = name:gsub("%s+$", "")
    if name == "" then return end
    self:Load(name)
end

function SaveManager:BuildConfigSection(tab)
    local section = tab:AddSection({Name = "Config"})
    local function listConfigs()
        local list = {}
        local folder = self.folder or "qzxp/configs"
        pcall(function()
            if isfolder and isfolder(folder) then
                for _, file in ipairs(listfiles(folder)) do
                    local name = file:match("([^/\\]+)%.json$")
                    if name then table.insert(list, name) end
                end
            end
        end)
        table.sort(list)
        if #list == 0 then list = {"(no configs)"} end
        return list
    end

    local configInput
    local initial = listConfigs()
    local startup = self.currentName or self:AutoloadName()
    if startup == "" then startup = "default" end
    local startupListed = false
    for _, item in ipairs(initial) do
        if item == startup then startupListed = true break end
    end
    local configDropdown
    configDropdown = section:AddDropdown({
        Name = "Saved Configs",
        Values = initial,
        Default = startupListed and startup or initial[1],
        Callback = function(value)
            if value and value ~= "(no configs)" and configInput then
                configInput:SetValue(value)
            end
        end,
    })

    section:AddButton({
        Name = "Refresh List",
        Callback = function()
            local newList = listConfigs()
            configDropdown:SetValues(newList)
            configDropdown:SetValue(newList[1])
            if newList[1] ~= "(no configs)" then configInput:SetValue(newList[1]) end
        end,
    })

    configInput = section:AddInput({Name = "Config Name", Default = startup, Placeholder = "name"})
    self._syncConfig = function(name)
        if not name or name == "" then return end
        if configInput then configInput:SetValue(name) end
        if configDropdown then configDropdown:SetValue(name) end
    end
    local function currentName()
        local value = configInput and configInput:GetValue() or "default"
        return value ~= "" and value or "default"
    end

    section:AddButton({
        Name = "Save",
        Callback = function()
            local name = currentName()
            if self:Save(name) then
                local newList = listConfigs()
                configDropdown:SetValues(newList)
                configDropdown:SetValue(name)
                configInput:SetValue(name)
            end
        end,
    })
    section:AddButton({Name = "Load", Callback = function() self:Load(currentName()) end})
    section:AddButton({Name = "Set as Autoload", Callback = function() self:SetAutoload(currentName()) end})
    section:AddButton({Name = "Clear Autoload", Callback = function() self:SetAutoload("") end})
end

function InterfaceManager:SetLibrary(library) self.Library = library end
function InterfaceManager:SetFolder(folder) self.folder = folder end
function InterfaceManager:BuildInterfaceSection(tab)
    local section = tab:AddSection({Name = "Interface"})
    local guiKeybind = section:AddKeybind({
        Name = "GUI Toggle",
        Default = Window.Config.Keybind,
        Callback = function(key) Window.Config.Keybind = key end,
    })
    local hideToggle = section:AddToggle({
        Name = "Hide When Minimized",
        Default = false,
        Callback = function(value)
            Window.HideWhenMinimized = value
            if not value and not Window.Toggle then Window:SetOpen(true) end
        end,
    })
    registerOption("GUIToggleKey", guiKeybind, function() return Window.Config.Keybind end)
    registerOption("HideWhenMinimized", hideToggle, function() return Window.HideWhenMinimized end)
end

SaveManager:SetLibrary(NeverZen)
InterfaceManager:SetLibrary(NeverZen)
SaveManager:IgnoreThemeSettings()
InterfaceManager:SetFolder("qzxp")
SaveManager:SetFolder("qzxp/configs")
Cosmetics.buildSection(SettingsTab, registerOption)
InterfaceManager:BuildInterfaceSection(SettingsTab)
SaveManager:BuildConfigSection(SettingsTab)

track(UserInputService.InputBegan:Connect(function(input, processed)
    if LegitLoop.consume(input,true) or legitSending then return end
    if processed or NeverZen.Binding then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode == LockKey then
        if LockToggle then LockToggle:SetValue(not L.on()) end
    elseif input.KeyCode == CursorKey then
        local t = L.closestToCursor()
        if t then
            L.set(t)
            L.sync()
            if not loadingConfig then notify("Lock", t, 2) end
        end
    elseif input.KeyCode == MacroKey then
        if MacroKeyMode == "Hold" then
            MacroLoop.heldByKey = true
            if not Macro_On then SpamToggle:SetValue(true) end
        else
            if Macro_On then
                Macro_On = false
                TimeAccumulator = -1
                MacroDataStamp = 0
                SpamToggle:SetValue(false)
            else
                SpamToggle:SetValue(true)
            end
        end
    elseif input.KeyCode == TBKey then
        if TBKeyMode == "Hold" then
            TBToggle:SetValue(true)
        else
            TBToggle:SetValue(not TB_On)
        end
    end
end))
track(UserInputService.InputEnded:Connect(function(input)
    if LegitLoop.consume(input,false) or legitSending then return end
    if input.KeyCode == MacroKey and MacroKeyMode == "Hold" then
        MacroLoop.heldByKey = false
        Macro_On = false
        TimeAccumulator = -1
        MacroDataStamp = 0
        if SpamToggle then SpamToggle:SetValue(false) end
    end
    if input.KeyCode == TBKey and TBKeyMode == "Hold" then TBToggle:SetValue(false) end
end))

cleanup = function()
    if not alive then return end
    alive = false
    MacroLoop.stop()
    LegitLoop.stop()
    Macro_On = false
    TB_On = false
    clearTBLockout()

    for _, connection in ipairs(connections) do
        pcall(function() connection:Disconnect() end)
    end
    for ball in pairs(_ballAttributeConns) do pcall(unhookBallAttribute, ball) end
    for _, thread in ipairs(threads) do pcall(task.cancel, thread) end

    if hookedMT then
        pcall(function()
            if setreadonly then setreadonly(hookedMT, false) end
            if hookedMT.__index == indexHook then hookedMT.__index = oldIndex end
            if setreadonly then setreadonly(hookedMT, true) end
        end)
    end
    for ball,original in pairs(_ballCanCollideSet) do
        pcall(function() if ball.Parent then ball.CanCollide=original end end)
    end
    table.clear(_ballCanCollideSet)
    pcall(function() LegitVirtualInput:Destroy() end)
    pcall(clearLockHighlight)
    pcall(Cosmetics.cleanup)
    pcall(function() NeverZen:Unload() end)
    if getgenv().Macro_Cleanup == cleanup then getgenv().Macro_Cleanup = nil end
end

track(LocalPlayer.CharacterAppearanceLoaded:Connect(function(character)
    if alive then pcall(Cosmetics.apply, character) end
end))
track(LocalPlayer.CharacterAdded:Connect(function(character)
    task.defer(function() if alive then pcall(Cosmetics.apply, character) end end)
    task.delay(0.5, function()
        if not alive then return end
        pcall(Cosmetics.apply, character)
        Rearm("respawn")
        LegitLoop.reset()
        task.defer(checkTBNow)
        local detected = detectNativeBlockKey()
        if detected then
            LegitBlockKey = detected
            if LegitBlockKeybind then pcall(function() LegitBlockKeybind:SetValue(detected) end) end
        end
    end)
end))

getgenv().Macro_Cleanup = cleanup
RunService:UnbindFromRenderStep("Bliss_MacroBeforeInput")
RunService:UnbindFromRenderStep(MacroLoop.name)
RunService:BindToRenderStep(MacroLoop.name, Enum.RenderPriority.Camera.Value + 1, MacroLoop.run)
RunService:UnbindFromRenderStep(LegitLoop.name)
RunService:BindToRenderStep(LegitLoop.name, Enum.RenderPriority.Input.Value - 2, LegitLoop.run)
refreshCPSUI()
pcall(function() SaveManager:LoadAutoloadConfig() end)
notify("BLISS", "Loaded. Parry once to hook. " .. MacroKey.Name .. " = Macro, " .. TBKey.Name .. " = TB", 5)
print("[BLISS] loaded — macro, parry lock and event-driven Triggerbot")
