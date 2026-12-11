--!nocheck
--!nolint DeprecatedApi
--!nolint LocalShadow

-- ==========================================================================
-- PIXEL AVATAR CHANGER
--   1  Utilities          8  Avatar engine
--   2  Executor bridge    9  Catalog
--   3  HTTP              10  Shaders
--   4  Moderation guard  11  Interface
--   5  Profile spoofer   12  Startup
--   6  Config store
--   7  Player lookup
-- ==========================================================================

local Players          = game:GetService("Players")
local UIS              = game:GetService("UserInputService")
local HttpService      = game:GetService("HttpService")
local TweenService     = game:GetService("TweenService")
local RunService       = game:GetService("RunService")
local ContentProvider  = game:GetService("ContentProvider")
local InsertService    = game:GetService("InsertService")

local LocalPlayer = Players.LocalPlayer

local State = _G.__PixelAvatarChanger or {}
_G.__PixelAvatarChanger = State

State.snapshot, State.tracked, State.on = nil, nil, nil
State.worn = State.worn or {}
State.headless = State.headless or false
State.korblox = State.korblox or false
if State.autoRestore == nil then State.autoRestore = true end

State.outfits = State.outfits or {}
State.playerSpoof = State.playerSpoof or nil
State.spoofLast = State.spoofLast or nil
if State.spoofPersist == nil then State.spoofPersist = true end
if State.profileSpoofName == nil then State.profileSpoofName = false end
if State.profileSpoofUser == nil then State.profileSpoofUser = false end
if State.profilePreview == nil then State.profilePreview = false end
if State.profileSpoofShot == nil then State.profileSpoofShot = true end
if State.changerEnabled == nil then State.changerEnabled = true end
State.grave = State.grave or {}
State.unloaded = State.unloaded or false

local function bury(item)
	if item then State.grave[item] = true end
	return item
end

local function isBuried(item)
	return item ~= nil and State.grave[item] == true
end

State.hideKey = State.hideKey or nil
if State.shaderLevel == nil then State.shaderLevel = 3 end
State.assetCache = State.assetCache or {}
for _, bucket in ipairs({ "accessory", "head", "classic", "bundle" }) do
	State.assetCache[bucket] = State.assetCache[bucket] or {}
end

-- ==========================================================================
-- 1. UTILITIES - small helpers every module uses
-- ==========================================================================
local Util = {}

function Util.create(className, props, parent)
	local inst = Instance.new(className)
	for key, value in pairs(props or {}) do
		if key ~= "Parent" then inst[key] = value end
	end
	if parent then inst.Parent = parent end
	return inst
end

function Util.corner(inst, radius)
	return Util.create("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, inst)
end

function Util.stroke(inst, color, thickness, transparency)
	return Util.create("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, inst)
end

function Util.set(inst, prop, value)
	pcall(function() inst[prop] = value end)
end

function Util.destroy(inst)
	if inst then pcall(function() inst:Destroy() end) end
end

function Util.disconnect(conn)
	if conn then pcall(function() conn:Disconnect() end) end
end

function Util.clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

-- ==========================================================================
-- 2. EXECUTOR BRIDGE - finding file, clipboard and misc functions
-- ==========================================================================
local Exec = {}

do
	local aliases = {
		writefile = { "write_file", "writeFile", "WriteFile" },
		readfile = { "read_file", "readFile", "ReadFile" },
		isfile = { "is_file", "isFile", "IsFile" },
		makefolder = { "make_folder", "makeFolder", "MakeFolder" },
		isfolder = { "is_folder", "isFolder", "IsFolder" },
		delfile = { "delete_file", "deleteFile", "del_file", "DeleteFile" },
		listfiles = { "list_files", "listFiles", "ListFiles" },
		setclipboard = { "set_clipboard", "setClipboard", "toclipboard", "toClipboard" },
	}

	local holders = { "syn", "filesystem", "file", "fs", "io", "utils", "environment" }

	-- plain-lookup fallbacks: some executors expose these on the environment's
	-- __index rather than as raw entries, so rawget alone finds nothing
	local function viaIndex(container, name, depth)
		if type(container) ~= "table" or depth > 2 then return nil end
		local okIndex, resolved = pcall(function() return container[name] end)
		if okIndex and resolved ~= nil and resolved ~= container then return resolved end
		return nil
	end

	local function roots()
		local list, seen = {}, {}
		local function add(value)
			if type(value) == "table" and not seen[value] then
				seen[value] = true
				table.insert(list, value)
			end
		end

		local okEnv, current = pcall(function() return getfenv(0) end)
		if okEnv then add(current) end

		local okGenv, genv = pcall(function() return getgenv() end)
		if okGenv then add(genv) end

		local okFenv, fenv = pcall(function() return getfenv(1) end)
		if okFenv then add(fenv) end

		add(_G)
		return list
	end

	function Exec.get(name)
		local wanted = { name }
		for _, alias in ipairs(aliases[name] or {}) do table.insert(wanted, alias) end

		for _, root in ipairs(roots()) do
			for _, key in ipairs(wanted) do
				local found = rawget(root, key) or viaIndex(root, key, 0)
				if type(found) == "function" then return found end
			end

			for _, holderName in ipairs(holders) do
				local holder = rawget(root, holderName) or viaIndex(root, holderName, 0)
				if type(holder) == "table" and holder ~= root then
					for _, key in ipairs(wanted) do
						local found = rawget(holder, key) or viaIndex(holder, key, 1)
						if type(found) == "function" then return found end
					end
					for _, nestedName in ipairs(holders) do
						local nested = rawget(holder, nestedName)
						if type(nested) == "table" and nested ~= holder then
							for _, key in ipairs(wanted) do
								local found = rawget(nested, key) or viaIndex(nested, key, 2)
								if type(found) == "function" then return found end
							end
						end
					end
				end
			end
		end

		for _, key in ipairs(wanted) do
			local found = rawget(_G, key)
			if type(found) == "function" then return found end
		end
		return nil
	end

	-- one-shot report so a user can see which executor functions were found
	function Exec.missing(...)
		local names = { ... }
		local pieces = {}
		for _, name in ipairs(names) do table.insert(pieces, name) end
		return "no file API (" .. table.concat(pieces, ", ") .. " missing)"
	end

	function Exec.availability()
		local report = {}
		for _, name in ipairs({ "writefile", "readfile", "isfile", "isfolder", "makefolder",
			"listfiles", "delfile", "setclipboard" }) do
			table.insert(report, name .. "=" .. (Exec.get(name) and "yes" or "no"))
		end
		return table.concat(report, " ")
	end

	function Exec.call(name, ...)
		local fn = Exec.get(name)
		if type(fn) ~= "function" then return false, nil end
		return pcall(fn, ...)
	end
end

-- ==========================================================================
-- 3. HTTP - proxy chain and request helpers
-- ==========================================================================
local Http = {}

do
	local ENDPOINTS = {
		{ label = "roblox",       url = function(sub, path) return "https://" .. sub .. ".roblox.com" .. path end },
		{ label = "roproxy",      url = function(sub, path) return "https://" .. sub .. ".roproxy.com" .. path end },
		{ label = "jina/roproxy", url = function(sub, path) return "https://r.jina.ai/https://" .. sub .. ".roproxy.com" .. path end },
		{ label = "allorigins",   url = function(sub, path, enc) return "https://api.allorigins.win/raw?url=" .. enc("https://" .. sub .. ".roproxy.com" .. path) end },
		{ label = "jina/roblox",  url = function(sub, path) return "https://r.jina.ai/https://" .. sub .. ".roblox.com" .. path end },
	}

	local HEADERS = {
		["Accept"] = "application/json",
		["Roblox-Place-Id"] = "",
		["Roblox-Universe-Id"] = "",
	}

	local ANIM_TYPE_SLOT = {
		[48] = "climb", [50] = "fall", [51] = "idle", [52] = "jump",
		[53] = "run",   [54] = "swim", [55] = "walk",
	}

	local requestFn, requestResolved = nil, false
	local responseCache = {}
	local cacheSize = 0
	local CACHE_LIMIT = 240
	local bundleCache = State.assetCache.bundle

	local function getRequestFn()
		if requestResolved then return requestFn end
		requestResolved = true
		requestFn = Exec.get("http_request") or Exec.get("request")
		if not requestFn then
			local syn = Exec.get("syn")
			if type(syn) == "table" then requestFn = syn.request end
		end
		if not requestFn then
			local http = Exec.get("http")
			if type(http) == "table" then requestFn = http.request end
		end
		return requestFn
	end

	local function urlEncode(text)
		local ok, encoded = pcall(function() return HttpService:UrlEncode(text) end)
		return ok and encoded or text
	end

	function Http.request(url)
		local request = getRequestFn()
		if request then
			local ok, response = pcall(request, { Url = url, Method = "GET", Headers = HEADERS })
			if ok and type(response) == "table" then
				local status = response.StatusCode or response.status_code
				local body = response.Body or response.body
				if (not status or status < 400) and type(body) == "string" and body ~= "" then
					return body
				end
				if status and status >= 400 then return nil, "HTTP " .. tostring(status) end
			end
		end

		local ok, body = pcall(function() return game:HttpGet(url, true) end)
		if ok and type(body) == "string" and body ~= "" then return body end
		return nil, "no HTTP access"
	end

	local function extractJson(body)
		local text = tostring(body):gsub("^%s+", "")
		local first = string.sub(text, 1, 1)

		if first ~= "{" and first ~= "[" then
			local startPos = string.find(text, "{", 1, true)
			local _, endPos = string.find(text, "^.*}")
			if not (startPos and endPos and endPos > startPos) then
				if first == "<" then return nil, "proxy returned HTML" end
				return nil, "unreadable: " .. string.sub(text, 1, 40)
			end
			text = string.sub(text, startPos, endPos)
		end

		local ok, data = pcall(function() return HttpService:JSONDecode(text) end)
		if not ok or type(data) ~= "table" then
			return nil, "bad JSON: " .. string.sub(text, 1, 40)
		end
		return data
	end

	local function orderedEndpoints()
		local order = {}
		local best = State.bestEndpoint
		if best and ENDPOINTS[best] then table.insert(order, best) end
		for index = 1, #ENDPOINTS do
			if index ~= best then table.insert(order, index) end
		end
		return order
	end

	function Http.getJson(path, sub)
		sub = sub or "catalog"
		local cacheKey = sub .. path
		local cached = responseCache[cacheKey]
		if cached then return cached end

		local lastErr = "no HTTP access"

		for _, index in ipairs(orderedEndpoints()) do
			local endpoint = ENDPOINTS[index]
			local body, err = Http.request(endpoint.url(sub, path, urlEncode))

			if body then
				local data, decodeErr = extractJson(body)

				if data and type(data.data) == "table" and type(data.data.content) == "string" then
					local inner = extractJson(data.data.content)
					if inner then data = inner end
				end

				if data then
					if data.errors then
						local first = data.errors[1]
						local message = first and first.message or ""
						lastErr = (message ~= "" and message) or "blocked by Roblox bot check"
					else
						State.bestEndpoint = index
						if cacheSize < CACHE_LIMIT then
							responseCache[cacheKey] = data
							cacheSize = cacheSize + 1
						end
						return data
					end
				else
					lastErr = decodeErr or "unreadable response"
				end
			elseif err then
				lastErr = err
			end
		end

		if string.find(string.lower(lastErr), "in%-experience") then
			lastErr = "Roblox blocked in-experience search"
		end
		return nil, lastErr
	end

	function Http.resolveTemplate(id)
		local body = Http.request("https://assetdelivery.roblox.com/v1/asset/?id=" .. tostring(id))
		if not body then return nil end
		local imageId = string.match(body, "<url>[^<]-id=(%d+)")
			or string.match(body, "rbxassetid://(%d+)")
		if imageId then return "rbxassetid://" .. imageId end
		return nil
	end

	function Http.fetchAnimationBundle(bundleId)
		local cached = bundleCache[bundleId]
		if cached then return cached end

		local details, err = Http.getJson("/v1/bundles/" .. tostring(bundleId) .. "/details")
		if not details then return nil, err or "bundle lookup failed" end
		if details.bundleType and details.bundleType ~= "AvatarAnimations" then
			return nil, "not an animation bundle"
		end

		local slots, lookupIds = {}, {}
		for _, item in ipairs(details.items or {}) do
			if item.type == "Asset" and item.id then
				local assetType = item.assetType or item.AssetTypeId
				local slot = assetType and ANIM_TYPE_SLOT[assetType]
				if slot then
					slots[slot] = item.id
				else
					table.insert(lookupIds, item.id)
				end
			end
		end
		if next(slots) == nil and #lookupIds == 0 then return nil, "bundle has no animations" end

		local pending = #lookupIds
		for _, assetId in ipairs(lookupIds) do
			task.spawn(function()
				local slot
				for attempt = 1, 2 do
					local info = Http.getJson("/v2/assets/" .. tostring(assetId) .. "/details", "economy")
					slot = info and ANIM_TYPE_SLOT[info.AssetTypeId]
					if slot then break end
					if attempt < 2 then task.wait(0.2) end
				end
				if slot then slots[slot] = assetId end
				pending = pending - 1
			end)
		end

		local waited = 0
		while pending > 0 and waited < 12 do
			task.wait(0.1)
			waited = waited + 0.1
		end
		if next(slots) == nil then
			if pending > 0 then return nil, "animation lookup timed out" end
			return nil, "could not resolve animations"
		end

		bundleCache[bundleId] = slots
		return slots
	end
end


-- ==========================================================================
-- 4. MODERATION GUARD - keeps risky asset ids from being requested
-- ==========================================================================
local ModCheck = {}

do
	function ModCheck.connected()
		if _G.Hyperion then return true end
		local ok, core = pcall(function() return game:GetService("CoreGui") end)
		if not ok or not core then return false end

		local names = { "Hyperion", "Byfron", "ExploitGui", "Fluxus", "Delta", "Wave", "Synapse", "ScriptBlox", "Xeno", "Vega", "AWP", "Solara", "Swift", "Krnl" }
		for _, name in ipairs(names) do
			if core:FindFirstChild(name, true) then return true end
		end
		return false
	end

	function ModCheck.note()
		if ModCheck.connected() then
			return "Moderator flag: your client has an executor attached, so this is detectable. Alt account only."
		end
		return nil
	end
end


-- ==========================================================================
-- 5. PROFILE SPOOFER - display name, username and headshot
-- ==========================================================================
local ProfileSpoof = {}

do
	local spoofedLabels = setmetatable({}, { __mode = "k" })
	local hookedLabels = setmetatable({}, { __mode = "k" })
	local watchedRoots = setmetatable({}, { __mode = "k" })
	local connections = {}

	local function track(connection)
		if connection then table.insert(connections, connection) end
		return connection
	end

	local function nameOn() return State.profileSpoofName == true end
	local function userOn() return State.profileSpoofUser == true end
	local function shotOn() return State.profileSpoofShot ~= false end

	local function active()
		return nameOn() or userOn()
	end

	function ProfileSpoof.enabled()
		return active()
	end

	local function targetId()
		local spoof = State.playerSpoof
		if spoof and spoof.userId then return spoof.userId end
		return nil
	end

	local function headshotFor(id)
		return string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", tonumber(id) or 0)
	end

	local function myHeadshot()
		return headshotFor(LocalPlayer.UserId)
	end

	local function roots()
		local out = {}
		local core = nil
		pcall(function() core = game:GetService("CoreGui") end)
		if core then
			local list = core:FindFirstChild("PlayerList")
			if list then table.insert(out, list) end
			local gui = core:FindFirstChild("RobloxGui")
			local inner = gui and gui:FindFirstChild("PlayerList")
			if inner then table.insert(out, inner) end
		end
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		local board = playerGui and playerGui:FindFirstChild("Leaderboard")
		if board then table.insert(out, board) end
		return out
	end

	local function wanted(state)
		if state.kind == "username" and State.profileSpoofUser ~= true then return nil end
		if state.kind == "displayName" and State.profileSpoofName ~= true then return nil end
		local spoof = State.playerSpoof
		if not spoof then return nil end
		local base = (state.kind == "username") and spoof.name or (spoof.displayName or spoof.name)
		if not base then return nil end
		return (state.prefix or "") .. base
	end

	local function stillMine(text)
		local name, display = LocalPlayer.Name, LocalPlayer.DisplayName
		return text == name or text == "@" .. name or text == display or text == "@" .. display
	end

	local function enforce(labelInst, state)
		local want = wanted(state)
		if not want then return end
		if labelInst.Text ~= want then labelInst.Text = want end
		state.last = want
	end

	local function hookLabel(labelInst)
		if hookedLabels[labelInst] then return end
		hookedLabels[labelInst] = true
		track(labelInst:GetPropertyChangedSignal("Text"):Connect(function()
			if not active() then return end
			local state = spoofedLabels[labelInst]
			if not state then return end
			local want = wanted(state)
			if not want then return end
			local now = labelInst.Text
			if now == want then
				state.last = want
				return
			end
			if stillMine(now) or (state.last and now == state.last) then
				labelInst.Text = want
				state.last = want
			end
		end))
	end

	local function classifyLabel(labelInst)
		if not labelInst then return end
		if not (labelInst:IsA("TextLabel") or labelInst:IsA("TextButton") or labelInst:IsA("TextBox")) then return end

		local state = spoofedLabels[labelInst]
		if state then
			local want = wanted(state)
			if not want then return end
			local now = labelInst.Text
			if now ~= want and (stillMine(now) or (state.last and now == state.last)) then
				labelInst.Text = want
			end
			state.last = want
			return
		end

		local text = labelInst.Text
		if type(text) ~= "string" then return end
		local at = string.sub(text, 1, 1) == "@"
		local plain = at and string.sub(text, 2) or text
		if plain ~= LocalPlayer.Name and plain ~= LocalPlayer.DisplayName then return end

		local kind = at and "username" or "displayName"
		if (kind == "username" and not userOn()) or (kind == "displayName" and not nameOn()) then
			return
		end

		spoofedLabels[labelInst] = { kind = kind, prefix = at and "@" or "" }
		hookLabel(labelInst)
		enforce(labelInst, spoofedLabels[labelInst])
	end

	local function isHeadshot(img)
		if img.Name == "HeadShot" then return true end
		local image = img.Image
		if type(image) ~= "string" then return false end
		return string.find(image, tostring(LocalPlayer.UserId), 1, true) ~= nil
	end

	local function classifyImage(img)
		if not (img:IsA("ImageLabel") or img:IsA("ImageButton")) then return end
		if not shotOn() then return end
		local id = targetId()
		if not id then return end
		if isHeadshot(img) then
			local want = headshotFor(id)
			if img.Image ~= want then img.Image = want end
		end
	end

	local function applyTo(container)
		if not container then return end
		for _, descendant in ipairs(container:GetDescendants()) do
			classifyLabel(descendant)
			classifyImage(descendant)
		end
	end

	local function watch(root)
		if not root or watchedRoots[root] then return end
		watchedRoots[root] = true
		track(root.DescendantAdded:Connect(function(descendant)
			classifyLabel(descendant)
			classifyImage(descendant)
		end))
	end

	function ProfileSpoof.apply()
		if not targetId() then return end
		if not (active() or shotOn()) then return end
		for _, root in ipairs(roots()) do
			watch(root)
			pcall(applyTo, root)
		end
	end

	function ProfileSpoof.refresh()
		if not shotOn() then return end
		local id = targetId()
		if not id then return end
		local want = headshotFor(id)
		for _, root in ipairs(roots()) do
			pcall(function()
				for _, descendant in ipairs(root:GetDescendants()) do
					if (descendant:IsA("ImageLabel") or descendant:IsA("ImageButton"))
						and isHeadshot(descendant) and descendant.Image ~= want then
						descendant.Image = want
					end
				end
			end)
		end
	end

	function ProfileSpoof.restore()
		local mine = myHeadshot()
		for _, root in ipairs(roots()) do
			pcall(function()
				for _, descendant in ipairs(root:GetDescendants()) do
					local state = spoofedLabels[descendant]
					if state then
						local keep = (state.kind == "username" and userOn()) or (state.kind == "displayName" and nameOn())
						if not keep then
							local original = (state.kind == "username") and LocalPlayer.Name or LocalPlayer.DisplayName
							descendant.Text = (state.prefix or "") .. tostring(original)
							spoofedLabels[descendant] = nil
						end
					elseif (descendant:IsA("ImageLabel") or descendant:IsA("ImageButton")) and isHeadshot(descendant) then
						descendant.Image = mine
					end
				end
			end)
		end
	end

	function ProfileSpoof.stop()
		State.profileSpoofName, State.profileSpoofUser = false, false
		State.profilePreview = false
		ProfileSpoof.restore()
		for _, connection in ipairs(connections) do Util.disconnect(connection) end
		connections = {}
		spoofedLabels = setmetatable({}, { __mode = "k" })
		hookedLabels = setmetatable({}, { __mode = "k" })
		watchedRoots = setmetatable({}, { __mode = "k" })
	end
end

-- ==========================================================================
-- 6. CONFIG STORE - files, presets, autoload, serialisation
-- ==========================================================================
local Config = {}
local Shaders
local Avatar
-- ==========================================================================
-- 7. PLAYER LOOKUP - resolve a name or id, then spoof
-- ==========================================================================
local PlayerLookup = {}

do
	local directoryCache = {}

	local function trim(text)
		return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
	end

	local function resolveId(query)
		query = trim(query)
		if query == "" then return nil, "enter a username or user id" end

		local numeric = tonumber(query)
		if numeric then
			local userId = math.floor(numeric)
			if userId < 1 then return nil, "that user id looks wrong" end
			return userId
		end

		local cached = directoryCache[string.lower(query)]
		if cached then return cached end

		for attempt = 1, 3 do
			local success, userId = pcall(function() return Players:GetUserIdFromNameAsync(query) end)
			if success and type(userId) == "number" and userId > 0 then
				directoryCache[string.lower(query)] = userId
				return userId
			end
			if attempt < 3 then task.wait(0.4) end
		end

		local partial
		local found = pcall(function()
			local page = Players:GetPlayers()
			for _, other in ipairs(page) do
				if string.lower(other.Name) == string.lower(query) or string.lower(other.DisplayName) == string.lower(query) then
					partial = other.UserId
				end
			end
		end)
		if found and partial then return partial end

		return nil, "no account named " .. query
	end

	local function describe(userId)
		local description
		local ok = pcall(function() description = Players:GetHumanoidDescriptionFromUserId(userId) end)
		if ok and description then return description end
		return nil
	end

	local function nameOf(userId)
		local name
		local ok = pcall(function() name = Players:GetNameFromUserIdAsync(userId) end)
		if ok and type(name) == "string" and name ~= "" then return name end
		return "user " .. tostring(userId)
	end

	local function displayNameOf(userId)
		local name
		local ok = pcall(function() name = Players:GetUserDisplayNameFromUserIdAsync(userId) end)
		if ok and type(name) == "string" and name ~= "" then return name end
		return nil
	end

	function PlayerLookup.describe(userId)
		return describe(userId)
	end

	function PlayerLookup.headshotUrl(userId)
		return string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", tonumber(userId) or 0)
	end

	function PlayerLookup.fetch(query)
		local userId, err = resolveId(query)
		if not userId then return nil, err end

		local description = describe(userId)
		if not description then
			return nil, "Roblox would not hand over that avatar (try again in a second)"
		end

		local rig = "R15"
		local okRig, rigType = pcall(function() return description.RigType end)
		if okRig and rigType ~= nil then rig = tostring(rigType):gsub("Enum.HumanoidRigType%.", "") end

		local outfit = {}
		local function grab(field, kind, assetType)
			local ok, value = pcall(function() return description[field] end)
			if ok and type(value) == "number" and value > 0 then table.insert(outfit, { id = value, name = kind, kind = kind, assetType = assetType }) end
		end
		grab("Shirt", "shirt", 11)
		grab("Pants", "pants", 12)
		grab("GraphicTShirt", "t-shirt", 2)

		local headId
		local okHead, headValue = pcall(function() return description.Head end)
		if okHead and type(headValue) == "number" and headValue > 0 then headId = headValue end

		local accessoryNames = {
			"HatAccessories", "HairAccessories", "FaceAccessories", "NeckAccessories",
			"ShoulderAccessories", "FrontAccessories", "BackAccessories", "WaistAccessories",
		}
		local accessoryTotal = 0
		for _, field in ipairs(accessoryNames) do
			local ok, list = pcall(function() return description[field] end)
			if ok and type(list) == "string" and list ~= "" then
				accessoryTotal = accessoryTotal + #list:split(",")
			end
		end

		return {
			userId = userId,
			name = nameOf(userId),
			displayName = displayNameOf(userId),
			rig = rig,
			description = description,
			headId = headId,
			outfit = outfit,
			accessories = accessoryTotal,
			headshot = PlayerLookup.headshotUrl(userId),
		}
	end

	function PlayerLookup.apply(player, character)
		if not player then return false, "nothing loaded" end
		if State.spoofBusy then return false, "already applying" end
		if not player.userId then return false, "no target" end

		character = character or LocalPlayer.Character
		if not character then return false, "no character" end

		-- the avatar changer and the spoofer must never run at the same time
		if State.changerEnabled then
			pcall(Avatar.suspendLook)
			State.changerEnabled = false
		end

		local ok, attached, failed = Avatar.spoofAvatar(player.userId, character)
		if not ok then return false, attached end

		State.playerSpoof = {
			userId = player.userId,
			name = player.name,
			displayName = player.displayName,
			rig = player.rig,
			headshot = PlayerLookup.headshotUrl(player.userId),
			accessories = attached,
			failed = failed,
			outfit = player.outfit,
			appliedAt = os.time(),
		}
		State.spoofLast = State.playerSpoof
		Config.save()

		return true, player.name, failed
	end

	function PlayerLookup.restore()
		State.spoofBusy = false
		State.playerSpoof = nil
		Config.save()
		return Avatar.revertSpoof()
	end

	function PlayerLookup.clear()
		State.playerSpoof = nil
		State.spoofRecord = nil
		Config.save()
	end
end

do
	local FOLDER = "PixelAvatarChanger"
	local PATH = FOLDER .. "/avatar.json"
	local ASSET_PATH = FOLDER .. "/assets.txt"
	local OUTFIT_PATH = FOLDER .. "/outfits.json"
	local PRESET_FOLDER = FOLDER .. "/configs"
	local AUTOLOAD_PATH = PRESET_FOLDER .. "/_autoload.txt"
	local suspended = false

	local function ensurePresetFolder()
		local makefolder = Exec.get("makefolder")
		if not makefolder then return end
		pcall(makefolder, PRESET_FOLDER)
	end

	local function ensureFolder()
		local isfolder, makefolder = Exec.get("isfolder"), Exec.get("makefolder")
		if not (isfolder and makefolder) then return end
		pcall(function()
			if not isfolder(FOLDER) then makefolder(FOLDER) end
		end)
	end

	function Config.suspend(value)
		suspended = value and true or false
	end

	function Config.packSpoof(spoof)
		if type(spoof) ~= "table" or not spoof.userId then return nil end
		local outfit = {}
		for _, entry in ipairs(spoof.outfit or {}) do
			table.insert(outfit, {
				id = entry.id, name = entry.name, kind = entry.kind, assetType = entry.assetType,
				itemType = entry.itemType, headType = entry.headType,
			})
		end
		return {
			userId = spoof.userId,
			name = spoof.name,
			displayName = spoof.displayName,
			rig = spoof.rig,
			headshot = spoof.headshot,
			accessories = spoof.accessories,
			appliedAt = spoof.appliedAt,
			outfit = outfit,
		}
		end

	function Config.unpackSpoof(packed)
		if type(packed) ~= "table" or not packed.userId then return nil end
		local outfit = {}
		for _, entry in ipairs(packed.outfit or {}) do
			local id = tonumber(entry.id)
			if id then
				table.insert(outfit, {
					id = id, name = entry.name, kind = entry.kind,
					assetType = tonumber(entry.assetType), itemType = entry.itemType,
					headType = entry.headType,
				})
			end
		end
		return {
			userId = tonumber(packed.userId),
			name = tostring(packed.name or "?"),
			displayName = packed.displayName,
			rig = packed.rig,
			headshot = packed.headshot,
			accessories = tonumber(packed.accessories) or 0,
			appliedAt = packed.appliedAt,
			outfit = outfit,
		}
		end

	local prettyJson

	local function outfitEntry(entry)
		return {
			id = tonumber(entry.id),
			name = entry.name,
			kind = entry.kind,
			assetType = tonumber(entry.assetType),
			itemType = entry.itemType,
			bundleId = entry.bundleId,
			headType = entry.headType,
		}
	end

	function Config.outfitPayload()
		local list = {}
		for _, outfit in ipairs(State.outfits or {}) do
			local entry = {
				name = tostring(outfit.name or "Outfit"),
				headless = outfit.headless and true or false,
				korblox = outfit.korblox and true or false,
				created = tonumber(outfit.created) or os.time(),
				assetIds = Config.assetIds(outfit.worn),
				items = {},
			}
			for _, item in ipairs(outfit.worn or {}) do
				table.insert(entry.items, outfitEntry(item))
			end
			table.insert(list, entry)
		end
		return {
			version = 8,
			updatedAt = os.time(),
			count = #list,
			outfits = list,
		}
	end

	function Config.writeOutfits()
		local writefile = Exec.get("writefile")
		if not writefile then return false, Exec.missing("writefile") end
		ensureFolder()
		local body = prettyJson(Config.outfitPayload())
		local ok = pcall(writefile, OUTFIT_PATH, body)
		return ok, ok and OUTFIT_PATH or "write failed"
	end

	function Config.readOutfits()
		local readfile = Exec.get("readfile")
		if not readfile then return nil, Exec.missing("readfile") end
		local okExists, exists = pcall(Exec.get("isfile") or function() return true end, OUTFIT_PATH)
		if not okExists or not exists then return nil, "no outfits file" end
		local okRead, body = pcall(readfile, OUTFIT_PATH)
		if not okRead or type(body) ~= "string" or body == "" then return nil, "unreadable" end
		local okDecode, data = pcall(function() return HttpService:JSONDecode(body) end)
		if not okDecode or type(data) ~= "table" or type(data.outfits) ~= "table" then
			return nil, "corrupt outfits file"
		end

		local list = {}
		for _, outfit in ipairs(data.outfits) do
			local worn = Config.unpackList(outfit.items)
			if #worn == 0 then
				for _, id in ipairs(outfit.assetIds or {}) do
					local numeric = tonumber(id)
					if numeric then
						table.insert(worn, { id = math.floor(numeric), kind = "asset" })
					end
				end
			end
			if #worn > 0 or outfit.name then
				table.insert(list, {
					name = tostring(outfit.name or "Outfit"),
					created = tonumber(outfit.created) or os.time(),
					headless = outfit.headless and true or false,
					korblox = outfit.korblox and true or false,
					worn = worn,
				})
			end
		end
		return list
	end

	function Config.assetIds(list)
		local ids = {}
		for _, entry in ipairs(list or {}) do
			local id = tonumber(entry and entry.id)
			if id then table.insert(ids, math.floor(id)) end
		end
		return ids
	end

	local function assetReport()
		local lines = { "Pixel Avatar Changer - asset ids", "" }
		local function block(title, list)
			table.insert(lines, title)
			if #list == 0 then
				table.insert(lines, "  (none)")
			end
			for _, entry in ipairs(list) do
				table.insert(lines, string.format("  %d  %s  %s", tonumber(entry.id) or 0,
					tostring(entry.kind or "?"), tostring(entry.name or "")))
			end
			table.insert(lines, "")
		end
		block("worn:", State.worn)
		if State.playerSpoof then
			block("spoofed avatar (" .. tostring(State.playerSpoof.name) .. "):",
				State.playerSpoof.outfit or {})
		end
		for _, outfit in ipairs(State.outfits) do
			block("outfit " .. tostring(outfit.name) .. ":", outfit.worn or {})
		end
		return table.concat(lines, "\n")
	end

	function Config.writeAssets()
		local writefile = Exec.get("writefile")
		if not writefile then return false, Exec.missing("writefile") end
		ensureFolder()
		local ok = pcall(writefile, ASSET_PATH, assetReport())
		return ok, ok and ASSET_PATH or "write failed"
	end

	local function isArray(list)
		local count = 0
		for key in pairs(list) do
			if type(key) ~= "number" then return false end
			count = count + 1
		end
		for index = 1, count do
			if list[index] == nil then return false end
		end
		return true, count
	end

	local ESCAPES = {
		['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f",
		["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
	}

	local function quote(text)
		local body = tostring(text):gsub('[%z\1-\31"\\]', function(char)
			return ESCAPES[char] or string.format("\\u%04x", string.byte(char))
		end)
		return '"' .. body .. '"'
	end

	function prettyJson(value, indent, depth)
		indent = indent or "  "
		depth = depth or 0
		local kind = type(value)
		if kind == "nil" then return "null" end
		if kind == "boolean" then return value and "true" or "false" end
		if kind == "number" then
			if value ~= value or value == math.huge or value == -math.huge then return "null" end
			if math.floor(value) == value then return string.format("%d", value) end
			return tostring(value)
		end
		if kind == "string" then return quote(value) end
		if kind ~= "table" then return quote(tostring(value)) end

		local pad = string.rep(indent, depth + 1)
		local closePad = string.rep(indent, depth)
		local array, count = isArray(value)
		local parts = {}

		if array then
			for index = 1, count do
				table.insert(parts, pad .. prettyJson(value[index], indent, depth + 1))
			end
			if #parts == 0 then return "[]" end
			return "[\n" .. table.concat(parts, ",\n") .. "\n" .. closePad .. "]"
		end

		local keys = {}
		for key in pairs(value) do table.insert(keys, tostring(key)) end
		table.sort(keys)
		for _, key in ipairs(keys) do
			local item = value[key]
			if item == nil and value[tonumber(key)] ~= nil then item = value[tonumber(key)] end
			if item ~= nil then
				table.insert(parts, pad .. quote(key) .. ": " .. prettyJson(item, indent, depth + 1))
			end
		end
		if #parts == 0 then return "{}" end
		return "{\n" .. table.concat(parts, ",\n") .. "\n" .. closePad .. "}"
	end

	Config.pretty = prettyJson

	local writeNow

	local function safeName(name)
		name = tostring(name or ""):gsub("[^%w_%- ]", ""):gsub("^%s+", ""):gsub("%s+$", "")
		if name == "" then return "default" end
		if #name > 32 then name = string.sub(name, 1, 32) end
		return name
	end

	local inflate

	local function presetPath(name)
		return PRESET_FOLDER .. "/" .. safeName(name) .. ".json"
	end

	local function readPreset(name)
		local readfile = Exec.get("readfile")
		if not readfile then return nil, Exec.missing("readfile") end
		local okRead, body = pcall(readfile, presetPath(name))
		if not okRead or type(body) ~= "string" or body == "" then return nil, "not found" end
		local okDecode, data = pcall(function() return HttpService:JSONDecode(body) end)
		if not okDecode or type(data) ~= "table" then return nil, "unreadable" end
		return inflate(data)
	end

	function Config.list()
		local names = {}
		local listfiles, isfolder = Exec.get("listfiles"), Exec.get("isfolder")
		if listfiles and isfolder then
			local okFiles, files = pcall(listfiles, PRESET_FOLDER)
			if okFiles and type(files) == "table" then
				for _, file in ipairs(files) do
					local name = tostring(file):match("([^/\\]+)%.json$")
					if name then table.insert(names, name) end
				end
			end
		end
		if #names == 0 then
			for name in pairs(State.presets or {}) do table.insert(names, name) end
		end
		table.sort(names)
		return names
	end

	function Config.current()
		local cfg = State.memoryConfig
		if type(cfg) ~= "table" then return nil end
		return cfg
	end

	local function describe(value)
		if typeof ~= nil then
			local okType, valueType = pcall(function() return typeof(value) end)
			if okType and valueType == "EnumItem" then
				local okName, enumName = pcall(function() return tostring(value.EnumType) end)
				return { t = "EnumItem", c = okName and enumName or nil, v = value.Name }
			end
		end
		return { t = type(value), v = value }
	end

	local function flatten(cfg)
		local out = {}
		for key, value in pairs(cfg or {}) do
			if type(key) == "string" and string.sub(key, 1, 2) ~= "__"
				and key ~= "name" and key ~= "savedAt" then
				if value ~= nil then out[key] = describe(value) end
			end
		end
		return out
	end

	function inflate(flat)
		local cfg = {}
		for key, entry in pairs(flat or {}) do
			if type(key) == "string" and type(entry) == "table" and entry.v ~= nil then
				cfg[key] = entry.v
			end
		end
		return cfg
	end

	function Config.savePreset(name)
		name = safeName(name)
		local writefile = Exec.get("writefile")
		pcall(writeNow)
		local cfg = State.memoryConfig
		if type(cfg) ~= "table" then return false, "nothing to save" end
		cfg.name = name
		cfg.savedAt = os.time()
		State.presets = State.presets or {}
		State.presets[name] = cfg
		State.presetName = name
		if not writefile then
			Config.save()
			return true, "memory only"
		end
		ensureFolder()
		ensurePresetFolder()
		local okEncode, json = pcall(function() return prettyJson(flatten(cfg)) end)
		if not okEncode or type(json) ~= "string" then return false, "encode failed" end
		local okWrite = pcall(writefile, presetPath(name), json)
		if not okWrite then
			Config.save()
			return true, "memory only"
		end
		return true, presetPath(name)
	end

	function Config.autoloadName()
		local readfile = Exec.get("readfile")
		if not readfile then return "" end
		local ok, body = pcall(readfile, AUTOLOAD_PATH)
		if not ok or type(body) ~= "string" then return "" end
		body = body:gsub("^%s+", ""):gsub("%s+$", "")
		return body
	end

	function Config.setAutoload(name)
		name = safeName(name or "")
		if name == "" then name = "default" end
		local writefile = Exec.get("writefile")
		if not writefile then return false, Exec.missing("writefile") end
		ensureFolder()
		ensurePresetFolder()
		local ok = pcall(writefile, AUTOLOAD_PATH, name)
		State.autoload = name
		return ok, ok and name or "write failed"
	end

	function Config.clearAutoload()
		local writefile = Exec.get("writefile")
		State.autoload = nil
		if not writefile then return false, Exec.missing("writefile") end
		local ok = pcall(writefile, AUTOLOAD_PATH, "")
		return ok
	end

	-- later entries depend on earlier ones (a spoof must exist before its outfit lands)
	local LOAD_ORDER = {
		"changerEnabled", "shaderOn", "spoofPersist", "autoRestore", "headless", "korblox",
		"profileSpoofName", "profileSpoofUser", "profileSpoofShot", "hideKey",
		"windowOffset", "uiScale", "activeTab", "playerSpoof", "spoofLast", "outfits", "worn",
	}
	local LOAD_RANK = {}
	for rank, key in ipairs(LOAD_ORDER) do LOAD_RANK[key] = rank end

	function Config.unpackList(list)
		local out = {}
		for _, entry in ipairs(list or {}) do
			local id = tonumber(entry and entry.id)
			if id then
				table.insert(out, {
					id = math.floor(id),
					name = entry.name,
					kind = entry.kind,
					assetType = tonumber(entry.assetType),
					itemType = entry.itemType,
					bundleId = entry.bundleId,
					headType = entry.headType,
				})
			end
		end
		return out
	end

	local function applyPreset(cfg)
		if type(cfg) ~= "table" then return 0, 0 end
		local keys = {}
		for key in pairs(cfg) do
			if key ~= "name" and key ~= "savedAt" and key ~= "version" and key ~= "assets" then
				table.insert(keys, key)
			end
		end
		table.sort(keys, function(a, b)
			local ra, rb = LOAD_RANK[a] or 99, LOAD_RANK[b] or 99
			if ra ~= rb then return ra < rb end
			return tostring(a) < tostring(b)
		end)

		local name = tostring(cfg.name or "config")
		local applied, failed = 0, 0
		for _, key in ipairs(keys) do
			local ok = pcall(function()
				Config.applyField(key, cfg[key])
			end)
			if ok then applied = applied + 1 else failed = failed + 1 end
		end
		Config.applyAssets(cfg.assets)
		State.presetName = name
		return applied, failed
	end

	function Config.applyField(key, value)
		if key == "hideKey" and value ~= nil then State.hideKey = tostring(value) end
		if key == "spoofPersist" then State.spoofPersist = (value ~= false) end
		if key == "profileSpoofName" then State.profileSpoofName = (value == true) end
		if key == "profileSpoofUser" then State.profileSpoofUser = (value == true) end
		if key == "profileSpoofShot" then State.profileSpoofShot = (value ~= false) end
		if key == "changerEnabled" then State.changerEnabled = (value ~= false) end
		if key == "shaderOn" and Config.setShaders then
			local ok = pcall(Config.setShaders, value == true)
			State.shaderOn = (value == true) and ok
		end
		if key == "activeTab" then State.activeTab = tonumber(value) or State.activeTab end
		if key == "uiScale" then State.uiScale = tonumber(value) or State.uiScale end
		if key == "windowOffset" and type(value) == "table" then
			State.windowOffset = { x = tonumber(value.x) or 0, y = tonumber(value.y) or 0 }
		end
		if key == "headless" then State.headless = value and true or false end
		if key == "korblox" then State.korblox = value and true or false end
		if key == "autoRestore" then State.autoRestore = (value ~= false) end
		if key == "playerSpoof" then State.playerSpoof = Config.unpackSpoof(value) or State.playerSpoof end
		if key == "spoofLast" then State.spoofLast = Config.unpackSpoof(value) or State.spoofLast end
		if key == "outfits" and type(value) == "table" then
			State.outfits = {}
			for _, outfit in ipairs(value) do
				local restored = {
					name = tostring(outfit.name or "Outfit"),
					created = tonumber(outfit.created) or os.time(),
					headless = outfit.headless and true or false,
					korblox = outfit.korblox and true or false,
					worn = Config.unpackList(outfit.worn),
				}
				table.insert(State.outfits, restored)
			end
		end
		if key == "worn" and type(value) == "table" then State.worn = Config.unpackList(value) end
	end

	function Config.applyAssets(assets)
		if type(assets) ~= "table" then return end
		local function merge(list, ids)
			if type(ids) ~= "table" or #ids == 0 then return list end
			if #list > 0 then return list end
			local rebuilt = {}
			for _, id in ipairs(ids) do
				local numeric = tonumber(id)
				if numeric then table.insert(rebuilt, { id = math.floor(numeric), kind = "asset" }) end
			end
			return rebuilt
		end
		State.worn = merge(State.worn or {}, assets.worn)
		if State.playerSpoof then
			State.playerSpoof.outfit = merge(State.playerSpoof.outfit or {}, assets.spoof)
		end
		for index, outfit in ipairs(State.outfits or {}) do
			local extra = assets.outfits and assets.outfits[index]
			if extra then outfit.worn = merge(outfit.worn or {}, extra.ids) end
		end
	end

	function Config.loadPreset(name)
		local cfg, err = readPreset(name)
		if not cfg then
			cfg = (State.presets or {})[safeName(name)]
			if not cfg then return false, err or "not found" end
		end
		local applied, failed = applyPreset(cfg)
		State.memoryConfig = cfg
		State.presetName = safeName(name)
		return true, applied, failed
	end

	function Config.deletePreset(name)
		name = safeName(name)
		if State.presets then State.presets[name] = nil end
		local delfile = Exec.get("delfile")
		if delfile then
			pcall(delfile, presetPath(name))
			return true
		end
		return false, Exec.missing("delfile")
	end

	function Config.presetName()
		return State.presetName or ""
	end

	local pendingSave = false

	writeNow = function()
		pendingSave = false

		local payload = {
			version = 8,
			headless = State.headless and true or false,
			korblox = State.korblox and true or false,
			autoRestore = (State.autoRestore ~= false),
			hideKey = State.hideKey,
			spoofPersist = (State.spoofPersist ~= false),
			profileSpoofName = (State.profileSpoofName == true),
			profileSpoofUser = (State.profileSpoofUser == true),
			profileSpoofShot = (State.profileSpoofShot ~= false),
			changerEnabled = (State.changerEnabled ~= false),
			shaderOn = (State.shaderOn == true),
			shaderLevel = State.shaderLevel,
			activeTab = State.activeTab,
			windowOffset = State.windowOffset,
			uiScale = State.uiScale,
			playerSpoof = Config.packSpoof(State.playerSpoof),
			spoofLast = Config.packSpoof(State.spoofLast),
			worn = {},
			outfits = {},
		}
		for _, outfit in ipairs(State.outfits) do
			local copy = {
				name = outfit.name,
				created = outfit.created,
				headless = outfit.headless and true or false,
				korblox = outfit.korblox and true or false,
				worn = {},
			}
			for _, entry in ipairs(outfit.worn or {}) do
				table.insert(copy.worn, {
					id = entry.id,
					name = entry.name,
					kind = entry.kind,
					assetType = entry.assetType,
					itemType = entry.itemType,
					bundleId = entry.bundleId,
					headType = entry.headType,
				})
			end
			table.insert(payload.outfits, copy)
		end
		for _, entry in ipairs(State.worn) do
			table.insert(payload.worn, {
				id = entry.id,
				name = entry.name,
				kind = entry.kind,
				assetType = entry.assetType,
				itemType = entry.itemType,
				bundleId = entry.bundleId,
				headType = entry.headType,
			})
		end

		payload.assets = {
			worn = Config.assetIds(State.worn),
			spoof = State.playerSpoof and Config.assetIds(State.playerSpoof.outfit) or {},
			outfits = {},
		}
		for _, outfit in ipairs(State.outfits) do
			table.insert(payload.assets.outfits, {
				name = outfit.name,
				ids = Config.assetIds(outfit.worn),
			})
		end

		State.memoryConfig = payload

		local writefile = Exec.get("writefile")
		if not writefile then return true, "memory only" end
		ensureFolder()

		local okEncode, json = pcall(function() return prettyJson(payload) end)
		if not okEncode or type(json) ~= "string" then return false, "encode failed" end

		local okWrite = pcall(writefile, PATH, json)
		if not okWrite then return true, "memory only" end
		pcall(writefile, ASSET_PATH, assetReport())
		pcall(writefile, OUTFIT_PATH, prettyJson(Config.outfitPayload()))
		return true, #payload.worn
	end

	function Config.save()
		if suspended then return false, "busy" end
		if pendingSave then return true, "queued" end
		pendingSave = true
		task.spawn(function()
			task.wait(0.2)
			if suspended then
				pendingSave = false
				return
			end
			local ok, result = pcall(writeNow)
			pendingSave = false
			if not ok then warn("[Pixel] Config save failed: " .. tostring(result)) end
		end)
		return true, "queued"
	end

	function Config.flush()
		if pendingSave then
			pendingSave = false
			return writeNow()
		end
		return false, "nothing pending"
	end

	local function read()
		local readfile, isfile = Exec.get("readfile"), Exec.get("isfile")
		if not (readfile and isfile) then
			if type(State.memoryConfig) == "table" then return State.memoryConfig, "memory only" end
			return nil, Exec.missing(readfile and "isfile" or "readfile")
		end

		local okExists, exists = pcall(isfile, PATH)
		if not okExists or not exists then return nil, "no saved config" end

		local okRead, body = pcall(readfile, PATH)
		if not okRead or type(body) ~= "string" or body == "" then return nil, "unreadable file" end

		local okDecode, data = pcall(function() return HttpService:JSONDecode(body) end)
		if not okDecode or type(data) ~= "table" then return nil, "corrupt config" end
		return data
	end

	function Config.loadIntoState()
		local cfg, err = read()
		if not cfg then return false, err end
		State.configMemoryOnly = (err == "memory only")
		State.configVersion = tonumber(cfg.version) or 1

		State.hideKey = cfg.hideKey or State.hideKey
		if cfg.spoofPersist ~= nil then State.spoofPersist = (cfg.spoofPersist ~= false) end
		if cfg.profileSpoofName ~= nil then State.profileSpoofName = (cfg.profileSpoofName == true) end
		if cfg.profileSpoofUser ~= nil then State.profileSpoofUser = (cfg.profileSpoofUser == true) end
		if cfg.profileSpoofShot ~= nil then State.profileSpoofShot = (cfg.profileSpoofShot ~= false) end
		if cfg.changerEnabled ~= nil then State.changerEnabled = (cfg.changerEnabled ~= false) end
		-- on unless the user has explicitly turned them off
		if cfg.shaderOn ~= nil then State.shaderOn = (cfg.shaderOn == true) else State.shaderOn = true end
		if cfg.shaderLevel ~= nil then State.shaderLevel = math.floor(tonumber(cfg.shaderLevel) or 3) end
		State.activeTab = tonumber(cfg.activeTab) or State.activeTab
		if type(cfg.windowOffset) == "table" then
			State.windowOffset = { x = tonumber(cfg.windowOffset.x) or 0, y = tonumber(cfg.windowOffset.y) or 0 }
		end
		State.uiScale = tonumber(cfg.uiScale) or State.uiScale
		State.spoofLast = Config.unpackSpoof(cfg.spoofLast) or State.spoofLast
		State.playerSpoof = Config.unpackSpoof(cfg.playerSpoof) or State.playerSpoof

		State.autoRestore = (cfg.autoRestore ~= false)
		if not State.autoRestore then return false, "auto-restore off" end

		State.headless = cfg.headless and true or false
		State.korblox = cfg.korblox and true or false
		State.outfits = {}

		for _, outfit in ipairs(cfg.outfits or {}) do
			local restored = {
				name = tostring(outfit.name or "Outfit"),
				created = tonumber(outfit.created) or os.time(),
				headless = outfit.headless and true or false,
				korblox = outfit.korblox and true or false,
				worn = {},
			}
			for _, entry in ipairs(outfit.worn or {}) do
				local id = tonumber(entry.id)
				if id then
					table.insert(restored.worn, {
						id = id,
						name = entry.name,
						kind = entry.kind,
						assetType = entry.assetType,
						itemType = entry.itemType,
						bundleId = entry.bundleId,
						headType = entry.headType,
					})
				end
			end
			table.insert(State.outfits, restored)
		end

		State.worn = {}

		for _, entry in ipairs(cfg.worn or {}) do
			local id = tonumber(entry.id)
			if id then
				table.insert(State.worn, {
					id = id,
					name = entry.name,
					kind = entry.kind,
					assetType = entry.assetType,
					itemType = entry.itemType,
					bundleId = entry.bundleId,
					headType = entry.headType,
				})
			end
		end

		State.autoload = Config.autoloadName()
		if State.autoload ~= "" and State.autoload ~= State.presetName then
			local okPreset = Config.loadPreset(State.autoload)
			if okPreset then State.presetName = State.autoload end
		end

		local fromFile = Config.readOutfits()
		if type(fromFile) == "table" and #fromFile > 0 then
			State.outfits = fromFile
		end
		return true, #State.worn
	end

	function Config.delete()
		State.memoryConfig = nil
		local delfile = Exec.get("delfile")
		if not delfile then return true end
		return (pcall(delfile, PATH))
	end

	Config.path = PATH
	Config.assetPath = ASSET_PATH
	Config.outfitPath = OUTFIT_PATH
	Config.presetFolder = PRESET_FOLDER
	Config.availability = Exec.availability
	Config.missing = Exec.missing
	Config.autoloadPath = AUTOLOAD_PATH
end

-- ==========================================================================
-- 8. AVATAR ENGINE - wearing, unwearing, heads, and the exact spoofer
-- ==========================================================================
Avatar = {}

do
	local cache = State.assetCache

	local rigListener

	local headBackup
	local headSwapPart, headSwapBackup
	local korbloxBuilt, legBackup = {}, {}
	local korbloxMode

	local wornInst, wornViaDesc, clothingBack = {}, {}, {}
	local descBaseline
	local animController
	local templateCache = {}

	local KORBLOX_MESH = "rbxassetid://101851696"
	local KORBLOX_TEXTURE = "rbxassetid://101851254"
	local KORBLOX_DISPLAY_ID = 139607718

	local CLOTHING_PROP = {
		Shirt = "ShirtTemplate",
		Pants = "PantsTemplate",
		ShirtGraphic = "Graphic",
		Decal = "Texture",
	}
	local CLOTHING_KEY = { shirt = "Shirt", pants = "Pants", ["t-shirt"] = "ShirtGraphic", face = "Face" }
	local CLASSIC_BY_TYPE = { [11] = "Shirt", [12] = "Pants", [2] = "ShirtGraphic", [18] = "Decal" }
	local KIND_TO_ASSET_TYPE = { shirt = 11, pants = 12, ["t-shirt"] = 2, face = 18, head = 17 }

	local ATTACH_FALLBACKS = {
		"HairAttachment", "HatAttachment", "FaceFrontAttachment", "FaceCenterAttachment",
		"NeckAttachment", "BodyFrontAttachment", "BodyBackAttachment",
		"LeftCollarAttachment", "RightCollarAttachment",
		"WaistCenterAttachment", "WaistFrontAttachment", "WaistBackAttachment",
	}


	local function getCharacter()
		local character = LocalPlayer and LocalPlayer.Character
		if not character or not character.Parent then return nil end
		return character
	end

	local function getHumanoid(character)
		return character and character:FindFirstChildOfClass("Humanoid")
	end

	local function wornIndexOf(id)
		for index, entry in ipairs(State.worn) do
			if entry.id == id then return index end
		end
		return nil
	end

	local function cachePut(bucket, key, value)
		local target = cache[bucket]
		if not target then
			target = {}
			cache[bucket] = target
		end
		if target[key] == nil then
			local count = 0
			for _ in pairs(target) do count = count + 1 end
			if count >= 80 then return end
		end
		target[key] = value
	end

	function Avatar.getRigType(character)
		character = character or getCharacter()
		if not character then return nil end

		local humanoid = getHumanoid(character)
		if humanoid then
			local ok, rig = pcall(function() return humanoid.RigType end)
			if ok then
				if rig == Enum.HumanoidRigType.R15 then return "R15" end
				if rig == Enum.HumanoidRigType.R6 then return "R6" end
			end
		end

		if character:FindFirstChild("RightUpperLeg") or character:FindFirstChild("UpperTorso") then
			return "R15"
		elseif character:FindFirstChild("Right Leg") or character:FindFirstChild("Torso") then
			return "R6"
		end
		return nil
	end


	local HEAD_BIND = "IceAvatarHeadGuardV2"
	local headBound = false
	local headCache = {
		head = nil, headDecals = {}, faceParts = {},
		swapReal = nil, swapRealDecals = {}, swap = nil,
	}

	local function rebuildHeadCache()
		local character = getCharacter()
		local head = character and character:FindFirstChild("Head")

		headCache.head = head
		headCache.headDecals = {}
		headCache.faceParts = {}
		headCache.swapReal = headSwapBackup and headSwapBackup.part or nil
		headCache.swapRealDecals = {}
		headCache.swap = headSwapPart

		if head then
			for _, child in ipairs(head:GetChildren()) do
				if child:IsA("Decal") or child:IsA("Texture") then
					table.insert(headCache.headDecals, child)
				end
			end
		end

		if headCache.swapReal then
			for _, child in ipairs(headCache.swapReal:GetChildren()) do
				if child:IsA("Decal") or child:IsA("Texture") then
					table.insert(headCache.swapRealDecals, child)
				end
			end
		end

		if State.headless and character then
			for _, accessory in ipairs(character:GetChildren()) do
				if accessory:IsA("Accessory") then
					local handle = accessory:FindFirstChild("Handle")
					if handle and (handle:FindFirstChild("FaceFrontAttachment")
						or handle:FindFirstChild("FaceCenterAttachment")) then
						table.insert(headCache.faceParts, handle)
						for _, child in ipairs(handle:GetDescendants()) do
							if child:IsA("Decal") or child:IsA("Texture") then
								table.insert(headCache.faceParts, child)
							end
						end
					end
				end
			end
		end
	end

	local function headRenderStep()
		if State.headless then
			local head = headCache.head
			if head and head.Parent then
				head.Transparency = 1
				head.LocalTransparencyModifier = 1
			end
			for _, decal in ipairs(headCache.headDecals) do
				if decal.Parent then decal.Transparency = 1 end
			end
			for _, part in ipairs(headCache.faceParts) do
				if part.Parent then part.Transparency = 1 end
			end
		end

		local real = headCache.swapReal
		if real and real.Parent then
			real.Transparency = 1
			real.LocalTransparencyModifier = 1
			for _, decal in ipairs(headCache.swapRealDecals) do
				if decal.Parent then decal.Transparency = 1 end
			end
		end

		local swap = headCache.swap
		if swap and swap.Parent then
			local firstPerson = LocalPlayer.CameraMode == Enum.CameraMode.LockFirstPerson
			local camera = workspace.CurrentCamera
			if not firstPerson and camera and real and real.Parent then
				firstPerson = (camera.CFrame.Position - real.Position).Magnitude < 1.25
			end
			swap.Transparency = State.headless and 1 or 0
			swap.LocalTransparencyModifier = (State.headless or firstPerson) and 1 or 0
		end
	end

	local function updateHeadBinding()
		local needed = (State.headless or headSwapPart ~= nil) and true or false
		if needed and not headBound then
			headBound = true
			pcall(function()
				RunService:BindToRenderStep(HEAD_BIND, Enum.RenderPriority.Camera.Value + 1, headRenderStep)
			end)
		elseif not needed and headBound then
			headBound = false
			pcall(function() RunService:UnbindFromRenderStep(HEAD_BIND) end)
		end
	end

	function Avatar.applyHeadless()
		local character = getCharacter()
		local head = character and character:FindFirstChild("Head")
		if not head then return end

		Avatar.revertHeadless(true)

		headBackup = {
			part = head,
			transparency = head.Transparency,
			localTransparencyModifier = head.LocalTransparencyModifier,
			decals = {},
		}
		head.Transparency = 1
		head.LocalTransparencyModifier = 1

		for _, child in ipairs(head:GetChildren()) do
			if child:IsA("Decal") or child:IsA("Texture") then
				table.insert(headBackup.decals, { inst = child, transparency = child.Transparency })
				child.Transparency = 1
			end
		end

		for _, accessory in ipairs(character:GetChildren()) do
			if accessory:IsA("Accessory") then
				local handle = accessory:FindFirstChild("Handle")
				if handle and (handle:FindFirstChild("FaceFrontAttachment")
					or handle:FindFirstChild("FaceCenterAttachment")) then
					table.insert(headBackup.decals, { inst = handle, transparency = handle.Transparency })
					handle.Transparency = 1
					for _, child in ipairs(handle:GetDescendants()) do
						if child:IsA("Decal") or child:IsA("Texture") then
							table.insert(headBackup.decals, { inst = child, transparency = child.Transparency })
							child.Transparency = 1
						end
					end
				end
			end
		end

		if headSwapPart and headSwapPart.Parent then
			table.insert(headBackup.decals, {
				inst = headSwapPart,
				transparency = headSwapPart.Transparency,
				localTransparencyModifier = headSwapPart.LocalTransparencyModifier,
			})
			headSwapPart.Transparency = 1
			headSwapPart.LocalTransparencyModifier = 1
		end

		rebuildHeadCache()
		updateHeadBinding()
		end

	function Avatar.revertHeadless()
		local backup = headBackup
		headBackup = nil
		if not backup then
			updateHeadBinding()
			return
		end

		if backup.part and backup.part.Parent then
			backup.part.Transparency = backup.transparency
			backup.part.LocalTransparencyModifier = backup.localTransparencyModifier or 0
		end
		for _, entry in ipairs(backup.decals) do
			if entry.inst and entry.inst.Parent then
				entry.inst.Transparency = entry.transparency
				if entry.localTransparencyModifier ~= nil then
					entry.inst.LocalTransparencyModifier = entry.localTransparencyModifier
				end
			end
		end

		rebuildHeadCache()
		updateHeadBinding()
		end

	local function clearKorbloxBuilt()
		for _, entry in ipairs(korbloxBuilt) do
			if typeof(entry) == "Instance" then
				Util.destroy(entry)
			elseif type(entry) == "table" and entry.restore then
				pcall(function() entry.restore.Parent = entry.to end)
			end
		end
		korbloxBuilt = {}
		end

	local function restoreLegTransparency()
		for _, entry in ipairs(legBackup) do
			if entry.part and entry.part.Parent then
				entry.part.Transparency = entry.transparency
				entry.part.LocalTransparencyModifier = entry.localTransparencyModifier or 0
			end
		end
		legBackup = {}
		end

	local function cleanupStrayKorblox(character)
		character = character or getCharacter()
		if not character then return 0 end

		local removed = 0
		for _, descendant in ipairs(character:GetDescendants()) do
			local ours = descendant.Name == "KorbloxRightLeg" or descendant.Name == "KorbloxWeld"
			if not ours then
				local ok, tagged = pcall(function() return descendant:GetAttribute("IceKorblox") end)
				ours = ok and tagged
			end
			if ours and (descendant:IsA("BasePart") or descendant:IsA("CharacterMesh")
				or descendant:IsA("SpecialMesh") or descendant:IsA("Weld")) then
				Util.destroy(descendant)
				removed = removed + 1
			end
		end
		return removed
		end

	local function applyKorbloxStandin(character, rig)
		local parts, anchorPart, totalY, width

		if rig == "R15" then
			local upper = character:FindFirstChild("RightUpperLeg")
			local lower = character:FindFirstChild("RightLowerLeg")
			local foot = character:FindFirstChild("RightFoot")
			if not (upper and lower and foot) then return false end
			parts = { upper, lower, foot }
			anchorPart = upper
			totalY = upper.Size.Y + lower.Size.Y + foot.Size.Y
			width = upper.Size.X
		else
			local leg = character:FindFirstChild("Right Leg")
			if not leg then return false end
			parts = { leg }
			anchorPart = leg
			totalY = leg.Size.Y
			width = leg.Size.X
		end

		local fake = Instance.new("Part")
		fake.Name = "KorbloxRightLeg"
		fake.Size = Vector3.new(1, 2, 1)
		fake.CanCollide = false
		fake.CanQuery = false
		fake.CanTouch = false
		fake.Massless = true

		local yScale = totalY / 2
		local xzScale = width * (1 + (yScale - 1) * 0.5)

		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.FileMesh
		mesh.MeshId = KORBLOX_MESH
		mesh.TextureId = KORBLOX_TEXTURE
		mesh.Scale = Vector3.new(xzScale, yScale, xzScale)
		mesh.Parent = fake

		fake.Parent = character
		pcall(function() fake:SetAttribute("IceKorblox", true) end)

		local weld = Instance.new("Weld")
		weld.Name = "KorbloxWeld"
		weld.Part0 = anchorPart
		weld.Part1 = fake
		weld.C0 = CFrame.new(0, anchorPart.Size.Y / 2 - totalY / 2, 0)
		weld.Parent = fake

		local loaded = true
		pcall(function()
			ContentProvider:PreloadAsync({ mesh }, function(_, status)
				if status ~= nil and status ~= Enum.AssetFetchStatus.Success then
					loaded = false
				end
			end)
		end)

		if not loaded then
			Util.destroy(fake)
			warn("[Pixel] Korblox mesh failed to load - real leg left visible.")
			return false
		end

		for _, part in ipairs(parts) do
			table.insert(legBackup, {
				part = part,
				transparency = part.Transparency,
				localTransparencyModifier = part.LocalTransparencyModifier,
			})
			part.Transparency = 1
			part.LocalTransparencyModifier = 1
		end

		table.insert(korbloxBuilt, fake)
		korbloxMode = "STANDIN"
		return true
		end

	function Avatar.applyKorblox()
		local character = getCharacter()
		if not character then return end

		Avatar.revertKorblox()
		cleanupStrayKorblox(character)

		local rig = Avatar.getRigType(character)
		if not rig then return end
		if not applyKorbloxStandin(character, rig) then return end
		return korbloxMode
	end

	function Avatar.revertKorblox()
		clearKorbloxBuilt()
		cleanupStrayKorblox()
		restoreLegTransparency()
		korbloxMode = nil
	end

	function Avatar.cleanupStrayKorblox(character)
		return cleanupStrayKorblox(character)
	end


	local function loadAssetObjects(id)
		local objects
		for _, uri in ipairs({
			"rbxassetid://" .. id,
			"http://www.roblox.com/asset/?id=" .. id,
			"https://www.roblox.com/asset/?id=" .. id,
		}) do
			local ok, loaded = pcall(function() return game:GetObjects(uri) end)
			if ok and type(loaded) == "table" and #loaded > 0 then
				objects = loaded
				break
			end
		end

		if not objects then
			pcall(function()
				local model = InsertService:LoadAsset(id)
				if model then objects = model:GetChildren() end
			end)
		end
		if type(objects) ~= "table" then return nil end
		return objects
	end

	local function destroyObjects(objects)
		if objects then
			for _, object in ipairs(objects) do Util.destroy(object) end
		end
	end

	local function findCharAttachment(character, name)
		for _, part in ipairs(character:GetChildren()) do
			if part:IsA("BasePart") then
				local attachment = part:FindFirstChild(name)
				if attachment and attachment:IsA("Attachment") then return attachment end
			end
		end
		return nil
	end

	local function hasLiveWeld(handle)
		for _, child in ipairs(handle:GetChildren()) do
			if (child:IsA("Weld") or child:IsA("Motor6D")) and child.Part0 and child.Part1 then
				return true
			end
		end
		return false
		end

	local function attachAccessory(character, humanoid, accessory)
		local handle = accessory:FindFirstChild("Handle") or accessory:FindFirstChildWhichIsA("BasePart")
		if not handle then return false, "no Handle in asset" end

		local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("Head")
		if root then pcall(function() handle.CFrame = root.CFrame end) end

		accessory.Parent = nil
		pcall(function() humanoid:AddAccessory(accessory) end)
		if accessory.Parent ~= character then
			local ok = pcall(function() accessory.Parent = character end)
			if not ok then return false, "could not parent accessory" end
		end

		handle.Anchored = false
		handle.CanCollide = false
		handle.Massless = true
		handle.AssemblyLinearVelocity = Vector3.zero
		handle.AssemblyAngularVelocity = Vector3.zero

		if hasLiveWeld(handle) then return true, "engine weld" end

		local handleAttachment
		for _, child in ipairs(handle:GetChildren()) do
			if child:IsA("Attachment") then
				handleAttachment = child
				break
			end
		end

		local charAttachment = handleAttachment and findCharAttachment(character, handleAttachment.Name) or nil
		if not charAttachment then
			for _, name in ipairs(ATTACH_FALLBACKS) do
				charAttachment = findCharAttachment(character, name)
				if charAttachment then break end
			end
		end

		local weld = Instance.new("Weld")
		weld.Name = "PanelAccessoryWeld"
		weld.Part1 = handle

		if charAttachment and charAttachment.Parent then
			weld.Part0 = charAttachment.Parent
			weld.C0 = charAttachment.CFrame
			weld.C1 = handleAttachment and handleAttachment.CFrame or CFrame.new()
		else
			local head = character:FindFirstChild("Head") or root
			if not head then return false, "no attachment point" end
			weld.Part0 = head
			local ok = pcall(function()
				weld.C0 = CFrame.fromMatrix(accessory.AttachmentPos, accessory.AttachmentRight,
					accessory.AttachmentUp, -accessory.AttachmentForward)
			end)
			if not ok then weld.C0 = CFrame.new(0, 0.5, 0) end
		end

		weld.Parent = handle
		return true, charAttachment and ("welded to " .. charAttachment.Name) or "legacy weld"
	end

	local function rebuildDescription()
		local character = getCharacter()
		local humanoid = getHumanoid(character)
		if not humanoid then return false end

		local ok, description = pcall(function() return humanoid:GetAppliedDescription() end)
		if not ok or not description then return false end

		if not descBaseline then
			descBaseline = {}
			for _, field in ipairs({ "HairAccessory", "HatAccessory" }) do
				local okField, value = pcall(function() return description[field] end)
				descBaseline[field] = (okField and value) or ""
			end
		end

		local buckets = { HairAccessory = {}, HatAccessory = {} }
		for id, kind in pairs(wornViaDesc) do
			local field = (kind == "hair") and "HairAccessory" or "HatAccessory"
			table.insert(buckets[field], tostring(id))
		end

		for field, ids in pairs(buckets) do
			local all = {}
			if descBaseline[field] ~= "" then table.insert(all, descBaseline[field]) end
			for _, value in ipairs(ids) do table.insert(all, value) end
			description[field] = table.concat(all, ",")
		end

		return (pcall(function() humanoid:ApplyDescription(description) end))
		end

	local function templateFrom(source, className, id)
		local prop = CLOTHING_PROP[className]
		if source and prop then
			local ok, value = pcall(function() return source[prop] end)
			if ok and type(value) == "string" and value ~= "" then
				return value, true
			end
		end

		if templateCache[id] then return templateCache[id], true end

		local ok, viaHttp = pcall(Http.resolveTemplate, id)
		if ok and viaHttp then
			templateCache[id] = viaHttp
			return viaHttp, true
		end

		return "rbxassetid://" .. id, false
		end

	local function applyClothing(character, source, id)
		local className = source.ClassName
		local prop = CLOTHING_PROP[className]
		if not prop then return false end

		local template, resolved = templateFrom(source, className, id)

		if className == "Shirt" or className == "Pants" then
			local existing = character:FindFirstChildOfClass(className)
			if existing then
				if not clothingBack[className] then
					clothingBack[className] = { inst = existing, template = existing[prop], created = false }
				end
				existing[prop] = template
			else
				local fresh = Instance.new(className)
				fresh[prop] = template
				fresh.Parent = character
				clothingBack[className] = { inst = fresh, template = "", created = true }
			end
			return true, className:lower(), resolved
		end

		if className == "ShirtGraphic" then
			local existing = character:FindFirstChildOfClass("ShirtGraphic")
			if existing then
				if not clothingBack.ShirtGraphic then
					clothingBack.ShirtGraphic = { inst = existing, template = existing.Graphic, created = false }
				end
				existing.Graphic = template
			else
				local fresh = Instance.new("ShirtGraphic")
				fresh.Graphic = template
				fresh.Parent = character
				clothingBack.ShirtGraphic = { inst = fresh, template = "", created = true }
			end
			return true, "t-shirt", resolved
		end

		if className == "Decal" then
			local head = character:FindFirstChild("Head")
			if not head then return false end
			local face = head:FindFirstChildOfClass("Decal")
			if face then
				if not clothingBack.Face then
					clothingBack.Face = { inst = face, template = face.Texture, created = false }
				end
				face.Texture = template
			else
				local fresh = Instance.new("Decal")
				fresh.Name = "face"
				fresh.Face = Enum.NormalId.Front
				fresh.Texture = template
				fresh.Parent = head
				clothingBack.Face = { inst = fresh, template = "", created = true }
			end
			return true, "face", resolved
		end

		return false
		end

	local function revertClothing(kindKey)
		local backup = clothingBack[kindKey]
		if not backup then return end
		clothingBack[kindKey] = nil

		if backup.created then
			Util.destroy(backup.inst)
			return
		end
		if backup.inst and backup.inst.Parent then
			local prop = (kindKey == "Face") and "Texture" or CLOTHING_PROP[kindKey]
			if prop then backup.inst[prop] = backup.template end
		end
		end

	local function rememberHeadTransparency(inst)
		if not inst then return end
		local oldT = inst:GetAttribute("IceHeadOriginalTransparency")
		if oldT == nil then inst:SetAttribute("IceHeadOriginalTransparency", inst.Transparency) end
		local oldL = inst:GetAttribute("IceHeadOriginalLTM")
		if oldL == nil then inst:SetAttribute("IceHeadOriginalLTM", inst.LocalTransparencyModifier) end
		end

	local function restoreHeadTransparency(inst)
		if not inst then return end
		local oldT = inst:GetAttribute("IceHeadOriginalTransparency")
		if type(oldT) == "number" then inst.Transparency = oldT end
		local oldL = inst:GetAttribute("IceHeadOriginalLTM")
		if type(oldL) == "number" then inst.LocalTransparencyModifier = oldL end
		inst:SetAttribute("IceHeadOriginalTransparency", nil)
		inst:SetAttribute("IceHeadOriginalLTM", nil)
		end

	local function hideHeadForSwap(head)
		rememberHeadTransparency(head)
		head.Transparency = 1
		head.LocalTransparencyModifier = 1
		for _, child in ipairs(head:GetChildren()) do
			if child:IsA("Decal") or child:IsA("Texture") then
				rememberHeadTransparency(child)
				child.Transparency = 1
			end
		end
		end

	local function restoreHeadForSwap(head)
		if not head then return end
		restoreHeadTransparency(head)
		for _, child in ipairs(head:GetChildren()) do
			if child:IsA("Decal") or child:IsA("Texture") then
				restoreHeadTransparency(child)
			end
		end
		end

	local function cleanupStrayHeadSwap(character)
		character = character or getCharacter()
		if not character then return 0 end

		local removed = 0
		for _, descendant in ipairs(character:GetDescendants()) do
			local tagged = false
			local ok, value = pcall(function() return descendant:GetAttribute("IceHeadSwap") end)
			if ok and value then tagged = true end
			if (descendant.Name == "IceHeadSwap" or tagged)
				and (descendant:IsA("BasePart") or descendant:IsA("Weld") or descendant:IsA("Model")) then
				Util.destroy(descendant)
				removed = removed + 1
			end
		end

		local head = character:FindFirstChild("Head")
		if head then restoreHeadForSwap(head) end
		return removed
		end

	local function findHeadSource(objects)
		if type(objects) ~= "table" then return nil end

		for _, root in ipairs(objects) do
			if root:IsA("BasePart") and root.Name == "Head" then return root end
			local named = root:FindFirstChild("Head", true)
			if named and named:IsA("BasePart") then return named end
		end
		for _, root in ipairs(objects) do
			if root:IsA("BasePart") then return root end
			local part = root:FindFirstChildWhichIsA("BasePart", true)
			if part then return part end
		end
		for _, root in ipairs(objects) do
			if root:IsA("SpecialMesh") then return root end
			local mesh = root:FindFirstChildWhichIsA("SpecialMesh", true)
			if mesh then return mesh end
		end
		return nil
		end

	local function destroyHeadSwapClone()
		if headSwapPart then
			Util.destroy(headSwapPart)
			headSwapPart = nil
		end
		if headSwapBackup and headSwapBackup.part then
			local real = headSwapBackup.part
			if real.Parent then
				real.Transparency = headSwapBackup.transparency or 0
				real.LocalTransparencyModifier = headSwapBackup.localTransparencyModifier or 0
				for _, entry in ipairs(headSwapBackup.decals or {}) do
					if entry.inst and entry.inst.Parent then
						entry.inst.Transparency = entry.transparency or 0
						entry.inst.LocalTransparencyModifier = entry.localTransparencyModifier or 0
					end
				end
			end
			headSwapBackup = nil
		end
		rebuildHeadCache()
		end

	local function revertHeadSwap()
		local hadSwap = headSwapPart ~= nil or headSwapBackup ~= nil
		destroyHeadSwapClone()

		local backup = headSwapBackup
		headSwapBackup = nil
		if backup and backup.part and backup.part.Parent then
			backup.part.Transparency = backup.transparency or 0
			backup.part.LocalTransparencyModifier = backup.localTransparencyModifier or 0
			for _, entry in ipairs(backup.decals or {}) do
				if entry.inst and entry.inst.Parent then
					entry.inst.Transparency = entry.transparency or 0
					entry.inst.LocalTransparencyModifier = entry.localTransparencyModifier or 0
				end
			end
			restoreHeadForSwap(backup.part)
		end

		rebuildHeadCache()
		updateHeadBinding()
		return hadSwap
		end

	local function applyHeadAsset(headId, bundleId, headType)
		local character = getCharacter()
		local realHead = character and character:FindFirstChild("Head")
		if not realHead then return false, "no character head" end

		local numericId = tonumber(headId)
		if not numericId then return false, "invalid head id" end

		if headBackup then Avatar.revertHeadless(true) end
		revertHeadSwap()
		cleanupStrayHeadSwap(character)

		local numericBundleId = tonumber(bundleId)
		local source, objects, temporarySource

		local cached = cache.head[numericId]
		if not cached and numericBundleId then cached = cache.head[numericBundleId] end
		if cached then
			source = cached:Clone()
			temporarySource = true
		else
			local candidates = { numericId }
			if numericBundleId and numericBundleId ~= numericId then
				table.insert(candidates, numericBundleId)
			end
			for _, candidateId in ipairs(candidates) do
				objects = loadAssetObjects(candidateId)
				source = findHeadSource(objects)
				if source then
					local okClone, template = pcall(function() return source:Clone() end)
					if okClone and template then cachePut("head", candidateId, template) end
					break
				end
				destroyObjects(objects)
				objects = nil
			end
		end

		if not source then return false, "head asset could not be loaded locally" end

		local okClone, fake = pcall(function()
			if source:IsA("BasePart") then return source:Clone() end
			if source:IsA("SpecialMesh") then
				local part = Instance.new("Part")
				local mesh = source:Clone()
				mesh.Parent = part
				return part
			end
			return nil
		end)
		if not okClone or not fake or not fake:IsA("BasePart") then
			destroyObjects(objects)
			if temporarySource then Util.destroy(source) end
			return false, "head asset has no renderable part"
		end

		local isClassicHead = (headType == "default")

		headSwapBackup = {
			part = realHead,
			transparency = realHead.Transparency,
			localTransparencyModifier = realHead.LocalTransparencyModifier,
			decals = {},
		}
		for _, child in ipairs(realHead:GetChildren()) do
			if child:IsA("Decal") or child:IsA("Texture") then
				table.insert(headSwapBackup.decals, {
					inst = child,
					transparency = child.Transparency,
					localTransparencyModifier = child.LocalTransparencyModifier,
				})
			end
		end

		if isClassicHead and not fake:FindFirstChildWhichIsA("Decal") then
			for _, child in ipairs(realHead:GetChildren()) do
				if child:IsA("Decal") then
					local okFace, faceClone = pcall(function() return child:Clone() end)
					if okFace and faceClone then
						faceClone.Name = "face"
						faceClone.Transparency = 0
						faceClone.Parent = fake
						break
					end
				end
			end
		end

		hideHeadForSwap(realHead)
		fake.Name = "IceHeadSwap"
		pcall(function() fake:SetAttribute("IceHeadSwap", true) end)
		fake.Anchored = false
		fake.CanCollide = false
		fake.CanQuery = false
		fake.CanTouch = false
		fake.Massless = true

		if isClassicHead then
			local bodyColors = character:FindFirstChildOfClass("BodyColors")
			local skinColor = bodyColors and bodyColors.HeadColor3 or realHead.Color
			fake.Color = skinColor
			fake.Material = realHead.Material
			fake.Reflectance = realHead.Reflectance
		elseif source:IsA("SpecialMesh") then
			fake.Color = Color3.fromRGB(255, 255, 255)
			fake.Material = Enum.Material.Plastic
			local dynamicMesh = fake:FindFirstChildWhichIsA("SpecialMesh")
			if dynamicMesh then dynamicMesh.VertexColor = Vector3.new(1, 1, 1) end
		end

		fake.Transparency = 0
		fake.LocalTransparencyModifier = 0

		local sourceSize
		if source:IsA("BasePart") then
			sourceSize = source.Size
		elseif source.Parent and source.Parent:IsA("BasePart") then
			sourceSize = source.Parent.Size
		end
		if sourceSize and sourceSize.Y > 0 then
			fake.Size = sourceSize * (realHead.Size.Y / sourceSize.Y)
		else
			fake.Size = realHead.Size
		end

		fake.CFrame = realHead.CFrame
		fake.Parent = character

		local weld = Instance.new("Weld")
		weld.Name = "IceHeadSwapWeld"
		weld.Part0 = realHead
		weld.Part1 = fake
		weld.C0 = CFrame.new()
		weld.C1 = CFrame.new()
		pcall(function() weld:SetAttribute("IceHeadSwap", true) end)
		weld.Parent = fake
		headSwapPart = fake

		pcall(function() ContentProvider:PreloadAsync({ fake }) end)
		hideHeadForSwap(realHead)

		destroyObjects(objects)
		if temporarySource then Util.destroy(source) end

		rebuildHeadCache()
		updateHeadBinding()

		if State.headless then
			task.wait(0.1)
			pcall(Avatar.applyHeadless)
		end
		return true
		end

	function Avatar.wearHead(headId, name, headType, bundleId)
		headId = tonumber(headId)
		if not headId then return false, "invalid head id" end
		if wornIndexOf(headId) then return false, "already worn" end

		for index = #State.worn, 1, -1 do
			if State.worn[index].kind == "head" then table.remove(State.worn, index) end
		end

		local ok, err = applyHeadAsset(headId, bundleId, headType)
		if not ok then return false, err end

		local how = (headType == "default") and "default head" or "dynamic head"
		table.insert(State.worn, {
			id = headId,
			name = name or ((headType == "default") and "Default head" or "Dynamic head"),
			kind = "head",
			assetType = (headType == "default") and 17 or 79,
			itemType = "Asset",
			bundleId = tonumber(bundleId),
			how = how,
			headType = headType,
		})
		Config.save()
		return true, how
		end

	local function revertHeadAsset()
		if headBackup then Avatar.revertHeadless(true) end
		local hadSwap = revertHeadSwap()
		cleanupStrayHeadSwap()
		if State.headless then
			task.wait(0.1)
			pcall(Avatar.applyHeadless)
		end
		return hadSwap
		end

	local function animationUrl(assetId)
		local text = tostring(assetId)
		if string.find(text, "rbxassetid://", 1, true) then return text end
		return "rbxassetid://" .. text
		end

	local function animationFolderForState(humanoid, stateOverride)
		local state = stateOverride or humanoid:GetState()
		if state == Enum.HumanoidStateType.Jumping then return "jump" end
		if state == Enum.HumanoidStateType.Freefall then return "fall" end
		if state == Enum.HumanoidStateType.Climbing then return "climb" end
		if state == Enum.HumanoidStateType.Swimming then return "swim" end
		if state == Enum.HumanoidStateType.Running or state == Enum.HumanoidStateType.RunningNoPhysics then
			if humanoid.MoveDirection.Magnitude > 0.05 then return "walk" end
		end
		return "idle"
		end

	local function stopAnimationController()
		local controller = animController or State.animationController
		if not controller then return end
		animController = nil
		State.animationController = nil

		for _, connection in ipairs(controller.connections or {}) do Util.disconnect(connection) end
		for _, track in pairs(controller.tracks or {}) do
			pcall(function() track:Stop(0.08) end)
			Util.destroy(track)
		end
		for _, animation in pairs(controller.animations or {}) do Util.destroy(animation) end
		if controller.animate and controller.animate.Parent then
			controller.animate.Disabled = controller.animateWasDisabled
		end
		end

	local function controllerPlay(controller, slot)
		if animController ~= controller then return end
		local track = controller.tracks[slot] or controller.tracks.idle
		if not track then
			for _, candidate in pairs(controller.tracks) do
				track = candidate
				break
			end
		end
		if not track or controller.current == track then return end

		if controller.current then pcall(function() controller.current:Stop(0.08) end) end
		controller.current = track
		pcall(function() track:Play(0.08, 1, 1) end)
		end

	local function controllerPlayForState(controller, stateOverride)
		local humanoid = controller.hum
		if not humanoid or not humanoid.Parent then return end

		local slot = animationFolderForState(humanoid, stateOverride)
		if slot == "idle" or slot == "walk" or slot == "run" then
			if controller.ownsLocomotion then
				if slot == "walk" and humanoid.MoveDirection.Magnitude > 0.05
					and humanoid.WalkSpeed >= 18 and controller.tracks.run then
					slot = "run"
				end
				controllerPlay(controller, slot)
			end
			return
		end
		controllerPlay(controller, slot)
		end

	-- The engine's Animate script runs on Core; a bundle's jump/fall/climb/swim
	-- tracks need the matching priority or the rig keeps playing the stock ones
	-- and the character looks stuck or glitched mid state.
	local SLOT_PRIORITY = {
		idle = Enum.AnimationPriority.Core,
		walk = Enum.AnimationPriority.Core,
		run = Enum.AnimationPriority.Core,
		jump = Enum.AnimationPriority.Action,
		fall = Enum.AnimationPriority.Action,
		climb = Enum.AnimationPriority.Action,
		swim = Enum.AnimationPriority.Action,
	}

	local SLOT_LOOPED = {
		idle = true, walk = true, run = true, fall = true, climb = true, swim = true,
	}

	local function loadControllerTrack(animator, slot, assetId)
		if not assetId or tostring(assetId) == "" then return nil, nil end

		local animation = Instance.new("Animation")
		animation.Name = "IceAnimation_" .. slot
		animation.AnimationId = animationUrl(assetId)

		local ok, track = pcall(function() return animator:LoadAnimation(animation) end)
		if not ok or not track then
			Util.destroy(animation)
			return nil, nil
		end

		track.Looped = SLOT_LOOPED[slot] == true
		track.Priority = SLOT_PRIORITY[slot] or Enum.AnimationPriority.Core
		return track, animation
		end

	local function applyAnimationSlots(character, slots)
		local animate = character:FindFirstChild("Animate")
		local humanoid = getHumanoid(character)
		if not animate then return false, "no Animate script" end
		if not humanoid then return false, "no Humanoid" end

		stopAnimationController()

		local animator = humanoid:FindFirstChildOfClass("Animator")
		if not animator then
			local ok, created = pcall(function()
				local newAnimator = Instance.new("Animator")
				newAnimator.Parent = humanoid
				return newAnimator
			end)
			if ok then animator = created end
		end
		if not animator then return false, "no Animator" end

		local tracks, animations = {}, {}
		local packageSlots = 0

		for _, slot in ipairs({ "idle", "walk", "run", "jump", "fall", "climb", "swim" }) do
			local assetId = slots[slot]
			if assetId then packageSlots = packageSlots + 1 end
			if not assetId then
				local folder = animate:FindFirstChild(slot)
				local original = folder and folder:FindFirstChildWhichIsA("Animation")
				if original then assetId = original.AnimationId end
			end

			local track, animation = loadControllerTrack(animator, slot, assetId)
			if track then
				tracks[slot] = track
				animations[slot] = animation
			end
		end

		if packageSlots == 0 then
			for _, track in pairs(tracks) do Util.destroy(track) end
			for _, animation in pairs(animations) do Util.destroy(animation) end
			return false, "bundle has no usable animations"
		end
		local usable = 0
		for _ in pairs(tracks) do usable = usable + 1 end
		if usable == 0 then
			for _, track in pairs(tracks) do Util.destroy(track) end
			for _, animation in pairs(animations) do Util.destroy(animation) end
			return false, "no animations could be loaded"
		end

		for _, track in ipairs(humanoid:GetPlayingAnimationTracks()) do
			local priority = nil
			local okPriority, read = pcall(function() return track.Priority end)
			if okPriority then priority = read end
			local name = tostring(track.Name or "")
			local ours = priority == Enum.AnimationPriority.Core
				or name == "idle" or name == "walk" or name == "run"
				or name == "jump" or name == "fall" or name == "climb" or name == "swim"
			if ours then pcall(function() track:Stop(0.08) end) end
		end

		local OWNS_LOCOMOTION = tracks.idle ~= nil and tracks.walk ~= nil
		local controller = {
			char = character,
			hum = humanoid,
			animate = animate,
			animateWasDisabled = animate.Disabled,
			tracks = tracks,
			animations = animations,
			connections = {},
			current = nil,
		}
		controller.ownsLocomotion = not OWNS_LOCOMOTION
		animController = controller
		State.animationController = controller
		pcall(function() animate.Disabled = false end)

		-- The stock Animate script already owns idle/walk/run. Stepping on it here
		-- is what made the rig fight itself, so the controller stays out of them
		-- unless the bundle shipped no locomotion at all.
		local OWNS_LOCOMOTION = tracks.idle ~= nil and tracks.walk ~= nil
		if not OWNS_LOCOMOTION then
			table.insert(controller.connections, humanoid.Running:Connect(function(speed)
				if animController ~= controller then return end
				if speed and speed > 0.1 then
					controllerPlay(controller, tracks.walk and "walk" or "run")
				else
					controllerPlay(controller, "idle")
				end
			end))
		end

		table.insert(controller.connections, humanoid.StateChanged:Connect(function(_, newState)
			if animController ~= controller then return end
			if newState == Enum.HumanoidStateType.Dead then
				if controller.current then pcall(function() controller.current:Stop(0.08) end) end
				return
			end
			controllerPlayForState(controller, newState)
		end))

		controllerPlayForState(controller)
		return true, packageSlots
		end

	local function revertAnimations()
		stopAnimationController()
		end

	function Avatar.wearAnimationBundle(bundleId, name)
		if wornIndexOf(bundleId) then return false, "already worn" end

		local character = getCharacter()
		if not character then return false, "no character" end

		local slots, err = Http.fetchAnimationBundle(bundleId)
		if not slots then return false, err or "bundle lookup failed" end

		local ok, result = applyAnimationSlots(character, slots)
		if not ok then return false, result end

		local count = 0
		for _ in pairs(slots) do count = count + 1 end

		for index = #State.worn, 1, -1 do
			if State.worn[index].kind == "animation" then table.remove(State.worn, index) end
		end

		local how = count .. " animation slots"
		table.insert(State.worn, {
			id = bundleId,
			name = name or ("Animation bundle " .. bundleId),
			kind = "animation",
			itemType = "Bundle",
			assetType = nil,
			how = how,
		})
		Config.save()
		return true, how
		end

	local function recordWorn(entry)
		table.insert(State.worn, entry)
		Config.save()
		return true, entry.how
		end

	function Avatar.wear(id, meta)
		meta = meta or {}
		id = tonumber(id)
		if not id then return false, "invalid id" end
		if wornIndexOf(id) then return false, "already worn" end

		if meta.kind == "head" or meta.headAssetId or meta.assetType == 17 or meta.assetType == 79 then
			local headType = meta.headType
			if not headType and meta.assetType == 17 then headType = "default" end
			return Avatar.wearHead(meta.headAssetId or id, meta.name, headType, meta.headBundleId)
		end

		if meta.assetType == 61 then return false, "emotes are not animation bundles" end

		if meta.itemType == "Bundle" or meta.kind == "animation" then
			return Avatar.wearAnimationBundle(id, meta.name)
		end

		local character = getCharacter()
		local humanoid = getHumanoid(character)
		if not humanoid then return false, "no character" end

		local classicClass = CLASSIC_BY_TYPE[meta.assetType]
		if classicClass then
			local source
			local cachedTemplate = cache.classic[id]
			if cachedTemplate then
				source = { ClassName = classicClass, [CLOTHING_PROP[classicClass]] = cachedTemplate }
			else
				local objects = loadAssetObjects(id)
				if objects then
					for _, object in ipairs(objects) do
						if object.ClassName == classicClass then
							source = object
							break
						end
						local found = object:FindFirstChildWhichIsA(classicClass, true)
						if found then
							source = found
							break
						end
					end
					if source then
						local prop = CLOTHING_PROP[classicClass]
						local value = source[prop]
						if type(value) == "string" and value ~= "" then
							cachePut("classic", id, value)
						end
					end
					destroyObjects(objects)
				end
			end

			local ok, kindName, resolved = applyClothing(character, source or { ClassName = classicClass }, id)
			if ok then
				local how = resolved and kindName or (kindName .. " (texture unresolved)")
				return recordWorn({
					id = id, name = meta.name or (kindName .. " " .. id),
					kind = kindName, assetType = meta.assetType, itemType = "Asset", how = how,
				})
			end
		end

		local template = cache.accessory[id]
		if not template then
			local objects = loadAssetObjects(id)
			if objects then
				local accessory
				for _, object in ipairs(objects) do
					if object:IsA("Accessory") then
						accessory = object
						break
					end
					local found = object:FindFirstChildWhichIsA("Accessory", true)
					if found then
						accessory = found
						break
					end
				end

				if accessory then
					local okClone, cachedTemplate = pcall(function() return accessory:Clone() end)
					if okClone and cachedTemplate then
						cachePut("accessory", id, cachedTemplate)
						template = cachedTemplate
					end
				else
					for _, object in ipairs(objects) do
						local ok, kindName, resolved = applyClothing(character, object, id)
						if ok then
							destroyObjects(objects)
							local how = resolved and kindName or (kindName .. " (texture unresolved)")
							return recordWorn({
								id = id, name = meta.name or (kindName .. " " .. id),
								kind = kindName, assetType = meta.assetType,
								itemType = meta.itemType or "Asset", how = how,
							})
						end
					end
				end
				destroyObjects(objects)
			end
		end

		if template then
			local clone = template:Clone()
			local okAttach, how = attachAccessory(character, humanoid, clone)
			if okAttach and clone.Parent then
				pcall(function() clone:SetAttribute("PanelAdded", true) end)
				wornInst[id] = clone
				return recordWorn({
					id = id,
					name = meta.name or clone.Name,
					kind = "accessory",
					assetType = meta.assetType,
					itemType = meta.itemType or "Asset",
					how = how,
				})
			end
			Util.destroy(clone)
		end

		local kind = (meta.assetType == 41) and "hair" or "hat"
		wornViaDesc[id] = kind
		if rebuildDescription() then
			if State.headless then
				task.wait(0.15)
				headBackup = nil
				pcall(Avatar.applyHeadless)
			end
			return recordWorn({
				id = id,
				name = meta.name or ("Asset " .. id),
				kind = "accessory",
				assetType = meta.assetType,
				itemType = meta.itemType or "Asset",
				how = "description",
			})
		end
		wornViaDesc[id] = nil

		return false, "asset could not be loaded"
		end

	function Avatar.unwear(id)
		local index = wornIndexOf(id)
		local entry = index and State.worn[index] or nil

		local accessory = wornInst[id]
		if accessory then
			Util.destroy(accessory)
			wornInst[id] = nil
		end

		if wornViaDesc[id] then
			wornViaDesc[id] = nil
			rebuildDescription()
		end

		if entry and CLOTHING_KEY[entry.kind] then revertClothing(CLOTHING_KEY[entry.kind]) end
		if entry and entry.kind == "head" then revertHeadAsset() end
		if entry and entry.kind == "animation" then revertAnimations() end

		if index then table.remove(State.worn, index) end
		Config.save()
		return true
		end

	function Avatar.getWornList()
		local list = {}

		if State.headless then
			table.insert(list, { kind = "headless", label = "Headless Head", detail = "head hidden" })
		end
		if State.korblox then
			table.insert(list, {
				kind = "korblox", label = "Korblox Right Leg",
				id = KORBLOX_DISPLAY_ID, detail = tostring(korbloxMode or "applied"),
			})
		end


		for _, entry in ipairs(State.worn) do
			table.insert(list, {
				kind = "item", id = entry.id,
				label = entry.name or ("Asset " .. tostring(entry.id)),
				detail = tostring(entry.kind or "item") .. "  -  " .. tostring(entry.how or ""),
			})
		end

		return list
		end

	local SLOT_LABEL = {
		[2]  = "Chest",
		[11] = "Chest",
		[12] = "Legs",
		[17] = "Head",
		[18] = "Face",
		[41] = "Head",
		[42] = "Face",
		[43] = "Neck",
		[44] = "Right shoulder",
		[45] = "Right shoulder",
		[46] = "Back",
		[47] = "Waist",
		[64] = "Chest",
		[65] = "Chest",
		[66] = "Legs",
		[67] = "Chest",
		[68] = "Chest",
		[69] = "Legs",
		[71] = "Legs",
		[76] = "Face",
		[77] = "Face",
		[79] = "Head",
	}

	local SLOT_ATTACHMENTS = {
		{ key = "hat",        patterns = { "HatAttachment", "HairAttachment" } },
		{ key = "face",       patterns = { "FaceFrontAttachment", "FaceCenterAttachment" } },
		{ key = "neck",       patterns = { "NeckAttachment", "NeckBackAttachment" } },
		{ key = "shoulder",   patterns = { "RightCollarAttachment", "LeftCollarAttachment" } },
		{ key = "front",      patterns = { "BodyFrontAttachment" } },
		{ key = "back",       patterns = { "BodyBackAttachment" } },
		{ key = "waist",      patterns = { "WaistCenterAttachment", "WaistFrontAttachment", "WaistBackAttachment" } },
	}

	local function slotFromAssetType(assetType)
		return SLOT_LABEL[tonumber(assetType) or -1]
	end

	local function slotFromHandle(handle)
		if not handle then return nil end
		for _, slot in ipairs(SLOT_ATTACHMENTS) do
			for _, pattern in ipairs(slot.patterns) do
				if handle:FindFirstChild(pattern) then return slot.key end
			end
		end
		return nil
	end

	local function displayNameForSlot(key)
		for _, slot in ipairs(SLOT_ATTACHMENTS) do
			if slot.key == key then
				return (key == "shoulder" and "Shoulder")
					or (key == "front" and "Front torso")
					or (key == "back" and "Back torso")
					or (key:sub(1, 1):upper() .. key:sub(2))
			end
		end
		return key
	end

	local function entrySlot(entry)
		local kind = tostring(entry.kind or "")
		if kind == "head" then return "Head", false end
		if kind == "animation" then return "Animation", true end
		if kind == "shirt" then return "Chest", true end
		if kind == "pants" then return "Legs", true end
		if kind == "t-shirt" then return "Chest", true end
		if kind == "face" then return "Face", true end
		if kind == "hair" or kind == "hat" or kind == "accessory" then
			local inst = entry.id and wornInst[entry.id]
			local handle = inst and (inst:FindFirstChild("Handle") or inst:FindFirstChildWhichIsA("BasePart"))
			local key = slotFromHandle(handle)
			if key then return displayNameForSlot(key), true end
			if kind == "hair" then return "Hair", true end
			return "Accessory", true
		end
		local byType = slotFromAssetType(entry.assetType)
		if byType then return byType, true end
		return "Body", false
	end

	function Avatar.getSlots()
		local slots = {}

		local function add(label, kindLabel, worn, detail, removable)
			table.insert(slots, {
				slot = label,
				kind = kindLabel,
				worn = worn,
				detail = detail,
				removable = removable and true or false,
			})
		end

		if State.headless then
			add("Head", "Headless", true, "head + face hidden", false)
		end

		local headEntry, animationCount = nil, 0
		for _, entry in ipairs(State.worn) do
			if entry.kind == "head" then
				headEntry = entry
			elseif entry.kind == "animation" then
				animationCount = animationCount + 1
			end
		end

		if headEntry then
			add("Head", headEntry.name or "custom head", true, "replaces the character head", false)
		elseif not State.headless then
			local character = getCharacter()
			local head = character and character:FindFirstChild("Head")
			add("Head", "character head", true, head and "default mesh" or "no character", false)
		end

		if animationCount > 0 then
			add("Animation", "bundle", true, animationCount .. " bundle(s) applied", false)
		end

		for _, entry in ipairs(State.worn) do
			if entry.kind ~= "head" and entry.kind ~= "animation" then
				local label, removable = entrySlot(entry)
				add(label, entry.kind or "item", true, entry.name or ("Asset " .. tostring(entry.id)), removable)
			end
		end

		if State.korblox then
			add("Right leg", "Korblox stand-in", true, "mesh welded over the leg", false)
		end

		local baseSlots = { "Hair", "Face", "Chest", "Legs" }
		for _, label in ipairs(baseSlots) do
			local filled = false
			for _, slot in ipairs(slots) do
				if slot.slot == label then
					filled = true
					break
				end
			end
			if not filled then
				local character = getCharacter()
				local detail = "open slot"
				if label == "Chest" then
					detail = (character and (character:FindFirstChildOfClass("Shirt") or character:FindFirstChildOfClass("ShirtGraphic")))
						and "stock clothing" or "open slot"
				elseif label == "Legs" then
					detail = (character and character:FindFirstChildOfClass("Pants")) and "stock clothing" or "open slot"
				end
				add(label, "-", false, detail, false)
			end
		end

		table.sort(slots, function(a, b)
			return a.slot < b.slot
		end)
		return slots
		end

	function Config.snapshotOutfit(name, source, headless)
		local outfit = {
			name = tostring(name or ("Outfit " .. (#State.outfits + 1))),
			created = os.time(),
			headless = headless,
			korblox = State.korblox and true or false,
			worn = {},
		}
		if outfit.headless == nil then outfit.headless = State.headless and true or false end
		for _, entry in ipairs(source or State.worn) do
			table.insert(outfit.worn, {
				id = entry.id,
				name = entry.name,
				kind = entry.kind,
				assetType = entry.assetType,
				itemType = entry.itemType,
				bundleId = entry.bundleId,
				headType = entry.headType,
			})
		end
		table.insert(State.outfits, outfit)
		Config.writeOutfits()
		Config.save()
		return outfit
		end

	function Config.removeOutfit(index)
		if not State.outfits[index] then return false end
		table.remove(State.outfits, index)
		Config.writeOutfits()
		Config.save()
		return true
		end

	function Config.getOutfits()
		return State.outfits
		end

	local function entryAssetType(entry)
		if entry.assetType then return tonumber(entry.assetType) end
		if entry.kind == "head" then return 17 end
		local guessed = KIND_TO_ASSET_TYPE[entry.kind]
		return guessed and tonumber(guessed) or nil
	end

	function Avatar.resolveHead(list)
		local head
		for _, entry in ipairs(list or {}) do
			local assetType = entryAssetType(entry)
			if assetType == 17 or assetType == 79 or entry.kind == "head" or entry.headAssetId then
				head = entry
				break
			end
		end
		if not head then return nil end

		local assetType = entryAssetType(head) or 17
		return {
			id = head.headAssetId or head.id,
			name = head.name,
			headType = head.headType or ((assetType == 79) and "dynamic" or "default"),
			bundleId = head.bundleId,
		}
	end

	local function clearClone(inst)
		if inst then pcall(function() inst:Destroy() end) end
	end

	local BODY_PART_NAMES = {
		Head = true, UpperTorso = true, LowerTorso = true, Torso = true,
		LeftArm = true, RightArm = true, LeftLeg = true, RightLeg = true,
		LeftUpperArm = true, LeftLowerArm = true, LeftHand = true,
		RightUpperArm = true, RightLowerArm = true, RightHand = true,
		LeftUpperLeg = true, LeftLowerLeg = true, LeftFoot = true,
		RightUpperLeg = true, RightLowerLeg = true, RightFoot = true,
	}

	local function accessoryHandles()
		local character = LocalPlayer.Character
		if not character then return {} end
		local out = {}
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Accessory") then
				local handle = child:FindFirstChild("Handle")
				if handle and handle:IsA("BasePart") then table.insert(out, handle) end
			end
		end
		return out
	end

	local function partSnapshot(part)
		local record = {
			name = part.Name,
			className = part.ClassName,
			size = part.Size,
			color = part.Color,
			transparency = part.Transparency,
			reflectance = part:IsA("BasePart") and part.Reflectance or nil,
			meshId = nil,
			textureId = nil,
			meshClass = nil,
			meshTextureId = nil,
			meshScale = nil,
		}
		if part:IsA("MeshPart") then
			pcall(function()
				record.meshId = part.MeshId
				record.textureId = part.TextureID
			end)
		end
		local mesh = part:FindFirstChildOfClass("SpecialMesh")
		if mesh then
			record.meshClass = mesh.MeshType.Name
			record.meshId = mesh.MeshId
			record.meshTextureId = mesh.TextureId
			record.meshScale = mesh.Scale
		end
		return record
	end

	function Avatar.snapshotLook()
		local character = LocalPlayer.Character
		if not character then return nil end

		local clones = {}
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Accessory") or child:IsA("Shirt") or child:IsA("Pants")
				or child:IsA("ShirtGraphic") or child:IsA("BodyColors") or child:IsA("CharacterMesh") then
				local ok, copy = pcall(function() return child:Clone() end)
				if ok and copy then table.insert(clones, copy) end
			end
		end

		local parts = {}
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("BasePart") and BODY_PART_NAMES[child.Name] then
				table.insert(parts, partSnapshot(child))
			end
		end

		local faceTexture
		local head = character:FindFirstChild("Head")
		if head then
			for _, child in ipairs(head:GetChildren()) do
				if child:IsA("Decal") then
					local ok, texture = pcall(function() return child.Texture end)
					if ok and type(texture) == "string" and texture ~= "" then faceTexture = texture end
				end
			end
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local description
		pcall(function() description = humanoid and humanoid:GetAppliedDescription() end)

		return {
			clones = clones,
			parts = parts,
			faceTexture = faceTexture,
			description = description,
			rigType = humanoid and humanoid.RigType or nil,
			takenAt = os.time(),
		}
	end

	local function isAppearancePiece(inst)
		return inst:IsA("Accessory") or inst:IsA("Shirt") or inst:IsA("Pants")
			or inst:IsA("ShirtGraphic") or inst:IsA("CharacterMesh") or inst:IsA("BodyColors")
	end

	local function clearWelds(inst)
		for _, child in ipairs(inst:GetChildren()) do
			if child:IsA("Weld") or child:IsA("WeldConstraint") then clearClone(child) end
		end
	end

	local function stripAppearance(character)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		for _, child in ipairs(character:GetChildren()) do
			if isAppearancePiece(child) then
				local handle = child:IsA("Accessory") and child:FindFirstChild("Handle")
				if handle then clearWelds(handle) end
				clearWelds(child)
				if humanoid then
					pcall(function() humanoid:RemoveAccessory(child) end)
				end
				if child.Parent then pcall(function() child.Parent = nil end) end
				clearClone(child)
			end
		end

		for _, handle in ipairs(accessoryHandles()) do
			clearWelds(handle)
		end
	end

	local function copyPartRecord(part, record)
		if not part or not record then return end
		pcall(function()
			part.Size = record.size
			part.Color = record.color
			part.Transparency = record.transparency
			if record.reflectance then part.Reflectance = record.reflectance end
		end)
		if part:IsA("MeshPart") and record.meshId and record.meshId ~= "" then
			pcall(function()
				part.MeshId = record.meshId
				part.TextureID = record.textureId or ""
			end)
		end
		local mesh = part:FindFirstChildOfClass("SpecialMesh")
		if record.meshClass or record.meshTextureId or (record.meshId and not part:IsA("MeshPart")) then
			if not mesh then
				mesh = Instance.new("SpecialMesh")
				mesh.Parent = part
			end
			pcall(function()
				if record.meshClass then mesh.MeshType = Enum.MeshType[record.meshClass] or mesh.MeshType end
				mesh.MeshId = record.meshId or ""
				mesh.TextureId = record.meshTextureId or ""
				if record.meshScale then mesh.Scale = record.meshScale end
			end)
		elseif mesh and not record.meshId then
			clearClone(mesh)
		end
	end

	local function copyFromModel(model, character)
		for _, clone in ipairs(model:GetChildren()) do
			if clone:IsA("BasePart") and BODY_PART_NAMES[clone.Name] then
				local mine = character:FindFirstChild(clone.Name)
				if mine and mine:IsA("BasePart") then
					local record = partSnapshot(clone)
					copyPartRecord(mine, record)
					if clone:IsA("MeshPart") and mine:IsA("MeshPart") then
						for _, attachment in ipairs(clone:GetChildren()) do
							if attachment:IsA("Attachment") then
								local existing = mine:FindFirstChild(attachment.Name)
								if existing then
									pcall(function() existing.CFrame = attachment.CFrame end)
								else
									pcall(function() attachment:Clone().Parent = mine end)
								end
							end
						end
					end
				end
			end
		end
	end

	local function faceTextureOf(model)
		local head = model:FindFirstChild("Head")
		if not head then return nil end
		for _, child in ipairs(head:GetChildren()) do
			if child:IsA("Decal") then
				local ok, texture = pcall(function() return child.Texture end)
				if ok and type(texture) == "string" and texture ~= "" then return texture end
			end
		end
		return nil
	end

	local function applyFace(character, texture)
		local head = character:FindFirstChild("Head")
		if not head then return false end

		local existing
		for _, child in ipairs(head:GetChildren()) do
			if child:IsA("Decal") then
				existing = child
				break
			end
		end

		if not texture or texture == "" then
			if existing then clearClone(existing) end
			return false
		end
		if existing then
			local ok = pcall(function() existing.Texture = texture end)
			return ok
		end

		local decal = Instance.new("Decal")
		local ok = pcall(function()
			decal.Texture = texture
			decal.Name = "face"
			decal.Parent = head
		end)
		return ok
	end

	local function weldAccessory(character, accessory)
		local handle = accessory:FindFirstChild("Handle")
		if not handle or not handle:IsA("BasePart") then return false end

		local attachment
		for _, child in ipairs(handle:GetChildren()) do
			if child:IsA("Attachment") then
				attachment = child
				break
			end
		end
		if not attachment then return false end

		local target
		for _, container in ipairs(character:GetChildren()) do
			if container:IsA("BasePart") then
				local found = container:FindFirstChild(attachment.Name)
				if found and found:IsA("Attachment") then
					target = found
					break
				end
			end
		end

		for _, child in ipairs(handle:GetChildren()) do
			if child:IsA("Weld") or child:IsA("WeldConstraint") then child:Destroy() end
		end

		handle.Anchored = false
		handle.CanCollide = false
		handle.Massless = true

		if not target then return false end

		local weld = Instance.new("Weld")
		weld.Name = "AccessoryWeld"
		weld.Part0 = handle
		weld.Part1 = target.Parent
		weld.C0 = attachment.CFrame
		weld.C1 = target.CFrame
		weld.Parent = handle
		return true
	end

	local function attachAccessoryClone(character, humanoid, source)
		local ok, clone = pcall(function() return source:Clone() end)
		if not ok or not clone then return false end

		clone.Parent = character
		local okAdd = pcall(function() humanoid:AddAccessory(clone) end)
		if okAdd and clone.Parent == character then
			local handle = clone:FindFirstChild("Handle")
			if handle and handle:FindFirstChildWhichIsA("Weld") then return true end
		end
		if clone.Parent ~= character then
			pcall(function() clone.Parent = character end)
		end
		return weldAccessory(character, clone)
	end

	local function wearModelAppearance(model, humanoid, character)
		local attached, failed = 0, 0

		for _, child in ipairs(model:GetChildren()) do
			if child:IsA("Accessory") then
				if attachAccessoryClone(character, humanoid, child) then
					attached = attached + 1
				else
					failed = failed + 1
				end
			elseif child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") or child:IsA("CharacterMesh") then
				pcall(function() child:Clone().Parent = character end)
			end
		end

		local hasColors = false
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("BodyColors") then
				hasColors = true
				break
			end
		end
		if not hasColors then
			for _, child in ipairs(model:GetChildren()) do
				if child:IsA("BodyColors") then
					pcall(function() child:Clone().Parent = character end)
					break
				end
			end
		end

		return attached, failed
	end

	local function meshIdOf(part)
		if part:IsA("MeshPart") then return part.MeshId end
		local mesh = part:FindFirstChildOfClass("SpecialMesh")
		return mesh and mesh.MeshId or ""
	end

	local function copyAttachments(source, target, record)
		for _, child in ipairs(source:GetChildren()) do
			if child:IsA("Attachment") then
				local matched = target:FindFirstChild(child.Name)
				if matched then
					record.ownAttachments = record.ownAttachments or {}
					if record and not record.ownAttachments[matched] then
						record.ownAttachments[matched] = {
							CFrame = matched.CFrame,
							Position = matched.Position,
							Orientation = matched.Orientation,
							Axis = matched.Axis,
							SecondaryAxis = matched.SecondaryAxis,
						}
					end
					pcall(function()
						matched.CFrame = child.CFrame
						matched.Position = child.Position
						matched.Orientation = child.Orientation
						matched.Axis = child.Axis
						matched.SecondaryAxis = child.SecondaryAxis
					end)
				else
					local ok, clone = pcall(function() return child:Clone() end)
					if ok and clone then
						clone.Parent = target
						if record then table.insert(record.addedAttachments, clone) end
					end
				end
			end
		end
	end

	local function recordPart(record, part)
		if not record or not part then return end
		record.ownParts = record.ownParts or {}
		if record.ownParts[part] then return end
		local slots = {}
		for _, child in ipairs(part:GetChildren()) do
			if child:IsA("Attachment") then
				slots[child.Name] = {
					CFrame = child.CFrame,
					Position = child.Position,
					Orientation = child.Orientation,
					Axis = child.Axis,
					SecondaryAxis = child.SecondaryAxis,
				}
			end
		end
		record.ownParts[part] = {
			slot = part.Name,
			attachments = slots,
			size = part.Size,
			color = part.Color,
			transparency = part.Transparency,
			canCollide = part.CanCollide,
			massless = part.Massless,
			meshId = part:IsA("MeshPart") and part.MeshId or nil,
			textureId = part:IsA("MeshPart") and part.TextureID or nil,
			specialMesh = nil,
		}
		local mesh = part:FindFirstChildOfClass("SpecialMesh")
		if mesh then
			record.ownParts[part].specialMesh = {
				meshType = mesh.MeshType,
				meshId = mesh.MeshId,
				textureId = mesh.TextureId,
				scale = mesh.Scale,
				offset = mesh.Offset,
			}
		end
	end

	local function swapPartMesh(source, target, record)
		if not source or not target then return false end

		-- a plain Part can never be given a bundle head mesh, and a MeshPart cannot
		-- carry a SpecialMesh, so the whole part is replaced rather than amended
		if source:IsA("MeshPart") ~= target:IsA("MeshPart") then
			if record and record.ownParts and record.ownParts[target] then
				record.ownParts[target].replaced = true
			end
			local head = target.Name == "Head"
			local fresh = Instance.new(head and "MeshPart" or (source:IsA("MeshPart") and "MeshPart" or "Part"))
			fresh.Name = target.Name
			fresh.Size = source.Size
			fresh.Color = source.Color
			fresh.Transparency = source.Transparency
			fresh.CanCollide = target.CanCollide
			fresh.Massless = true
			if source:IsA("MeshPart") then
				pcall(function()
					fresh.MeshId = source.MeshId
					fresh.TextureID = source.TextureID
				end)
			end
			for _, attachment in ipairs(source:GetChildren()) do
				if attachment:IsA("Attachment") then
					local ok, clone = pcall(function() return attachment:Clone() end)
					if ok and clone then clone.Parent = fresh end
				end
			end
			pcall(function()
				fresh.CFrame = target.CFrame
				fresh.Parent = target.Parent
			end)

			-- the joints that held the old part point at it by reference; left alone the
			-- new head stays behind while the body walks away
			if target.Parent then
				for _, descendant in ipairs(target.Parent:GetDescendants()) do
					if descendant:IsA("Motor6D") or descendant:IsA("Weld") then
						pcall(function()
							if descendant.Part1 == target then
								descendant.Part1 = fresh
							elseif descendant.Part0 == target then
								descendant.Part0 = fresh
							end
						end)
					end
				end
			end

			target.Parent = nil
			clearClone(target)
			if record then table.insert(record.addedMeshes, fresh) end
			return true
		end

		if target:IsA("MeshPart") then
			pcall(function()
				target.MeshId = source.MeshId
				target.TextureID = source.TextureID
			end)
			copyAttachments(source, target, record)
			return true
		end

		local mine = target:FindFirstChildOfClass("SpecialMesh")
		local theirs = source:FindFirstChildOfClass("SpecialMesh")
		if mine then
			if record and record.ownParts and record.ownParts[target] then
				record.ownParts[target].removedMesh = mine
			end
			mine.Parent = nil
		end
		if theirs then
			local ok, clone = pcall(function() return theirs:Clone() end)
			if ok and clone then
				clone.Parent = target
				if record then table.insert(record.addedMeshes, clone) end
			end
		end
		copyAttachments(source, target, record)
		return true
	end

	local function applyFaceFrom(model, character)
		local head = character:FindFirstChild("Head")
		local sourceHead = model and model:FindFirstChild("Head")
		if not head then return false end

		local function decalsOf(container)
			local found = {}
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Decal") then table.insert(found, child) end
			end
			return found
		end

		local theirs = sourceHead and decalsOf(sourceHead) or {}
		local ours = decalsOf(head)

		if #theirs > 1 then
			-- a real face decal carries an asset id; 3D head "face" decals are local
			-- files (rbxasset://) and must not be renamed or duplicated
			local assetDecal, localDecal
			for _, decal in ipairs(theirs) do
				local ok, texture = pcall(function() return decal.Texture end)
				texture = (ok and type(texture) == "string") and texture or ""
				if texture:match("^rbxassetid://") or texture:match("^https?://") then
					assetDecal = assetDecal or decal
				else
					localDecal = localDecal or decal
				end
			end

			local target
			for _, decal in ipairs(ours) do
				local ok, name = pcall(function() return decal.Name end)
				if ok and name == "face" then
					target = decal
					break
				end
			end

			if assetDecal then
				if target then
					pcall(function() target.Texture = assetDecal.Texture end)
				else
					local ok, clone = pcall(function() return assetDecal:Clone() end)
					if ok and clone then
						clone.Name = "face"
						clone.Parent = head
					end
				end
			elseif target then
				target.Parent = nil
			end

			if localDecal then
				local present = false
				for _, decal in ipairs(ours) do
					local ok, name = pcall(function() return decal.Name end)
					if ok and name == localDecal.Name then
						present = true
						break
					end
				end
				if not present then
					local ok, clone = pcall(function() return localDecal:Clone() end)
					if ok and clone then clone.Parent = head end
				end
			end
			return true
		end

		-- classic heads have a single decal: swap its texture, matching the reference
		local theirsFace = theirs[1]
		local oursFace = ours[1]
		if theirsFace then
			local ok, texture = pcall(function() return theirsFace.Texture end)
			if ok then
				if oursFace then
					pcall(function() oursFace.Texture = texture end)
				else
					local clone = theirsFace:Clone()
					clone.Parent = head
				end
			end
		elseif oursFace then
			oursFace.Parent = nil
		end
		return true
	end

	local function copyBodyFromModel(model, character, record)
		for _, source in ipairs(model:GetChildren()) do
			if source:IsA("BasePart") and source.Name ~= "HumanoidRootPart" then
				local target = character:FindFirstChild(source.Name)
				if target then
					recordPart(record, target)
					pcall(function()
						target.Size = source.Size
						target.Color = source.Color
					end)
					if meshIdOf(source) ~= meshIdOf(target) then
						swapPartMesh(source, target, record)
					end
				end
			end
		end
	end

	local function wearModelExact(model, character, humanoid, record)
		local attached, failed = 0, 0

		for _, source in ipairs(model:GetChildren()) do
			if source:IsA("Shirt") or source:IsA("Pants") or source:IsA("ShirtGraphic")
				or source:IsA("BodyColors") or source:IsA("CharacterMesh") then
				local ok, clone = pcall(function() return source:Clone() end)
				if ok and clone then
					clone.Parent = character
					if record then table.insert(record.added, clone) end
				end
			end
		end

		for _, source in ipairs(model:GetChildren()) do
			if source:IsA("Accessory") then
				local ok, clone = pcall(function() return source:Clone() end)
				if ok and clone then
					clone.Parent = character
					if record then table.insert(record.added, clone) end
					pcall(function() humanoid:AddAccessory(clone) end)
					if not weldAccessory(character, clone) then failed = failed + 1 else attached = attached + 1 end
				end
			end
		end

		return attached, failed
	end

	local function snapshotOwnLook(character, record)
		if not character or not record then return end

		for _, part in ipairs(character:GetChildren()) do
			if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
				if not record.ownParts[part] then
					local data = {
						size = part.Size,
						color = part.Color,
						transparency = part.Transparency,
						canCollide = part.CanCollide,
						massless = part.Massless,
						meshId = part:IsA("MeshPart") and part.MeshId or nil,
						textureId = part:IsA("MeshPart") and part.TextureID or nil,
						specialMesh = nil,
					}
					local mesh = part:FindFirstChildOfClass("SpecialMesh")
					if mesh then
						data.specialMesh = {
							meshType = mesh.MeshType,
							meshId = mesh.MeshId,
							textureId = mesh.TextureId,
							scale = mesh.Scale,
							offset = mesh.Offset,
						}
					end
					record.ownParts[part] = data
				end
				for _, attachment in ipairs(part:GetChildren()) do
					if attachment:IsA("Attachment") and not record.ownAttachments[attachment] then
						record.ownAttachments[attachment] = {
							CFrame = attachment.CFrame,
							Position = attachment.Position,
							Orientation = attachment.Orientation,
							Axis = attachment.Axis,
							SecondaryAxis = attachment.SecondaryAxis,
						}
					end
				end
			end
		end

		local head = character:FindFirstChild("Head")
		if head and record.ownFaceTexture == nil then
			for _, child in ipairs(head:GetChildren()) do
				if child:IsA("Decal") then
					local ok, texture = pcall(function() return child.Texture end)
					if ok then record.ownFaceTexture = texture end
				end
			end
		end
	end

	local function clearAppearanceExact(character, record)
		local humanoid = character:FindFirstChildOfClass("Humanoid")

		snapshotOwnLook(character, record)

		if record then
			for _, child in ipairs(character:GetChildren()) do
				if child:IsA("Accessory") or child:IsA("Shirt") or child:IsA("Pants")
					or child:IsA("ShirtGraphic") or child:IsA("BodyColors") or child:IsA("CharacterMesh") then
					local ok, clone = pcall(function() return child:Clone() end)
					if ok and clone then table.insert(record.original, clone) end
				end
			end
		end

		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Accessory") then
				if humanoid then pcall(function() humanoid:RemoveAccessory(child) end) end
				pcall(function() child.Parent = nil end)
				clearClone(child)
			elseif child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic")
				or child:IsA("BodyColors") or child:IsA("CharacterMesh") then
				pcall(function() child.Parent = nil end)
				clearClone(child)
			end
		end
	end

	local function revertAppearanceExact(character, record)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid or not record then return false end

		for field, value in pairs(record.ownScales or {}) do
			if value ~= nil then pcall(function() humanoid[field] = value end) end
		end
		for mesh, value in pairs(record.meshScales or {}) do
			if value ~= nil then pcall(function() mesh.Scale = value end) end
		end
		for part, data in pairs(record.ownParts or {}) do
			if not data.replaced and part and part.Parent and data.size then
				local current = part.Size
				local original = data.size
				if current.X ~= original.X or current.Y ~= original.Y or current.Z ~= original.Z then
					pcall(function() part.Size = original end)
				end
			end
		end

		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Accessory") then
				pcall(function() humanoid:RemoveAccessory(child) end)
				pcall(function() child.Parent = nil end)
				clearClone(child)
			elseif child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic")
				or child:IsA("BodyColors") or child:IsA("CharacterMesh") then
				pcall(function() child.Parent = nil end)
				clearClone(child)
			end
		end

		for _, mesh in ipairs(record.addedMeshes or {}) do clearClone(mesh) end
		for _, attachment in ipairs(record.addedAttachments or {}) do clearClone(attachment) end

		local rebuilt = {}
		for part, data in pairs(record.ownParts or {}) do
			if data.replaced then
				rebuilt[data.slot or part.Name] = true
				local ok, fresh = pcall(function()
					local class = data.meshId and "MeshPart" or "Part"
					if data.specialMesh and data.specialMesh.meshType then
						class = "Part"
					end
					local replacement = Instance.new(class)
					replacement.Name = data.slot or part.Name
					replacement.Size = data.size
					replacement.Color = data.color
					replacement.Transparency = data.transparency
					replacement.CanCollide = data.canCollide
					replacement.Massless = data.massless
					if data.meshId then
						replacement.MeshId = data.meshId
						replacement.TextureID = data.textureId or ""
					elseif data.specialMesh and data.specialMesh.meshType then
						local mesh = Instance.new("SpecialMesh", replacement)
						mesh.MeshType = data.specialMesh.meshType
						mesh.MeshId = data.specialMesh.meshId or ""
						mesh.TextureId = data.specialMesh.textureId or ""
						mesh.Scale = data.specialMesh.scale
						mesh.Offset = data.specialMesh.offset
					end
					for name, slot in pairs(data.attachments or {}) do
						local attachment = Instance.new("Attachment", replacement, name)
						attachment.CFrame = slot.CFrame
					end
					return replacement
				end)
				local parent = (part and part.Parent) or character
				if ok and fresh then
					pcall(function()
						if part then fresh.CFrame = part.CFrame end
						fresh.Parent = parent
					end)
				end
				if part then pcall(function() part.Parent = nil end) end
			elseif part and part.Parent then
				pcall(function()
					part.Size = data.size
					part.Color = data.color
					part.Transparency = data.transparency
					part.CanCollide = data.canCollide
					part.Massless = data.massless
					if part:IsA("MeshPart") and data.meshId then
						part.MeshId = data.meshId
						part.TextureID = data.textureId or ""
					end
				end)

				local mesh = part:FindFirstChildOfClass("SpecialMesh")
				if data.removedMesh then
					if mesh then clearClone(mesh) end
					pcall(function() data.removedMesh.Parent = part end)
				elseif data.specialMesh then
					if not mesh then
						mesh = Instance.new("SpecialMesh")
						mesh.Parent = part
					end
					pcall(function()
						mesh.MeshType = data.specialMesh.meshType
						mesh.MeshId = data.specialMesh.meshId
						mesh.TextureId = data.specialMesh.textureId
						mesh.Scale = data.specialMesh.scale
						mesh.Offset = data.specialMesh.offset
					end)
				elseif mesh and not part:IsA("MeshPart") then
					clearClone(mesh)
				end
			end
		end

		for attachment, data in pairs(record.ownAttachments or {}) do
			local owner = attachment and attachment.Parent
			local ownerSlot = owner and owner:IsA("BasePart") and owner.Name or ""
			if attachment and attachment.Parent and not rebuilt[ownerSlot] then
				pcall(function()
					attachment.CFrame = data.CFrame
					attachment.Position = data.Position
					attachment.Orientation = data.Orientation
					attachment.Axis = data.Axis
					attachment.SecondaryAxis = data.SecondaryAxis
				end)
			end
		end

		for _, clone in ipairs(record.original or {}) do
			if clone:IsA("Accessory") then
				local ok, fresh = pcall(function() return clone:Clone() end)
				if ok and fresh then
					fresh.Parent = character
					pcall(function() humanoid:AddAccessory(fresh) end)
					weldAccessory(character, fresh)
				end
			else
				local ok, fresh = pcall(function() return clone:Clone() end)
				if ok and fresh then fresh.Parent = character end
			end
		end

		applyFace(character, record.ownFaceTexture)
		return true
	end

	local DESCRIPTION_NUMBERS = {
		"HeadScale", "BodyTypeScale", "BodyProportionScale", "BodyWidthScale", "BodyDepthScale",
		"HeadHeightScale", "HeadWidthScale", "HeadDepthScale",
		"LeftArmScale", "RightArmScale", "LeftLegScale", "RightLegScale",
	}

	local function descriptionNumber(description, humanoid, field)
		local ok, value = pcall(function() return description[field] end)
		if ok and type(value) == "number" and value > 0 then return value end
		ok, value = pcall(function() return humanoid[field] end)
		if ok and type(value) == "number" and value > 0 then return value end
		return nil
	end

	local function copyDescriptionExtras(description, humanoid, character, record)
		local scales = {}
		local any = false
		for _, field in ipairs(DESCRIPTION_NUMBERS) do
			local value = descriptionNumber(description, humanoid, field)
			if value then
				scales[field] = value
				any = true
			end
		end
		if not any then return end

		record.ownScales = record.ownScales or {}
		for field in pairs(scales) do
			if record.ownScales[field] == nil then
				local ok, value = pcall(function() return humanoid[field] end)
				record.ownScales[field] = (ok and type(value) == "number") and value or nil
			end
		end

		for field, value in pairs(scales) do
			pcall(function() humanoid[field] = value end)
		end

		local rig = humanoid.RigType
		local isR6 = rig == Enum.HumanoidRigType.R6 or Avatar.getRigType(character) == "R6"
		if isR6 then
			local function scalePart(name, heightAxis, widthAxis, depthAxis)
				local part = character:FindFirstChild(name)
				if not part or not part:IsA("BasePart") then return end
				recordPart(record, part)
				local size = part.Size
				pcall(function()
					part.Size = Vector3.new(
						size.X * (widthAxis or 1),
						size.Y * (heightAxis or 1),
						size.Z * (depthAxis or 1)
					)
				end)
			end
			scalePart("Head", scales.HeadHeightScale, scales.HeadWidthScale, scales.HeadDepthScale)
			scalePart("Torso", scales.BodyProportionScale, scales.BodyWidthScale, scales.BodyDepthScale)
			scalePart("Left Arm", nil, scales.LeftArmScale, nil)
			scalePart("Right Arm", nil, scales.RightArmScale, nil)
			scalePart("Left Leg", nil, scales.LeftLegScale, nil)
			scalePart("Right Leg", nil, scales.RightLegScale, nil)
		else
			local function scaleMesh(name, heightAxis, widthAxis, depthAxis)
				local part = character:FindFirstChild(name)
				if not part or not part:IsA("BasePart") then return end
				local mesh = part:FindFirstChildOfClass("SpecialMesh")
				if not mesh then return end
				recordPart(record, part)
				record.meshScales = record.meshScales or {}
				if record.meshScales[mesh] == nil then
					local ok, value = pcall(function() return mesh.Scale end)
					record.meshScales[mesh] = ok and value or nil
				end
				local current = mesh.Scale
				pcall(function()
					mesh.Scale = Vector3.new(
						current.X * (widthAxis or 1),
						current.Y * (heightAxis or 1),
						current.Z * (depthAxis or 1)
					)
				end)
			end
			scaleMesh("Head", scales.HeadHeightScale, scales.HeadWidthScale, scales.HeadDepthScale)
		end
	end

	local function ensureFace(description, character)
		local head = character:FindFirstChild("Head")
		if not head then return end
		local okId, faceId = pcall(function() return description.Face end)
		if not okId or faceId == nil or faceId == 0 then return end
		local wanted = "rbxassetid://" .. tostring(faceId)
		for _, child in ipairs(head:GetChildren()) do
			if child:IsA("Decal") then return end
		end
		pcall(function()
			local decal = Instance.new("Decal")
			decal.Name = "face"
			decal.Texture = wanted
			decal.Parent = head
		end)
	end

	function Avatar.spoofAvatar(userId, character, force)
		character = character or LocalPlayer.Character
		if not character then return false, "no character" end
		if State.spoofBusy then return false, "already applying" end
		if not force and character:GetAttribute("IceAvatarSpoofed") == userId then
			return true, 0, "already"
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then return false, "no humanoid" end

		State.spoofBusy = true

		local description
		local okDesc = pcall(function() description = Players:GetHumanoidDescriptionFromUserId(userId) end)
		if not okDesc or not description then
			State.spoofBusy = false
			return false, "could not read that avatar"
		end

		local okModel, model = pcall(function()
			return Players:CreateHumanoidModelFromDescription(description, humanoid.RigType)
		end)
		if not okModel or not model then
			State.spoofBusy = false
			return false, "the engine refused to build that avatar"
		end

		local record = State.spoofRecord
		if not record or record.userId ~= userId or not record.ownParts or next(record.ownParts) == nil then
			record = {
				original = {}, ownParts = {}, ownAttachments = {},
				added = {}, addedMeshes = {}, addedAttachments = {},
				faceTexture = nil, ownFaceTexture = nil, userId = userId,
			}
			State.spoofRecord = record
			local head = character:FindFirstChild("Head")
			if head then
				for _, child in ipairs(head:GetChildren()) do
					if child:IsA("Decal") then
						local ok, texture = pcall(function() return child.Texture end)
						if ok then record.faceTexture = texture end
					end
				end
			end
		end

		character:SetAttribute("IceAvatarSpoofed", userId)

		clearAppearanceExact(character, record)
		copyBodyFromModel(model, character, record)
		copyDescriptionExtras(description, humanoid, character, record)
		local attached, failed = wearModelExact(model, character, humanoid, record)

		applyFaceFrom(model, character)
		ensureFace(description, character)
		clearClone(model)

		if State.headless then pcall(Avatar.applyHeadless) end
		State.spoofBusy = false

		return true, attached, failed
	end

	function Avatar.revertSpoof(character)
		character = character or LocalPlayer.Character
		local record = State.spoofRecord
		State.spoofRecord = nil
		State.spoofBusy = false
		if not character then return false end
		character:SetAttribute("IceAvatarSpoofed", nil)
		if not record then return false end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local ownDescription
			local ok = pcall(function()
				ownDescription = Players:GetHumanoidDescriptionFromUserId(LocalPlayer.UserId)
			end)
			if ok and ownDescription then
				pcall(function() humanoid:ApplyDescriptionReset(ownDescription) end)
			end
		end

		local okRevert = pcall(revertAppearanceExact, character, record)
		if State.headless then pcall(Avatar.applyHeadless) end
		return okRevert
	end

	function Avatar.applyDescription(character, humanoid, description)
		character = character or LocalPlayer.Character
		if not character then return false, "no character" end
		humanoid = humanoid or character:FindFirstChildOfClass("Humanoid")
		if not humanoid or not description then return false, "no humanoid" end

		local okRemove = pcall(function() humanoid:RemoveAccessories() end)
		if not okRemove then stripAppearance(character) end

		local engineOk = pcall(function() humanoid:ApplyDescription(description) end)

		local okModel, model = pcall(function()
			return Players:CreateHumanoidModelFromDescription(description, humanoid.RigType)
		end)
		if not okModel or not model then
			if engineOk then
				if State.headless then pcall(Avatar.applyHeadless) end
				return true, "engine"
			end
			return false, "the engine refused to build that avatar"
		end

		copyFromModel(model, character)

		local attached, failed = wearModelAppearance(model, humanoid, character)
		local faceTexture = faceTextureOf(model)
		if faceTexture then applyFace(character, faceTexture) end
		clearClone(model)

		if State.headless then pcall(Avatar.applyHeadless) end

		if attached == 0 and failed > 0 and not engineOk then
			return false, "no accessory would attach to this rig", failed
		end
		if engineOk then return true, "engine+" .. attached, failed end
		return true, "manual+" .. attached, failed
	end

	function Avatar.restoreLook(snapshot)
		local character = LocalPlayer.Character
		if not character or not snapshot then return false end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then return false end

		stripAppearance(character)

		for _, record in ipairs(snapshot.parts or {}) do
			copyPartRecord(character:FindFirstChild(record.name), record)
		end

		for _, clone in ipairs(snapshot.clones or {}) do
			if clone:IsA("Accessory") then
				local ok, fresh = pcall(function() return clone:Clone() end)
				if ok and fresh then
					local added = false
					for attempt = 1, 2 do
						added = pcall(function() humanoid:AddAccessory(fresh) end)
						if added then break end
						task.wait(0.05)
					end
					if not added and fresh.Parent ~= character then
						pcall(function() fresh.Parent = character end)
					end
				end
			else
				pcall(function() clone:Clone().Parent = character end)
			end
		end

		applyFace(character, snapshot.faceTexture)
		if State.headless then pcall(Avatar.applyHeadless) end
		return true
	end

	function Avatar.refreshOwnAvatar()
		local character = LocalPlayer.Character
		if not character then return false end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then return false end

		local description
		local ok = pcall(function() description = Players:GetHumanoidDescriptionFromUserId(LocalPlayer.UserId) end)
		if ok and description then
			return Avatar.applyDescription(character, humanoid, description)
		end

		pcall(function()
			humanoid:ApplyDescriptionReset(Players:GetHumanoidDescriptionFromUserId(LocalPlayer.UserId))
		end)
		return false
	end

	function Avatar.applyLook(list, wantHeadless, wantKorblox)
		if type(list) ~= "table" then return 0, 0 end

		Avatar.resetAll()

		local head = Avatar.resolveHead(list)
		local headless = wantHeadless
		if headless == nil then headless = (head == nil) end

		local applied, failed = 0, 0
		for _, entry in ipairs(list or {}) do
			local isHead = (entry == head) or entry.kind == "head" or entryAssetType(entry) == 17 or entryAssetType(entry) == 79
			if not isHead then
				local ok, success = pcall(Avatar.wear, entry.id, {
					name = entry.name,
					assetType = entryAssetType(entry),
					itemType = entry.itemType or "Asset",
				})
				if ok and success then applied = applied + 1 else failed = failed + 1 end
			end
		end

		if head and head.id then
			local ok, success = pcall(Avatar.wearHead, head.id, head.name, head.headType, head.bundleId)
			if ok and success then applied = applied + 1 else failed = failed + 1 end
			headless = false
		end

		if headless then
			pcall(Avatar.applyHeadless)
			State.headless = true
		end
		if wantKorblox then
			pcall(Avatar.applyKorblox)
			State.korblox = true
		end

		Avatar.refreshHeadVisuals()
		Config.save()
		return applied + 0, failed + 0
	end

	function Avatar.applyOutfit(outfit)
		if not outfit then return false, "no outfit" end

		local restored = {}
		for _, entry in ipairs(outfit.worn or {}) do
			table.insert(restored, {
				id = entry.id,
				name = entry.name,
				kind = entry.kind,
				assetType = entry.assetType,
				itemType = entry.itemType,
				bundleId = entry.bundleId,
				headType = entry.headType,
			})
		end

		State.headless = outfit.headless and true or false
		State.korblox = outfit.korblox and true or false

		local applied, failed = Avatar.applyLook(restored, State.headless, State.korblox)
		State.lastApply = { applied = applied, failed = failed }
		return true, #restored
		end

	local function teardown(opts)
		opts = opts or {}
		Config.suspend(true)

		local remembered
		if opts.keep then
			remembered = {}
			for _, entry in ipairs(State.worn) do table.insert(remembered, entry) end
		end

		local ids = {}
		for _, entry in ipairs(State.worn) do table.insert(ids, entry.id) end
		for _, id in ipairs(ids) do pcall(Avatar.unwear, id) end

		local character = getCharacter()
		if character then
			for _, child in ipairs(character:GetChildren()) do
				if child:IsA("Accessory") and child:GetAttribute("PanelAdded") then
					Util.destroy(child)
				end
			end
		end

		for key in pairs(clothingBack) do revertClothing(key) end
		revertAnimations()
		revertHeadAsset()

		if State.korblox or opts.keep then
			pcall(Avatar.revertKorblox)
			if not opts.keep then State.korblox = false end
		end
		pcall(cleanupStrayKorblox)

		if State.headless then
			pcall(Avatar.revertHeadless)
			if not opts.keep then State.headless = false end
		end

		if opts.keep then
			State.worn = remembered or {}
		else
			State.worn = {}
			State.korblox = false
			State.headless = false
		end
		wornInst, wornViaDesc, clothingBack = {}, {}, {}
		descBaseline = nil

		Config.suspend(false)
		if opts.save ~= false then Config.save() end
		return true
	end

	function Avatar.resetAll()
		return teardown({})
	end

	function Avatar.suspendLook()
		return teardown({ keep = true, save = false })
	end

	function Avatar.reapplyWorn()
		local character = getCharacter()
		if not character then return end
		local saved = State.worn

		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Accessory") and child:GetAttribute("PanelAdded") then
				Util.destroy(child)
			end
		end
		if headBackup then Avatar.revertHeadless(true) end
		pcall(revertHeadSwap)
		pcall(cleanupStrayHeadSwap, character)

		Config.suspend(true)
		State.worn = {}
		wornInst, wornViaDesc, clothingBack = {}, {}, {}
		descBaseline = nil

		for _, entry in ipairs(saved) do
			pcall(Avatar.wear, entry.id, {
				name = entry.name,
				assetType = entry.assetType or KIND_TO_ASSET_TYPE[entry.kind],
				kind = entry.kind,
				headAssetId = (entry.kind == "head") and entry.id or nil,
				headBundleId = (entry.kind == "head") and entry.bundleId or nil,
				headType = entry.headType,
				itemType = entry.itemType or ((entry.kind == "animation") and "Bundle" or nil),
			})
		end

		Config.suspend(false)
		Avatar.refreshHeadVisuals()
	end

	function Avatar.refreshHeadVisuals()
		rebuildHeadCache()
		updateHeadBinding()
		end

	function Avatar.stopAnimations()
		stopAnimationController()
		end

	function Avatar.setRigListener(callback)
		rigListener = callback
		end

	function Avatar.notifyRig()
		if rigListener then pcall(rigListener, Avatar.getRigType()) end
		end

	function Avatar.startWatchdog()
		Util.disconnect(State.watchdogConn)
		Util.disconnect(State.weldConn) -- v1 name

		local elapsed = 0
		State.watchdogConn = RunService.Heartbeat:Connect(function(dt)
			elapsed = elapsed + dt
			if elapsed < 0.5 then return end
				elapsed = 0

			local character = getCharacter()
			local humanoid = getHumanoid(character)
			if not (character and humanoid) then return end
			local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("Head")

			for _, accessory in pairs(wornInst) do
				if accessory and accessory.Parent then
					local handle = accessory:FindFirstChild("Handle")
					if handle then
						local drifted = root and (handle.Position - root.Position).Magnitude > 30
						if not hasLiveWeld(handle) or drifted then
							pcall(attachAccessory, character, humanoid, accessory)
						end
					end
				end
			end

			if State.headless or headSwapPart then rebuildHeadCache() end
		end)
	end
end

-- ==========================================================================
-- 9. CATALOG - search, pages and asset details
-- ==========================================================================
local Market = {}

do
	local CATEGORIES = {
		{ label = "All Items",          category = 1 },
		{ label = "Hair",               category = 1,  filter = { [41] = true }, keyword = "hair" },
		{ label = "Heads",              category = 1, headsOnly = true, keyword = "head" },
		{ label = "Hats",               category = 11, filter = { [8] = true } },
		{ label = "Face Accessories",   category = 11, sub = 21, filter = { [42] = true } },
		{ label = "Neck",               category = 11, sub = 22, filter = { [43] = true } },
		{ label = "Shoulder",           category = 11, sub = 23, filter = { [44] = true } },
		{ label = "Front",              category = 11, sub = 24, filter = { [45] = true } },
		{ label = "Back",               category = 11, sub = 25, filter = { [46] = true } },
		{ label = "Waist",              category = 11, sub = 26, filter = { [47] = true } },
		{ label = "All Accessories",    category = 11 },
		{ label = "Classic Shirts",     category = 3,  sort = 3, filter = { [11] = true }, keyword = "shirt" },
		{ label = "Classic T-Shirts",   category = 3,  sort = 3, filter = { [2]  = true }, keyword = "t-shirt" },
		{ label = "Classic Pants",      category = 3,  sort = 3, filter = { [12] = true }, keyword = "pants" },
		{ label = "Classic Clothing",   category = 3,  sort = 3, filter = { [2] = true, [11] = true, [12] = true }, keyword = "shirt" },
		{ label = "Layered - Tops",     category = 3,  filter = { [64] = true, [65] = true, [67] = true, [68] = true } },
		{ label = "Layered - Bottoms",  category = 3,  filter = { [66] = true, [69] = true, [71] = true } },
		{ label = "Layered - All",      category = 3 },
		{ label = "Animation Bundles",  category = 12, bundlesOnly = true },
	}

	local ASSET_TYPE_NAME = {
		[2] = "T-Shirt", [8] = "Hat", [11] = "Shirt", [12] = "Pants", [17] = "Head", [18] = "Face", [19] = "Gear",
		[41] = "Hair", [42] = "Face", [43] = "Neck", [44] = "Shoulder", [45] = "Front",
		[46] = "Back", [47] = "Waist", [61] = "Emote",
		[64] = "T-Shirt", [65] = "Shirt", [66] = "Pants", [67] = "Jacket", [68] = "Sweater",
		[69] = "Shorts", [71] = "Skirt", [72] = "Jacket", [76] = "Eyebrow", [77] = "Eyelash", [79] = "Dynamic Head",
	}

	local DEFAULT_HEADS = {
		{ id = 2432102561, name = "Roblox Classic Head" },
		{ id = 86498048,   name = "Man Head" },
		{ id = 86498113,   name = "Woman Head" },
		{ id = 6340101,    name = "Blockhead" },
		{ id = 6340213,    name = "Roundy" },
		{ id = 6340227,    name = "Trim" },
		{ id = 746774687,  name = "Narrow" },
		{ id = 2492679490, name = "City Life Woman - Head" },
	}

	local MAX_PAGES_PER_SEARCH = 3
	local TARGET_ITEMS = 18

	Market.categories = CATEGORIES
	Market.assetTypeName = ASSET_TYPE_NAME
	Market.catIndex = 1
	Market.keyword = ""
	Market.creator = ""
	Market.cursor = nil
	Market.current = nil
	Market.history = {}
	Market.page = 1
	Market.busy = false

	Market.onStatus = nil  -- function(message, kind)
	Market.onResults = nil -- function(items, page, hasNext)
	Market.onBusy = nil    -- function(bool)

	local function status(message, kind)
		if Market.onStatus then Market.onStatus(message, kind or "info") end
		end

	local function copyItem(source)
		local out = {}
		for key, value in pairs(source) do out[key] = value end
		return out
		end

	local function asHeadMarketItem(item)
		if item.itemType == "Asset" and (item.assetType == 17 or item.assetType == 79) then
			local out = copyItem(item)
			out.kind = "head"
			out.headAssetId = item.id
			out.headType = (item.assetType == 17) and "default" or "dynamic"
			return out
		end

		if item.itemType ~= "Bundle" then return nil end

		local headId, headType, headName
		for _, child in ipairs(item.bundledItems or {}) do
			if child.type == "Asset" and (child.assetType == 17 or child.assetType == 79) then
				headId = child.id
				headType = child.assetType
				headName = child.name
				break
			end
		end
		if not headId then return nil end

		local out = copyItem(item)
		out.id = headId
		out.itemType = "Asset"
		out.assetType = headType
		out.bundleId = item.id
		out.headAssetId = headId
		out.kind = "head"
		out.headType = (headType == 17) and "default" or "dynamic"
		if not out.name or out.name == "Head" or out.name == "HEAD" then
			out.name = headName or ((out.headType == "default") and "Default Head" or "Dynamic Head")
		end
		return out
		end

	local function makeDefaultHeadItem(seed)
		return {
			id = seed.id,
			name = seed.name,
			itemType = "Asset",
			assetType = 17,
			creatorName = "Roblox",
			kind = "head",
			headAssetId = seed.id,
			headType = "default",
		}
		end

	local function buildUrl(cat, keyword, cursor, creator)
		local url = "/v1/search/items/details?Limit=30&Category=" .. tostring(cat.category)
		if cat.sub then url = url .. "&Subcategory=" .. tostring(cat.sub) end
		if cat.sort then url = url .. "&SortType=" .. tostring(cat.sort) end

		local kw = (keyword ~= "" and keyword) or cat.keyword or ""
		if kw ~= "" then url = url .. "&Keyword=" .. HttpService:UrlEncode(kw) end
		if creator and creator ~= "" then url = url .. "&CreatorName=" .. HttpService:UrlEncode(creator) end
		if cursor and cursor ~= "" then url = url .. "&Cursor=" .. cursor end
		return url
		end

	function Market.setCategory(index)
		if not CATEGORIES[index] then return end
		Market.catIndex = index
		Market.history = {}
		end

	function Market.search(cursor, pageNum)
		if Market.busy then return end
		Market.busy = true
		if Market.onBusy then Market.onBusy(true) end
		status("Searching...", "info")

		task.spawn(function()
			local cat = CATEGORIES[Market.catIndex]
			local creator = Market.creator or ""
			local useServerCreator = (creator ~= "")
			local clientCreator
			local retriedCreator = false

			local items, pages, err = {}, 0, nil
			local pageCursor = cursor
			local firstPage = not pageCursor and (pageNum or 1) == 1

			if Market.onResults then Market.onResults({}, pageNum or 1, false) end

			while true do
				local path = buildUrl(cat, Market.keyword, pageCursor, useServerCreator and creator or nil)
				local data, requestErr = Http.getJson(path)

				if not data then
					err = requestErr
					break
				end

				local raw = data.data or {}

				if #raw == 0 and creator ~= "" and not retriedCreator then
					retriedCreator = true
					useServerCreator = false
					clientCreator = string.lower(creator)
					pageCursor = cursor
					status("No exact creator match - trying partial names...", "warn")
				else
					if cat.headsOnly and firstPage and Market.keyword == "" and creator == "" then
						for _, seed in ipairs(DEFAULT_HEADS) do
							table.insert(items, makeDefaultHeadItem(seed))
						end
					end

					for _, rawItem in ipairs(raw) do
						local item = rawItem
						local keep = item.id ~= nil

						if keep and cat.bundlesOnly then
							keep = item.itemType == "Bundle"
								and (item.bundleType == 2 or item.bundleType == "AvatarAnimations")
						end
						if keep and cat.headsOnly then
							item = asHeadMarketItem(item)
							if not item then keep = false end
						end
						if keep and cat.filter and not cat.filter[item.assetType] then keep = false end
						if keep and clientCreator then
							local creatorName = string.lower(tostring(item.creatorName or ""))
							if not string.find(creatorName, clientCreator, 1, true) then keep = false end
						end
						if keep then table.insert(items, item) end
					end

					pageCursor = data.nextPageCursor
					pages = pages + 1
					firstPage = false

					if Market.onResults then
						Market.onResults(items, pageNum or 1, pageCursor ~= nil and pageCursor ~= "")
					end
					if #items > 0 then status("Click an item to wear it.", "info") end

					local needMore = cat.filter ~= nil or clientCreator ~= nil
						or cat.bundlesOnly == true or cat.headsOnly == true
					if not needMore then break end
					if #items >= TARGET_ITEMS then break end
					if not pageCursor or pageCursor == "" then break end
					if pages >= MAX_PAGES_PER_SEARCH then break end
				end
			end

			Market.current = cursor
			Market.cursor = pageCursor
			Market.page = pageNum or 1

			if #items == 0 then
				if err then
					status("Catalog failed: " .. tostring(err), "err")
				elseif creator ~= "" then
					status('No items by "' .. creator .. '" here. Use the creator\'s full name.', "warn")
				else
					status("Nothing matched that search.", "warn")
				end
			end

			Market.busy = false
			if Market.onBusy then Market.onBusy(false) end

			if pageCursor and pageCursor ~= "" then
				task.spawn(function()
					pcall(Http.getJson, buildUrl(cat, Market.keyword, pageCursor,
						useServerCreator and creator or nil))
				end)
			end
		end)
		end

	function Market.nextPage()
		if Market.cursor and Market.cursor ~= "" then
			table.insert(Market.history, Market.current)
			Market.search(Market.cursor, Market.page + 1)
		else
			status("No more pages.", "info")
		end
		end

	function Market.prevPage()
		if #Market.history > 0 then
			local cursor = table.remove(Market.history)
			Market.search(cursor, math.max(1, Market.page - 1))
		else
			status("Already on the first page.", "info")
		end
		end
end

-- ==========================================================================
-- 10. SHADERS - Lighting and post-processing
-- ==========================================================================

Shaders = {}
local LIGHT_KEYS = {
	"Brightness", "ExposureCompensation", "EnvironmentDiffuseScale", "EnvironmentSpecularScale",
	"GlobalShadows", "ShadowSoftness", "OutdoorAmbient", "Ambient", "ColorShift_Top",
	"ColorShift_Bottom", "ClockTime", "GeographicLatitude", "FogStart", "FogEnd", "FogColor",
}

local EFFECTS = {
	bloom = {
		class = "BloomEffect",
		props = {
			Enabled = true,
			Intensity = 0.85,
			Size = 36,
			Threshold = 1.05,
		},
	},
	rays = {
		class = "SunRaysEffect",
		props = {
			Enabled = true,
			Intensity = 0.16,
			Spread = 0.85,
		},
	},
	color = {
		class = "ColorCorrectionEffect",
		props = {
			Enabled = true,
			Brightness = -0.015,
			Contrast = 0.14,
			Saturation = 0.18,
			TintColor = Color3.fromRGB(255, 246, 238),
		},
	},
	dof = {
		class = "DepthOfFieldEffect",
		props = {
			Enabled = true,
			FarIntensity = 0.12,
			FocusDistance = 34,
			InFocusRadius = 26,
			NearIntensity = 0.05,
		},
	},
	atmosphere = {
		class = "Atmosphere",
		props = {
			Density = 0.34,
			Offset = 0.1,
			Color = Color3.fromRGB(206, 210, 220),
			Decay = Color3.fromRGB(94, 100, 112),
			Glare = 0.35,
			Haze = 1.4,
		},
	},
}

local function lighting()
	local ok, service = pcall(function() return game:GetService("Lighting") end)
	if ok and service then return service end
	return nil
end

function Shaders.capture()
	local service = lighting()
	if not service then return nil end
	if State.lightingBackup then return State.lightingBackup end

	local saved = { values = {}, effects = {} }
	for _, key in ipairs(LIGHT_KEYS) do
		local ok, value = pcall(function() return service[key] end)
		if ok and value ~= nil then saved.values[key] = value end
	end

	for id, spec in pairs(EFFECTS) do
		local existing = nil
		for _, child in ipairs(service:GetChildren()) do
			if child.ClassName == spec.class then
				existing = child
				break
			end
		end
		if existing then
			local props = {}
			for name in pairs(spec.props) do
				local ok, value = pcall(function() return existing[name] end)
				if ok and value ~= nil then props[name] = value end
			end
			saved.effects[id] = { instance = existing, props = props }
		else
			saved.effects[id] = { instance = nil }
		end
	end

	State.lightingBackup = saved
	return saved
end

local function applyEffects(service)
	local made = {}
	for id, spec in pairs(EFFECTS) do
		local entry = State.lightingBackup and State.lightingBackup.effects[id]
		local effect = entry and entry.instance
		if not effect then
			local ok, created = pcall(function()
				local instance = Instance.new(spec.class)
				instance.Name = "Pixel" .. id
				return instance
			end)
			if ok and created then
				created.Parent = service
				effect = created
				table.insert(made, created)
			end
		end
		if effect then
			for name, value in pairs(spec.props) do
				pcall(function() effect[name] = value end)
			end
		end
	end
	return made
end

function Shaders.apply()
	local service = lighting()
	if not service then return false, "no Lighting service" end
	Shaders.capture()

	local ok = pcall(function()
		service.Brightness = 1.35
		service.ExposureCompensation = 0.06
		service.EnvironmentDiffuseScale = 0.35
		service.EnvironmentSpecularScale = 0.72
		service.GlobalShadows = true
		service.ShadowSoftness = 0.22
		service.OutdoorAmbient = Color3.fromRGB(138, 144, 156)
		service.Ambient = Color3.fromRGB(58, 62, 72)
		service.ColorShift_Top = Color3.fromRGB(22, 24, 30)
		service.ColorShift_Bottom = Color3.fromRGB(4, 4, 6)
		service.ClockTime = 16.4
		service.GeographicLatitude = 24
		service.FogStart = 60
		service.FogEnd = 420
		service.FogColor = Color3.fromRGB(176, 182, 196)
	end)

	State.shaderEffects = applyEffects(service)
	State.shaderOn = true
	if not ok then return false, "Lighting rejected a property" end
	return true, nil
end

function Shaders.revert()
	local service = lighting()
	local saved = State.lightingBackup
	State.shaderOn = false
	State.shaderEffects = nil
	if not service or not saved then return false end

	pcall(function()
		for key, value in pairs(saved.values or {}) do
			pcall(function() service[key] = value end)
		end
	end)

	for id, spec in pairs(EFFECTS) do
		local entry = (saved.effects or {})[id]
		if entry and entry.instance then
			for name, value in pairs(entry.props) do
				pcall(function() entry.instance[name] = value end)
			end
		else
			for _, child in ipairs(service:GetChildren()) do
				if child.ClassName == spec.class and child.Name == "Pixel" .. id then
					pcall(function() child:Destroy() end)
				end
			end
		end
	end

	State.lightingBackup = nil
	return true
end

function Shaders.toggle(on)
	if on then
		local ok, note = Shaders.apply()
		State.shaderOn = ok and true or false
		return ok, note
	end
	Shaders.revert()
	return true
end

function Shaders.intensity(level)
	if not State.shaderOn then return false, "shaders are off" end
	local service = lighting()
	if not service then return false, "no Lighting service" end
	local scale = tonumber(level) or 2
	local presets = { 0.55, 0.8, 1.0, 1.25, 1.55 }
	local factor = presets[math.floor(scale)] or 1
	for _, child in ipairs(service:GetChildren()) do
		if child.ClassName == "BloomEffect" and child.Name == "Pixelbloom" then
			pcall(function()
				child.Intensity = 0.85 * factor
				child.Size = 36 * factor
			end)
		elseif child.ClassName == "ColorCorrectionEffect" and child.Name == "Pixelcolor" then
			pcall(function()
				child.Contrast = 0.14 * factor
				child.Saturation = 0.18 * factor
			end)
		elseif child.ClassName == "DepthOfFieldEffect" and child.Name == "Pixeldof" then
			pcall(function()
				child.NearIntensity = 0.05 * factor
				child.FarIntensity = 0.12 * factor
			end)
		end
	end
	State.shaderLevel = math.floor(scale)
	return true, factor
end

-- Integrated FFlags editor (adapted from the standalone Pixel editor).
local function startPixelFlags(embeddedParent)
-- Pixel FFlags: based on the editor example supplied by the user.
-- Luau / Roblox client. Flag support depends on the runtime.
-- ===========================================================================
-- 0. environment
-- ===========================================================================

local Players           = game:GetService("Players")
local UserInputService  = game:GetService("UserInputService")
local HttpService       = game:GetService("HttpService")
local Lighting          = game:GetService("Lighting")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")
local StarterGui        = game:GetService("StarterGui")
local LocalPlayer       = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G

local function coreGui()
    local ok, gui = pcall(function() return gethui and gethui() end)
    if ok and gui then return gui end
    ok, gui = pcall(function() return game:GetService("CoreGui") end)
    if ok and gui then return gui end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local function makeInstance(class, props, parent)
    local object = Instance.new(class)
    for key, value in pairs(props or {}) do
        if key ~= "Parent" then
            pcall(function() object[key] = value end)
        end
    end
    if parent then object.Parent = parent end
    return object
end

local function notify(title, content, duration)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = title, Text = content, Duration = duration or 4,
        })
    end)
end

-- ===========================================================================
-- 1. flag engine
-- ===========================================================================

local PREFIXES = { "DFFlag", "DFInt", "DFString", "DFLog", "FFlag", "FInt", "FString", "FLog" }

local function helper(name)
    if env and type(env[name]) == "function" then return env[name] end
    if type(_G[name]) == "function" then return _G[name] end
    return nil
end

local setfflag = helper("setfflag")
local getfflag = helper("getfflag")

local FF = {
    canSet = setfflag ~= nil,
    canGet = getfflag ~= nil,
    orig = {},      -- name -> value the game had before we touched it
    key = {},       -- name -> the spelling that actually worked
    applied = {},   -- name -> normalised value we last set
    result = {},    -- name -> "ok" | "sent" | "reverted" | "fail" | "unknown"
    blocked = {},   -- name -> reason
    dirty = {},     -- names whose value drifted since we set it
}

-- Flags that are pointless or risky to set at runtime. qzxp shipped this as a
-- stub that always returned nil, so the check never did anything. It works now,
-- and the list is editable from the JSON config ("Blocklist": {...}).
FF.blocked = {
    DFIntTaskSchedulerTargetFps =
        "runtime FPS caps fight the render scheduler and can freeze the client",
    FFlagDebugTickAvgMeasurer =
        "measured per-frame timings; setting it live corrupts the average",
}

function FF.prefix(name)
    if type(name) ~= "string" then return nil end
    for _, prefix in ipairs(PREFIXES) do
        if name:sub(1, #prefix) == prefix and #name > #prefix then return prefix end
    end
    return nil
end

function FF.strip(name)
    local prefix = FF.prefix(name)
    return prefix and name:sub(#prefix + 1) or name
end

-- Canonical form for the flag's type. Returns nil when the value is unusable.
function FF.norm(name, value)
    local prefix = FF.prefix(name)
    if not prefix then return nil end
    local text = tostring(value)
    if prefix:find("Flag") then
        local lower = text:lower()
        if lower == "true" or lower == "1" then return "True" end
        if lower == "false" or lower == "0" then return "False" end
        return nil
    elseif prefix:find("Int") then
        local number = tonumber(text)
        if not number then return nil end
        return tostring(math.floor(number + 0.5))
    end
    return text
end

local function tryGet(name)
    if not FF.canGet then return nil end
    local ok, value = pcall(getfflag, name)
    if ok and value ~= nil then return tostring(value) end
    return nil
end

-- Reads a flag, resolving the prefix spelling the engine actually accepts.
function FF.get(name)
    local known = FF.key[name]
    if known then return tryGet(known), known end
    local value = tryGet(name)
    if value ~= nil then FF.key[name] = name return value, name end
    value = tryGet(FF.strip(name))
    if value ~= nil then FF.key[name] = FF.strip(name) return value, FF.strip(name) end
    return nil
end

local function same(a, b)
    return a ~= nil and b ~= nil and tostring(a):lower() == tostring(b):lower()
end

local function writeFlag(name, value)
    if not FF.canSet then return false, false, "executor has no setfflag" end
    if FF.blocked[name] then return false, false, "blocked: " .. FF.blocked[name] end
    local normalised = FF.norm(name, value)
    if normalised == nil then return false, false, "invalid value for this flag type" end

    local prefix = FF.prefix(name) or ""
    local candidates = { normalised }
    if prefix:find("Flag") then
        candidates[#candidates + 1] = normalised:lower()
        candidates[#candidates + 1] = normalised == "True"
    elseif prefix:find("Int") then
        candidates[#candidates + 1] = tonumber(normalised)
    end

    local names, seen = {}, {}
    for _, candidate in ipairs({ FF.key[name] or name, name, FF.strip(name) }) do
        if candidate and not seen[candidate] then
            seen[candidate] = true
            names[#names + 1] = candidate
        end
    end

    local accepted, matched = false, false
    for _, candidateName in ipairs(names) do
        for _, candidateValue in ipairs(candidates) do
            local okSet, ret = pcall(setfflag, candidateName, candidateValue)
            if okSet and ret ~= false then
                accepted = true
                FF.key[name] = FF.key[name] or candidateName
                if not FF.canGet then
                    -- no way to confirm; remember the spelling we used
                    break
                end
                local back = tryGet(candidateName)
                if back ~= nil and same(back, normalised) then
                    FF.key[name] = candidateName
                    matched = true
                    break
                end
            end
        end
        if matched or (accepted and not FF.canGet) then break end
    end
    return accepted, matched, nil
end

function FF.set(name, value)
    if not FF.canSet then FF.result[name] = "fail" return false end
    if FF.blocked[name] then FF.result[name] = "fail" return false end
    local normalised = FF.norm(name, value)
    if normalised == nil then FF.result[name] = "fail" return false end

    local before, known = FF.get(name)
    if FF.orig[name] == nil then FF.orig[name] = before or false end
    if known and not FF.key[name] then FF.key[name] = known end

    local accepted, matched = writeFlag(name, value)

    if matched then
        FF.result[name] = "ok"
    elseif accepted then
        FF.result[name] = FF.canGet and "reverted" or "sent"
    else
        FF.result[name] = (FF.canGet and before == nil) and "unknown" or "fail"
    end
    if accepted then FF.applied[name] = normalised end
    FF.dirty[name] = nil
    return matched or (accepted and not FF.canGet)
end

function FF.good(name)
    local result = FF.result[name]
    return result == "ok" or result == "sent"
end

-- Only restore values actually read before modification. Never invent defaults.
function FF.restore(name)
    local original = FF.orig[name]
    if original == nil or original == false then
        FF.result[name] = "restore unavailable"
        FF.applied[name] = nil
        FF.dirty[name] = nil
        return false
    end
    local accepted, matched = writeFlag(name, original)
    if not accepted then FF.result[name] = "restore failed" return false end
    FF.applied[name] = nil
    FF.dirty[name] = nil
    FF.orig[name] = nil
    FF.result[name] = matched and "restored" or "restore unverified"
    return matched
end

-- Checks the flags we set are still what we set. Returns how many drifted.
function FF.verify()
    local drifted = 0
    if not (FF.canSet and FF.canGet) then return 0 end
    FF.dirty = {}
    for name, value in pairs(FF.applied) do
        local current = FF.get(name)
        if current ~= nil and not same(current, value) then
            drifted += 1
            FF.dirty[name] = current
        end
    end
    return drifted
end

-- ===========================================================================
-- 2. config + persistence
-- ===========================================================================

local FOLDER, FILE = "PixelFFlags", "PixelFFlags/editor_v3.json"
local canFile = type(writefile) == "function"
    and type(readfile) == "function"
    and type(isfile) == "function"

local DEFAULT_VALUES = {
    Quality = 0,
    MSAA = "Auto",
    Textures = "Auto",
    Lighting = "Auto",
    GraySky = false,
    PauseVoxel = false,
    NoGrass = false,
    NoPostFx = false,
    NoShadows = false,
}

local Config = {
    version = 2,
    Enabled = false,
    V = {},
    Custom = {},
    Blocklist = {},
    ReapplySeconds = 2,
}
for key, value in pairs(DEFAULT_VALUES) do Config.V[key] = value end

local function loadConfig()
    if not canFile then return end
    local okFile, exists = pcall(isfile, FILE)
    if not okFile or not exists then return end
    local okRead, content = pcall(readfile, FILE)
    if not okRead or type(content) ~= "string" or content == "" then return end
    local okDecode, data = pcall(function() return HttpService:JSONDecode(content) end)
    if not okDecode or type(data) ~= "table" then return end

    -- Start disabled each session; user explicitly opts into applying saved flags.
    if type(data.ReapplySeconds) == "number" then
        Config.ReapplySeconds = math.clamp(data.ReapplySeconds, 1, 60)
    end
    if type(data.V) == "table" then
        for key, value in pairs(data.V) do
            if Config.V[key] ~= nil and type(value) == type(Config.V[key]) then
                Config.V[key] = value
            end
        end
    end
    if type(data.Custom) == "table" then
        local list = {}
        for _, entry in ipairs(data.Custom) do
            if type(entry) == "table" and type(entry.name) == "string"
                and FF.prefix(entry.name) then
                list[#list + 1] = {
                    name = entry.name,
                    value = tostring(entry.value or ""),
                    on = entry.on ~= false,
                }
            end
        end
        Config.Custom = list
    end
    if type(data.Blocklist) == "table" then
        for name, reason in pairs(data.Blocklist) do
            if type(name) == "string" and FF.prefix(name) then
                Config.Blocklist[name] = tostring(reason)
                FF.blocked[name] = tostring(reason)
            end
        end
    end
end

local function saveConfig()
    if not canFile then return end
    pcall(function()
        if type(isfolder) == "function" and type(makefolder) == "function" then
            local okFolder, has = pcall(isfolder, FOLDER)
            if okFolder and not has then pcall(makefolder, FOLDER) end
        end
        -- keep one backup so a bad write cannot lose the config
        if type(isfile) == "function" and type(readfile) == "function" then
            local okFile, exists = pcall(isfile, FILE)
            if okFile and exists then
                local okRead, previous = pcall(readfile, FILE)
                if okRead and type(previous) == "string" and type(writefile) == "function" then
                    pcall(writefile, FILE .. ".bak", previous)
                end
            end
        end
        writefile(FILE, HttpService:JSONEncode(Config))
    end)
end

loadConfig()

-- ===========================================================================
-- 3. which flags the current settings want
-- ===========================================================================

local MSAA = { ["1x"] = 1, ["2x"] = 2, ["4x"] = 4, ["8x"] = 8 }
local TEXTURES = { Low = 0, Medium = 1, High = 2, Max = 3 }

local Flags = {}

function Flags.wanted()
    local V, wanted = Config.V, {}
    if (tonumber(V.Quality) or 0) > 0 then
        wanted.DFIntDebugFRMQualityLevelOverride = V.Quality
    end
    if MSAA[V.MSAA] then wanted.FIntDebugForceMSAASamples = MSAA[V.MSAA] end
    if TEXTURES[V.Textures] then
        wanted.DFFlagTextureQualityOverrideEnabled = "True"
        wanted.DFIntTextureQualityOverride = TEXTURES[V.Textures]
        if V.Textures == "Low" then wanted.FIntDebugTextureManagerSkipMips = 2 end
    end
    if V.Lighting == "Voxel" then
        wanted.DFFlagDebugRenderForceTechnologyVoxel = "True"
    elseif V.Lighting == "Shadow" then
        wanted.FFlagDebugForceFutureIsBrightPhase2 = "True"
    elseif V.Lighting == "Future" then
        wanted.FFlagDebugForceFutureIsBrightPhase3 = "True"
    end
    if V.GraySky then wanted.FFlagDebugSkyGray = "True" end
    if V.PauseVoxel then wanted.DFFlagDebugPauseVoxelizer = "True" end
    if V.NoGrass then
        wanted.FIntFRMMinGrassDistance = 0
        wanted.FIntFRMMaxGrassDistance = 0
    end
    if V.NoPostFx then wanted.FFlagDisablePostFx = "True" end
    if V.NoShadows then wanted.FIntRenderShadowIntensity = 0 end

    for _, entry in ipairs(Config.Custom) do
        if entry.on and FF.prefix(entry.name) and not FF.blocked[entry.name] then
            wanted[entry.name] = entry.value
        end
    end
    return wanted
end

-- Applies everything and returns a count plus a per-flag status table, so the
-- UI can show which flags the engine actually accepted.
function Flags.applyAll()
    local wanted = Flags.wanted()

    -- anything we set before that is no longer wanted goes back
    local stale = {}
    for name in pairs(FF.applied) do
        if wanted[name] == nil then stale[#stale + 1] = name end
    end
    for _, name in ipairs(stale) do pcall(FF.restore, name) end

    local ok, fail, total, status = 0, 0, 0, {}
    for name, value in pairs(wanted) do
        total += 1
        local normalised = FF.norm(name, value)
        if FF.applied[name] ~= normalised or not FF.good(name) then
            FF.set(name, value)
        end
        local good = FF.good(name)
        status[name] = FF.result[name] or "unknown"
        if good then ok += 1 else fail += 1 end
    end
    Flags.lastStatus = status
    Flags.lastOk, Flags.lastFail, Flags.lastTotal = ok, fail, total
    return ok, fail, total, status
end

local refreshStatus
local queued = false
function Flags.changed()
    if queued then return end
    queued = true
    task.delay(0.15, function()
        queued = false
        saveConfig()
        if Config.Enabled then pcall(Flags.applyAll) end
        if refreshStatus then refreshStatus() end
    end)
end

function Flags.setEnabled(on)
    Config.Enabled = on == true
    saveConfig()
    if Config.Enabled then
        pcall(Flags.applyAll)
    else
        local names = {}
        for name in pairs(FF.applied) do names[#names + 1] = name end
        for _, name in ipairs(names) do pcall(FF.restore, name) end
    end
end

-- ===========================================================================
-- 4. UI toolkit
-- ===========================================================================

local Theme = {
    Bg = Color3.fromRGB(9, 9, 9),
    Panel = Color3.fromRGB(13, 13, 13),
    Row = Color3.fromRGB(19, 19, 19),
    Border = Color3.fromRGB(38, 38, 38),
    Text = Color3.fromRGB(236, 236, 236),
    Dim = Color3.fromRGB(150, 150, 150),
    Accent = Color3.fromRGB(255, 255, 255),
    Off = Color3.fromRGB(38, 38, 38),
    Good = Color3.fromRGB(232, 232, 232),
    Bad = Color3.fromRGB(198, 198, 198),
}

local Font = Enum.Font.BuilderSans
local FontMedium = Enum.Font.BuilderSansMedium
local FontBold = Enum.Font.BuilderSansBold

local function corner(object, radius)
    makeInstance("UICorner", { CornerRadius = UDim.new(0, radius or 6) }, object)
    return object
end

local function stroke(object, colour, transparency)
    makeInstance("UIStroke", {
        Color = colour or Theme.Border,
        Thickness = 1,
        Transparency = transparency or 0.4,
    }, object)
    return object
end

local function tween(object, info, goal)
    pcall(function()
        TweenService:Create(object, info, goal):Play()
    end)
end

local TweenFast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- ---------------------------------------------------------------- window --

local externalConnections = {}
local gui = makeInstance("Frame", {
    Name = "PixelFFlagsEmbedded", Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
}, embeddedParent)
local window = makeInstance("Frame", {
    Name = "Window", Size = UDim2.new(1, -20, 1, -20),
    Position = UDim2.fromOffset(10, 10), BackgroundColor3 = Theme.Bg,
    BorderSizePixel = 0, Active = true,
}, gui)
-- The editor is a page in the main window, not a second nested window.
window.BackgroundTransparency = 1

local scroll = makeInstance("ScrollingFrame", {
    Size = UDim2.new(1, -8, 1, 0),
    Position = UDim2.fromOffset(0, 0),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 4,
    ScrollBarImageColor3 = Theme.Border,
    CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, window)
makeInstance("UIListLayout", {
    Padding = UDim.new(0, 8),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, scroll)
local order = 0
local function nextOrder() order += 1 return order end

-- --------------------------------------------------------------- section --

local function addSection(title)
    local section = makeInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
        LayoutOrder = nextOrder(),
    }, scroll)
    corner(section, 8)
    stroke(section, Theme.Border, 0)

    makeInstance("TextLabel", {
        Size = UDim2.new(1, -20, 0, 26),
        Position = UDim2.fromOffset(10, 4),
        BackgroundTransparency = 1,
        Font = FontBold,
        TextSize = 11,
        TextColor3 = Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title:upper(),
    }, section)

    local body = makeInstance("Frame", {
        Size = UDim2.new(1, -12, 0, 0),
        Position = UDim2.fromOffset(6, 30),
        BackgroundTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.Y,
    }, section)
    makeInstance("UIListLayout", { Padding = UDim.new(0, 2) }, body)
    local count = 0
    return {
        frame = section,
        body = body,
        row = function() count += 1 return count end,
        rows = count,
    }
end

local function addRow(section, height)
    local row = makeInstance("Frame", {
        Size = UDim2.new(1, 0, 0, height or 32),
        BackgroundColor3 = Theme.Row,
        BorderSizePixel = 0,
        LayoutOrder = section.row(),
    }, section.body)
    corner(row, 6)
    return row
end

local function addLabel(section, text, colour)
    local row = addRow(section, 30)
    local label = makeInstance("TextLabel", {
        Size = UDim2.new(1, -16, 1, 0),
        Position = UDim2.fromOffset(8, 0),
        BackgroundTransparency = 1,
        Font = Font,
        TextSize = 11,
        TextColor3 = colour or Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        Text = text,
    }, row)
    return label
end

-- --------------------------------------------------------------- toggle --

local function addToggle(section, title, initial, callback)
    local row = addRow(section, 34)
    local label = makeInstance("TextLabel", {
        Size = UDim2.new(1, -70, 1, 0),
        Position = UDim2.fromOffset(10, 0),
        BackgroundTransparency = 1,
        Font = Font,
        TextSize = 12,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
    }, row)

    local track = makeInstance("Frame", {
        Size = UDim2.fromOffset(36, 20),
        Position = UDim2.new(1, -46, 0.5, -10),
        BackgroundColor3 = Theme.Off,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, row)
    corner(track, 10)
    local knob = makeInstance("Frame", {
        Size = UDim2.fromOffset(16, 16),
        Position = UDim2.new(0, 2, 0.5, -8),
        BackgroundColor3 = Theme.Text,
        BorderSizePixel = 0,
    }, track)
    corner(knob, 8)

    local state = initial == true
    local function paint(on, animate)
        track.BackgroundColor3 = on and Theme.Accent or Theme.Off
        knob.BackgroundColor3 = on and Theme.Bg or Theme.Text
        local goal = on and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
        if animate then tween(knob, TweenFast, { Position = goal }) else knob.Position = goal end
    end
    paint(state, false)

    local button = makeInstance("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
    }, row)
    button.MouseButton1Click:Connect(function()
        state = not state
        paint(state, true)
        callback(state)
    end)
    return row
end

-- --------------------------------------------------------------- slider --

local function addSlider(section, title, minimum, maximum, initial, callback)
    local row = addRow(section, 44)
    local label = makeInstance("TextLabel", {
        Size = UDim2.new(1, -60, 0, 20),
        Position = UDim2.fromOffset(10, 2),
        BackgroundTransparency = 1,
        Font = Font,
        TextSize = 12,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
    }, row)
    local valueLabel = makeInstance("TextLabel", {
        Size = UDim2.fromOffset(50, 20),
        Position = UDim2.new(1, -56, 0, 2),
        BackgroundTransparency = 1,
        Font = FontMedium,
        TextSize = 12,
        TextColor3 = Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = tostring(initial),
    }, row)

    local bar = makeInstance("Frame", {
        Size = UDim2.new(1, -20, 0, 6),
        Position = UDim2.fromOffset(10, 30),
        BackgroundColor3 = Theme.Off,
        BorderSizePixel = 0,
    }, row)
    corner(bar, 3)
    local fill = makeInstance("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Theme.Accent,
        BorderSizePixel = 0,
    }, bar)
    corner(fill, 3)

    local value = initial
    local function paint()
        local alpha = 0
        if maximum > minimum then alpha = (value - minimum) / (maximum - minimum) end
        fill.Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1)
        valueLabel.Text = tostring(value)
    end
    paint()

    local button = makeInstance("TextButton", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
    }, row)
    local function fromInput(input)
        local alpha = (input.Position.X - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1)
        alpha = math.clamp(alpha, 0, 1)
        return math.floor(minimum + alpha * (maximum - minimum) + 0.5)
    end
    button.MouseButton1Click:Connect(function()
        return
    end)
    local dragging = false
    button.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            value = fromInput(input)
            paint()
            callback(value)
        end
    end)
    table.insert(externalConnections, UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end))
    table.insert(externalConnections, UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement then
            value = fromInput(input)
            paint()
            callback(value)
        end
    end))
    return row
end

-- ------------------------------------------------------------- dropdown --

local function addDropdown(section, title, options, initial, callback)
    local row = addRow(section, 34)
    local open = false
    local label = makeInstance("TextLabel", {
        Size = UDim2.new(1, -130, 1, 0),
        Position = UDim2.fromOffset(10, 0),
        BackgroundTransparency = 1,
        Font = Font,
        TextSize = 12,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
    }, row)

    local value = initial
    local current = makeInstance("TextButton", {
        Size = UDim2.fromOffset(110, 24),
        Position = UDim2.new(1, -120, 0.5, -12),
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
        Font = FontMedium,
        TextSize = 11,
        TextColor3 = Theme.Text,
        Text = tostring(initial),
        AutoButtonColor = false,
    }, row)
    corner(current, 6)
    stroke(current, Theme.Border, 0.4)

    local list = makeInstance("Frame", {
        Size = UDim2.new(1, -20, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Position = UDim2.fromOffset(10, 34),
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
        Visible = false,
    }, row)
    corner(list, 6)
    stroke(list, Theme.Border, 0.3)
    makeInstance("UIListLayout", { Padding = UDim.new(0, 2) }, list)
    makeInstance("UIPadding", {
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 4),
    }, list)

    local function setOpen(want)
        open = want
        list.Visible = open
        if open then
            list.Parent = window
            list.Position = UDim2.fromOffset(
                current.AbsolutePosition.X - window.AbsolutePosition.X,
                current.AbsolutePosition.Y - window.AbsolutePosition.Y + 26
            )
            list.Size = UDim2.fromOffset(110, 0)
            list.ZIndex = 50
        else
            list.Parent = row
            list.Position = UDim2.fromOffset(10, 34)
            list.Size = UDim2.new(1, -20, 0, 0)
        end
    end

    for _, option in ipairs(options) do
        local item = makeInstance("TextButton", {
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundColor3 = Theme.Row,
            BorderSizePixel = 0,
            Font = Font,
            TextSize = 11,
            TextColor3 = Theme.Text,
            Text = tostring(option),
            AutoButtonColor = false,
        }, list)
        item.MouseButton1Click:Connect(function()
            value = option
            current.Text = tostring(option)
            setOpen(false)
            callback(option)
        end)
    end

    current.MouseButton1Click:Connect(function() setOpen(not open) end)
    return row
end

-- -------------------------------------------------------------- textbox --

local function addTextBox(section, placeholder, initial, commit, height)
    local row = addRow(section, height or 32)
    makeInstance("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
    }, row)
    local box = makeInstance("TextBox", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Font = Font,
        TextSize = 11,
        TextColor3 = Theme.Text,
        PlaceholderText = placeholder,
        PlaceholderColor3 = Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
        MultiLine = (height or 32) > 40,
        TextWrapped = true,
        Text = initial or "",
    }, row)
    box.FocusLost:Connect(function()
        commit(box.Text or "", box)
    end)
    return box
end

-- ===========================================================================
-- 5. the actual panel
-- ===========================================================================

local V = Config.V

local masterSection = addSection("Master")
local masterRow = addToggle(masterSection, "FFlags enabled", Config.Enabled, function(on)
    Flags.setEnabled(on)
    if refreshStatus then refreshStatus() end
    notify("Pixel FFlags", on and "Apply requested; see diagnostics" or "Disabled; unknown originals cannot be restored", 2)
end)
local statusLabel = addLabel(masterSection, "", Theme.Dim)

refreshStatus = function()
    local ok, fail = Flags.lastOk or 0, Flags.lastFail or 0
    if not Config.Enabled then
        statusLabel.Text = "Disabled. Only known original values can be restored."
        statusLabel.TextColor3 = Theme.Dim
        return
    end
    if not FF.canSet then
        statusLabel.Text = "This executor has no setfflag - nothing can be applied"
        statusLabel.TextColor3 = Theme.Bad
        return
    end
    local text = string.format(FF.canGet and "%d verified" or "%d sent (unverified)", ok)
    if fail > 0 then text ..= string.format(", %d not taken by the engine", fail) end
    if not FF.canGet then text ..= " (no getfflag, cannot verify)" end
    statusLabel.Text = text
    statusLabel.TextColor3 = fail > 0 and Theme.Bad or Theme.Good
end

local qualitySection = addSection("Quality")
addSlider(qualitySection, "Graphics level (0 = game default)", 0, 21, V.Quality, function(value)
    V.Quality = value
    Flags.changed()
end)
addDropdown(qualitySection, "Anti-aliasing", { "Auto", "1x", "2x", "4x", "8x" }, V.MSAA, function(value)
    V.MSAA = value
    Flags.changed()
end)
addDropdown(qualitySection, "Textures", { "Auto", "Low", "Medium", "High", "Max" }, V.Textures, function(value)
    V.Textures = value
    Flags.changed()
end)

local lightingSection = addSection("Lighting & world")
addDropdown(lightingSection, "Lighting technology", { "Auto", "Voxel", "Shadow", "Future" },
    V.Lighting, function(value)
        V.Lighting = value
        Flags.changed()
    end)
addToggle(lightingSection, "No shadows", V.NoShadows, function(on) V.NoShadows = on Flags.changed() end)
addToggle(lightingSection, "No post effects", V.NoPostFx, function(on) V.NoPostFx = on Flags.changed() end)
addToggle(lightingSection, "Gray sky", V.GraySky, function(on) V.GraySky = on Flags.changed() end)
addToggle(lightingSection, "Freeze voxel lighting", V.PauseVoxel, function(on) V.PauseVoxel = on Flags.changed() end)
addToggle(lightingSection, "No grass", V.NoGrass, function(on) V.NoGrass = on Flags.changed() end)

-- The avatar changer's existing shader system is intentionally unchanged.
addLabel(lightingSection, "Some flags can affect the existing shaders; changes are client dependent.", Theme.Dim)

-- ------------------------------------------------------------ custom list --

local customSection = addSection("Custom flags")
local customList = makeInstance("Frame", {
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
    LayoutOrder = customSection.row(),
}, customSection.body)
makeInstance("UIListLayout", { Padding = UDim.new(0, 2) }, customList)

local function addCustomRow(entry)
    local row = makeInstance("Frame", {
        Size = UDim2.new(1, 0, 0, 32),
        BackgroundColor3 = Theme.Row,
        BorderSizePixel = 0,
    }, customList)
    corner(row, 6)

    local nameBox = makeInstance("TextBox", {
        Size = UDim2.new(1, -180, 1, 0),
        Position = UDim2.fromOffset(8, 0),
        BackgroundTransparency = 1,
        Font = Font,
        TextSize = 11,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
        Text = entry.name,
    }, row)

    local valueBox = makeInstance("TextBox", {
        Size = UDim2.fromOffset(56, 22),
        Position = UDim2.new(1, -104, 0.5, -11),
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
        Font = FontMedium,
        TextSize = 10,
        TextColor3 = Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Center,
        ClearTextOnFocus = false,
        Text = entry.value,
    }, row)
    corner(valueBox, 5)

    local track = makeInstance("Frame", {
        Size = UDim2.fromOffset(32, 18),
        Position = UDim2.new(1, -44, 0.5, -9),
        BackgroundColor3 = entry.on and Theme.Accent or Theme.Off,
        BorderSizePixel = 0,
    }, row)
    corner(track, 9)
    local knob = makeInstance("Frame", {
        Size = UDim2.fromOffset(14, 14),
        Position = entry.on and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7),
        BackgroundColor3 = entry.on and Theme.Bg or Theme.Text,
        BorderSizePixel = 0,
    }, track)
    corner(knob, 7)

    local click = makeInstance("TextButton", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
    }, track)
    click.MouseButton1Click:Connect(function()
        entry.on = not entry.on
        track.BackgroundColor3 = entry.on and Theme.Accent or Theme.Off
        knob.BackgroundColor3 = entry.on and Theme.Bg or Theme.Text
        knob.Position = entry.on and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
        if entry.on then
            if Config.Enabled then pcall(FF.set, entry.name, entry.value) end
        else
            pcall(FF.restore, entry.name)
        end
        Flags.changed()
        refreshStatus()
    end)

    nameBox.FocusLost:Connect(function()
        local newName = (nameBox.Text or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub('"', "")
        if newName == "" or not FF.prefix(newName) then
            nameBox.Text = entry.name
            notify("Custom flag", "A prefix is required (FFlag/DFInt/...)", 3)
            return
        end
        if newName ~= entry.name then
            if Config.Enabled then pcall(FF.restore, entry.name) end
            entry.name = newName
            if Config.Enabled then pcall(FF.set, entry.name, entry.value) end
            Flags.changed()
            refreshStatus()
        end
    end)

    valueBox.FocusLost:Connect(function()
        local newValue = (valueBox.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if newValue == "" then newValue = "True" end
        local normalised = FF.norm(entry.name, newValue)
        if normalised == nil then
            valueBox.Text = entry.value
            notify("Custom flag", "Invalid value for this flag type", 3)
            return
        end
        entry.value = normalised
        valueBox.Text = normalised
        if Config.Enabled and entry.on then pcall(FF.set, entry.name, normalised) end
        Flags.changed()
        refreshStatus()
    end)
end

local function rebuildCustom()
    for _, child in ipairs(customList:GetChildren()) do
        if child:IsA("GuiObject") then child:Destroy() end
    end
    if #Config.Custom == 0 then
        local empty = makeInstance("Frame", {
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1,
        }, customList)
        makeInstance("TextLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Font = Font,
            TextSize = 11,
            TextColor3 = Theme.Dim,
            Text = "No custom flags yet - add one below",
        }, empty)
        return
    end
    for _, entry in ipairs(Config.Custom) do addCustomRow(entry) end
end

do
    local row = addRow(customSection, 34)
    local nameBox = makeInstance("TextBox", {
        Size = UDim2.new(1, -180, 1, 0),
        Position = UDim2.fromOffset(8, 0),
        BackgroundTransparency = 1,
        Font = Font,
        TextSize = 11,
        TextColor3 = Theme.Text,
        PlaceholderText = "FFlagDebugSkyGray",
        PlaceholderColor3 = Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
    }, row)
    local valueBox = makeInstance("TextBox", {
        Size = UDim2.fromOffset(56, 22),
        Position = UDim2.new(1, -104, 0.5, -11),
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
        Font = FontMedium,
        TextSize = 10,
        TextColor3 = Theme.Dim,
        PlaceholderText = "value",
        PlaceholderColor3 = Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Center,
        ClearTextOnFocus = false,
    }, row)
    corner(valueBox, 5)
    local addButton = makeInstance("TextButton", {
        Size = UDim2.fromOffset(32, 22),
        Position = UDim2.new(1, -44, 0.5, -11),
        BackgroundColor3 = Theme.Accent,
        BorderSizePixel = 0,
        Font = FontBold,
        TextSize = 14,
        TextColor3 = Theme.Bg,
        Text = "+",
        AutoButtonColor = false,
    }, row)
    corner(addButton, 5)

    addButton.MouseButton1Click:Connect(function()
        local name = (nameBox.Text or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub('"', "")
        local value = (valueBox.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then
            notify("Custom flag", "Enter a flag name", 3)
            return
        end
        if not FF.prefix(name) then
            notify("Custom flag", "Needs a prefix (FFlag/DFInt/DFString/...)", 3)
            return
        end
        if FF.blocked[name] then
            notify("Custom flag", "Blocked: " .. FF.blocked[name], 4)
            return
        end
        local normalised = FF.norm(name, value == "" and "True" or value)
        if normalised == nil then
            notify("Custom flag", "Invalid value for this flag type", 3)
            return
        end
        for _, entry in ipairs(Config.Custom) do
            if entry.name == name then
                entry.value = normalised
                entry.on = true
                nameBox.Text = ""
                valueBox.Text = ""
                rebuildCustom()
                Flags.changed()
                refreshStatus()
                return
            end
        end
        table.insert(Config.Custom, { name = name, value = normalised, on = true })
        nameBox.Text = ""
        valueBox.Text = ""
        rebuildCustom()
        Flags.changed()
        refreshStatus()
    end)
end
rebuildCustom()

-- ------------------------------------------------------- import / export --

local ioSection = addSection("Import / export")
local jsonBox = addTextBox(ioSection, '{"FFlagDebugSkyGray":"True"}', "", function() end, 96)

do
    local row = addRow(ioSection, 36)
    local function button(text, x, colour, textColour, onClick)
        local buttonObject = makeInstance("TextButton", {
            Size = UDim2.new(0.333, -6, 0, 26),
            Position = UDim2.new(x, 2, 0.5, -13),
            BackgroundColor3 = colour,
            BorderSizePixel = 0,
            Font = FontBold,
            TextSize = 11,
            TextColor3 = textColour,
            Text = text,
            AutoButtonColor = false,
        }, row)
        corner(buttonObject, 5)
        buttonObject.MouseButton1Click:Connect(onClick)
        return buttonObject
    end

    button("Import", 0, Theme.Accent, Theme.Bg, function()
        local text = jsonBox.Text or ""
        if text == "" then
            notify("Import", "Paste JSON first", 3)
            return
        end
        local ok, data = pcall(function() return HttpService:JSONDecode(text) end)
        if not ok or type(data) ~= "table" then
            notify("Import", "Not valid JSON", 4)
            return
        end
        local added, blocked, bad = 0, 0, 0
        for key, value in pairs(data) do
            if type(key) == "string" and FF.prefix(key) then
                if FF.blocked[key] then
                    blocked += 1
                else
                    local asText = type(value) == "boolean" and (value and "True" or "False")
                        or tostring(value)
                    local normalised = FF.norm(key, asText)
                    if normalised then
                        local found = false
                        for _, entry in ipairs(Config.Custom) do
                            if entry.name == key then
                                entry.value = normalised
                                entry.on = true
                                found = true
                            end
                        end
                        if not found then
                            table.insert(Config.Custom, { name = key, value = normalised, on = true })
                        end
                        added += 1
                    else
                        bad += 1
                    end
                end
            else
                bad += 1
            end
        end
        rebuildCustom()
        Flags.changed()
        refreshStatus()
        notify("Import", string.format("%d added, %d blocked, %d skipped", added, blocked, bad), 5)
    end)

    button("Export", 0.333, Theme.Row, Theme.Text, function()
        -- exports what is actually applied, not what we hoped to apply
        local out = {}
        for name in pairs(FF.applied) do
            local current = FF.get(name)
            out[name] = current or FF.applied[name]
        end
        if next(out) == nil then
            for name, value in pairs(Flags.wanted()) do
                out[name] = FF.norm(name, value) or tostring(value)
            end
        end
        local ok, json = pcall(function() return HttpService:JSONEncode(out) end)
        if not ok then return end
        jsonBox.Text = json
        if type(setclipboard) == "function" then
            pcall(setclipboard, json)
            notify("Export", string.format("%d flags copied", (function()
                local n = 0
                for _ in pairs(out) do n += 1 end
                return n
            end)()), 3)
        else
            notify("Export", "No setclipboard - JSON is in the box", 4)
        end
    end)

    button("Clear", 0.666, Theme.Row, Theme.Text, function()
        Config.Custom = {}
        rebuildCustom()
        Flags.changed()
        refreshStatus()
        notify("Pixel FFlags", "Custom flags removed", 3)
    end)
end

-- ---------------------------------------------------------- diagnostics --

local diagSection = addSection("Diagnostics")
local diagLabel = addLabel(diagSection, "", Theme.Dim)

local function refreshDiagnostics()
    local lines = {
        "setfflag: " .. (FF.canSet and "yes" or "NO"),
        "getfflag: " .. (FF.canGet and "yes" or "NO"),
        string.format("applied: %d", (function()
            local n = 0
            for _ in pairs(FF.applied) do n += 1 end
            return n
        end)()),
        "config file: " .. (canFile and FILE or "unavailable"),
        string.format("executor: %s",
            tostring((function()
                local ok, name = pcall(function() return identifyexecutor and identifyexecutor() end)
                return ok and name or "unknown"
            end)())),
    }
    diagLabel.Text = table.concat(lines, "\n")
end
refreshDiagnostics()

do
    local row = addRow(diagSection, 36)
    local function smallButton(text, x, onClick)
        local buttonObject = makeInstance("TextButton", {
            Size = UDim2.new(0.5, -6, 0, 26),
            Position = UDim2.new(x, 2, 0.5, -13),
            BackgroundColor3 = Theme.Row,
            BorderSizePixel = 0,
            Font = FontBold,
            TextSize = 11,
            TextColor3 = Theme.Text,
            Text = text,
            AutoButtonColor = false,
        }, row)
        corner(buttonObject, 5)
        buttonObject.MouseButton1Click:Connect(onClick)
        return buttonObject
    end

    smallButton("Verify now", 0, function()
        local drifted = FF.verify()
        if not FF.canGet then
            notify("Verify", "getfflag unavailable; cannot verify", 3)
        elseif drifted > 0 then
            notify("Verify", string.format("%d flag(s) drifted", drifted), 3)
        else
            notify("Verify", "No readable drift detected", 3)
        end
        refreshStatus()
    end)

    smallButton("Restore all", 0.5, function()
        local names = {}
        for name in pairs(FF.applied) do names[#names + 1] = name end
        for _, name in ipairs(names) do pcall(FF.restore, name) end
        notify("Restore", "Restored where originals were readable; other values are unknown", 4)
        refreshStatus()
    end)
end

-- ===========================================================================
-- 6. lifecycle
-- ===========================================================================

local stopped = false

task.delay(1.5, function()
    if stopped then return end
    if not Config.Enabled then
        refreshStatus()
        return
    end
    local ok, fail, total = Flags.applyAll()
    refreshStatus()
    if total > 0 then
        notify("Pixel FFlags", string.format("%d applied%s", ok,
            fail > 0 and (", " .. fail .. " not taken") or ""), 4)
    end
end)

local API = {}
function API.get(name) return FF.get(name) end
function API.set(name, value) return FF.set(name, value) end
function API.restore(name) return FF.restore(name) end
function API.apply() return Flags.applyAll() end
function API.verify() return FF.verify() end
function API.destroy()
    stopped = true
    for _, connection in ipairs(externalConnections) do connection:Disconnect() end
    table.clear(externalConnections)
    local names = {}
    for name in pairs(FF.applied) do names[#names + 1] = name end
    for _, name in ipairs(names) do pcall(FF.restore, name) end
    pcall(function() gui:Destroy() end)
end
function API.state()
    return {
        enabled = Config.Enabled,
        applied = FF.applied,
        results = FF.result,
        originals = FF.orig,
        canSet = FF.canSet,
        canGet = FF.canGet,
        lastOk = Flags.lastOk,
        lastFail = Flags.lastFail,
        lastTotal = Flags.lastTotal,
    }
end

return API


end

-- ==========================================================================
-- 11. INTERFACE - window, tabs and every control
-- ==========================================================================
local GUI = {}

do
	local FONT       = Enum.Font.BuilderSans
	local FONT_BOLD  = Enum.Font.BuilderSansBold
	local FONT_MED   = Enum.Font.BuilderSansMedium

	local INK      = Color3.fromRGB(255, 255, 255)
	local DEEP     = Color3.fromRGB(0, 0, 0)
	local TEXT     = Color3.fromRGB(236, 236, 236)
	local SUB      = Color3.fromRGB(150, 150, 150)
	local MUTED    = Color3.fromRGB(104, 104, 104)
	local HAIRLINE = Color3.fromRGB(38, 38, 38)

	local C = {
		bg        = Color3.fromRGB(9, 9, 9),
		panel     = Color3.fromRGB(13, 13, 13),
		card      = Color3.fromRGB(19, 19, 19),
		cardHover = Color3.fromRGB(28, 28, 28),
		stroke    = HAIRLINE,
		accent    = INK,
		text      = TEXT,
		sub       = SUB,
		muted     = MUTED,
		ink       = INK,
		deep      = DEEP,
		happy     = Color3.fromRGB(232, 232, 232),
	}

	local KIND_COLOR = {
		ok = TEXT,
		err = Color3.fromRGB(238, 238, 238),
		warn = Color3.fromRGB(198, 198, 198),
		info = SUB,
	}

	local W, H = 840, 540
	local TOPBAR = 38
	local TABBAR = 30

	local TABS = { "Catalog", "Items", "Preview", "Saved", "Spoofer", "Wear ID", "Look", "Config", "FFlags" }

	local V = {}
	local cells = {}
	local switchesArmed = false
	local deferredSwitches = {}

	local DEFAULT_HIDE_KEY = Enum.KeyCode.RightShift
	local keyListening = false

	local function keyName(keyCode)
		if not keyCode then return "unbound" end
		local ok, name = pcall(function() return keyCode.Name end)
		if ok and name then return name end
		return "bound"
	end

	local function resolveKeyCode(value)
		if value == nil then return nil end
		local ok, keyCode = pcall(function() return Enum.KeyCode[value] end)
		if ok and keyCode then return keyCode end
		return nil
	end

	local function activeHideKey()
		return resolveKeyCode(State.hideKey) or DEFAULT_HIDE_KEY
	end

	local function isTyping()
		local ok, focused = pcall(function() return UIS:GetFocusedTextBox() end)
		return ok and focused ~= nil
	end

	local TEXT_LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	local function keyCapturesText(keyCode)
		local ok, name = pcall(function() return keyCode.Name end)
		if not ok or type(name) ~= "string" then return false end
		if #name == 1 and TEXT_LETTERS:find(name, 1, true) then return true end
		if name:match("^%d$") then return true end
		if name:match("^Keypad") or name:match("^D+$") then return true end
		if name == "Backspace" or name == "Return" or name == "Space" then return true end
		return false
	end
	local toastHost
	local tabs = {}
	local activeTab = 1
	local wearById

	local function create(className, props, parent)
		return Util.create(className, props, parent)
	end

	local function corner(inst, radius) return Util.corner(inst, radius) end
	local function stroke(inst, color, thickness, transparency)
		return Util.stroke(inst, color or C.stroke, thickness or 1, transparency)
	end

	local function hover(button, base, over)
		base = base or C.card
		over = over or C.cardHover
		button.MouseEnter:Connect(function()
			if isBuried(button) then return end
			button.BackgroundColor3 = over
		end)
		button.MouseLeave:Connect(function()
			if isBuried(button) then return end
			button.BackgroundColor3 = base
		end)
	end

	local function label(parent, props)
		props.BackgroundTransparency = 1
		props.Font = props.Font or FONT
		props.TextColor3 = props.TextColor3 or C.text
		return create("TextLabel", props, parent)
	end

	local function tracking(text)
		return string.upper(text)
	end

	local function applyHideKey(keyCode)
		State.hideKey = keyName(keyCode)
		Config.save()
		if V.keyPill then V.keyPill.Text = tracking(State.hideKey) end
		return State.hideKey
		end

	local function sectionHead(parent, text, x, y, width)
		label(parent, {
			Size = UDim2.new(0, width or 120, 0, 12),
			Position = UDim2.new(0, x, 0, y),
			Text = tracking(text),
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
	end

	local function rule(parent, x, y, width)
		local size
		if type(width) == "number" and width > 0 then
			size = UDim2.new(0, width, 0, 1)
		else
			size = UDim2.new(1, -2 * (tonumber(x) or 0), 0, 1)
		end
		return create("Frame", {
			Size = size,
			Position = UDim2.new(0, x, 0, y),
			BackgroundColor3 = HAIRLINE,
			BorderSizePixel = 0,
		}, parent)
	end

	local function textField(parent, props)
		local box = create("TextBox", {
			Size = props.Size,
			Position = props.Position,
			BackgroundColor3 = props.BackgroundColor3 or C.card,
			Text = props.Text or "",
			PlaceholderText = props.PlaceholderText or "",
			PlaceholderColor3 = C.muted,
			Font = FONT,
			TextSize = props.TextSize or 11,
			TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left,
			ClearTextOnFocus = false,
		}, parent)
		corner(box, 6)
		local boxStroke = stroke(box)
		create("UIPadding", { PaddingLeft = UDim.new(0, 9) }, box)
		box.Focused:Connect(function()
			if isBuried(box) then return end
			boxStroke.Color = INK
			box.BackgroundColor3 = C.cardHover
		end)
		box.FocusLost:Connect(function()
			if isBuried(box) then return end
			boxStroke.Color = HAIRLINE
			box.BackgroundColor3 = C.card
		end)
		return box, boxStroke
	end

	local function solidButton(parent, props)
		local button = create("TextButton", {
			Size = props.Size,
			Position = props.Position,
			BackgroundColor3 = props.primary and INK or C.card,
			Text = props.Text or "",
			Font = FONT_BOLD,
			TextSize = props.TextSize or 10,
			TextColor3 = props.primary and DEEP or C.sub,
			AutoButtonColor = false,
		}, parent)
		corner(button, props.radius or 6)
		if not props.primary then stroke(button) end

		if props.primary then
			button.MouseEnter:Connect(function()
				button.BackgroundColor3 = Color3.fromRGB(214, 214, 214)
			end)
			button.MouseLeave:Connect(function()
				button.BackgroundColor3 = INK
			end)
		else
			button.MouseEnter:Connect(function()
				button.BackgroundColor3 = C.cardHover
				button.TextColor3 = TEXT
			end)
			button.MouseLeave:Connect(function()
				button.BackgroundColor3 = C.card
				button.TextColor3 = C.sub
			end)
		end
		return button
	end

	local function makeToggle(parent, position, title, description, initial, callback, width)
		local row = create("TextButton", {
			Size = width or UDim2.new(1, -24, 0, 44),
			Position = position,
			BackgroundColor3 = C.card,
			Text = "",
			AutoButtonColor = false,
		}, parent)
		corner(row, 6)
		stroke(row)

		label(row, {
			Size = UDim2.new(1, -74, 0, 15),
			Position = UDim2.new(0, 12, 0, 7),
			Text = title,
			Font = FONT_MED,
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		label(row, {
			Size = UDim2.new(1, -74, 0, 12),
			Position = UDim2.new(0, 12, 0, 24),
			Text = description,
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local track = create("Frame", {
			Size = UDim2.new(0, 34, 0, 18),
			Position = UDim2.new(1, -46, 0, 13),
			BackgroundColor3 = C.cardHover,
			BorderSizePixel = 0,
		}, row)
		corner(track, 9)
		stroke(track)

		local knob = create("Frame", {
			Size = UDim2.new(0, 12, 0, 12),
			Position = UDim2.new(0, 3, 0, 3),
			BackgroundColor3 = MUTED,
			BorderSizePixel = 0,
		}, track)
		corner(knob, 6)

		local on = initial and true or false
		local control = {}
		if not switchesArmed then
			table.insert(deferredSwitches, function() control.Set(initial and true or false) end)
		end

		local function render(instant)
			local goal = { Position = on and UDim2.new(0, 19, 0, 3) or UDim2.new(0, 3, 0, 3) }
			local knobColor = on and INK or MUTED
			local trackColor = on and Color3.fromRGB(46, 46, 46) or C.cardHover
			if instant then
				knob.Position = goal.Position
				knob.BackgroundColor3 = knobColor
				track.BackgroundColor3 = trackColor
			else
				TweenService:Create(knob, TweenInfo.new(0.16), { Position = goal.Position, BackgroundColor3 = knobColor }):Play()
				TweenService:Create(track, TweenInfo.new(0.16), { BackgroundColor3 = trackColor }):Play()
			end
		end

		function control.Set(value)
			on = value and true or false
			render(true)
		end

		function control.Get()
			return on
		end

		render(true)
		row.MouseButton1Click:Connect(function()
			if isBuried(row) then return end
			if control.Busy then return end
			if not switchesArmed then
				on = not on
				render(false)
				return
			end
			local previous = on
			on = not on
			render(false)
			local ok, err = pcall(callback, on)
			if not ok then
				on = previous
				render(true)
				GUI.setStatus("That switch could not be changed: " .. tostring(err), "err")
			end
		end)
		return control
	end

	local function buildToast()
		toastHost = create("Frame", {
			Size = UDim2.new(0, 280, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Position = UDim2.new(1, -14, 1, -14),
			AnchorPoint = Vector2.new(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 40,
		}, V.main)
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Bottom,
		}, toastHost)
	end

	function GUI.toast(message, kind)
		if not toastHost then return end
		kind = kind or "info"
		local tone = KIND_COLOR[kind] or SUB

		local toast = create("Frame", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Color3.fromRGB(16, 16, 16),
			BorderSizePixel = 0,
			BackgroundTransparency = 1,
			ZIndex = 41,
		}, toastHost)
		corner(toast, 6)
		local toastStroke = stroke(toast, HAIRLINE, 1, 1)

		local bar = create("Frame", {
			Size = UDim2.new(0, 2, 1, -14),
			Position = UDim2.new(0, 8, 0, 7),
			BackgroundColor3 = tone,
			BorderSizePixel = 0,
			BackgroundTransparency = 1,
			ZIndex = 42,
		}, toast)
		corner(bar, 1)

		local body = label(toast, {
			Size = UDim2.new(1, -28, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Position = UDim2.new(0, 19, 0, 8),
			Text = tostring(message),
			TextSize = 12,
			TextColor3 = TEXT,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextTransparency = 1,
			ZIndex = 42,
		})
		create("UIPadding", { PaddingBottom = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, toast)

		local existing = {}
		for _, child in ipairs(toastHost:GetChildren()) do
			if child:IsA("Frame") then table.insert(existing, child) end
		end
		while #existing > 4 do
			existing[1]:Destroy()
			table.remove(existing, 1)
		end

		TweenService:Create(toast, TweenInfo.new(0.16), { BackgroundTransparency = 0 }):Play()
		TweenService:Create(toastStroke, TweenInfo.new(0.16), { Transparency = 0 }):Play()
		TweenService:Create(bar, TweenInfo.new(0.16), { BackgroundTransparency = 0 }):Play()
		TweenService:Create(body, TweenInfo.new(0.16), { TextTransparency = 0 }):Play()

		task.delay(4.2, function()
			if not toast.Parent then return end
			local fade = TweenService:Create(toast, TweenInfo.new(0.22), { BackgroundTransparency = 1 })
			TweenService:Create(toastStroke, TweenInfo.new(0.22), { Transparency = 1 }):Play()
			TweenService:Create(bar, TweenInfo.new(0.22), { BackgroundTransparency = 1 }):Play()
			TweenService:Create(body, TweenInfo.new(0.22), { TextTransparency = 1 }):Play()
			fade:Play()
			fade.Completed:Wait()
			toast:Destroy()
		end)
	end

	function GUI.setStatus(message, kind)
		if V.statusText then
			V.statusText.Text = tostring(message)
			V.statusText.TextColor3 = KIND_COLOR[kind or "info"] or SUB
		end
		GUI.toast(message, kind)
	end

	local function buildShell()
		State.uiConns = State.uiConns or {}
		local function track(connection)
			table.insert(State.uiConns, connection)
			return connection
		end

		local guiParent = LocalPlayer:WaitForChild("PlayerGui")
		for _, name in ipairs({ "PixelAvatarChanger", "IcesAvatarChanger", "ShaderTogglePanel" }) do
			local existing = guiParent:FindFirstChild(name)
			if existing then existing:Destroy() end
		end

		local screenGui = create("ScreenGui", {
			Name = "PixelAvatarChanger",
			ResetOnSpawn = false,
			DisplayOrder = 999,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, guiParent)
		V.screenGui = screenGui

		local savedOffset = State.windowOffset or {}
		local shadow = create("ImageLabel", {
			Size = UDim2.new(0, W + 30, 0, H + 30),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 0),
			BackgroundTransparency = 1,
			Image = "rbxasset://textures/ui/Shadow.png",
			ImageTransparency = 0.55,
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Rect.new(30, 30, 30, 30),
			ZIndex = 0,
		}, screenGui)
		V.shadow = shadow
		if next(savedOffset) ~= nil then
			shadow.Position = UDim2.new(0.5, tonumber(savedOffset.x) or 0, 0.5, tonumber(savedOffset.y) or 0)
		end

		local main = create("Frame", {
			Name = "Main",
			Size = UDim2.new(0, W, 0, H),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, tonumber(savedOffset.x) or 0, 0.5, tonumber(savedOffset.y) or 0),
			BackgroundColor3 = C.bg,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Active = true,
			ZIndex = 1,
		}, screenGui)
		corner(main, 8)
		stroke(main, Color3.fromRGB(52, 52, 52), 1, 0)
		V.main = main

		local scale = create("UIScale", { Scale = 1 }, main)
		V.scale = scale
		local function fitToScreen()
			local camera = workspace.CurrentCamera
			local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
			local fit = Util.clamp(math.min(viewport.X / 900, viewport.Y / 600), 0.6, 1.1)
			scale.Scale = fit * (tonumber(State.uiScale) or 1)
		end
		fitToScreen()
		V.applyUiScale = fitToScreen

		if V.cameraConn then Util.disconnect(V.cameraConn) end
		local camera = workspace.CurrentCamera
		if camera then
			V.cameraConn = track(camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitToScreen))
		end
		V.cameraChangeConn = track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
			Util.disconnect(V.cameraConn)
			local nextCamera = workspace.CurrentCamera
			if nextCamera then
				V.cameraConn = track(nextCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitToScreen))
			end
			fitToScreen()
		end))

		local bar = create("Frame", {
			Size = UDim2.new(1, 0, 0, TOPBAR),
			BackgroundTransparency = 1,
			ZIndex = 3,
		}, main)
		V.bar = bar

		local mark = create("Frame", {
			Size = UDim2.new(0, 9, 0, 9),
			Position = UDim2.new(0, 16, 0, 17),
			BackgroundColor3 = INK,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, bar)
		create("UICorner", { CornerRadius = UDim.new(1, 0) }, mark)

		label(bar, {
			Size = UDim2.new(0, 180, 1, 0),
			Position = UDim2.new(0, 34, 0, 0),
			Text = "PIXEL AVATAR CHANGER",
			Font = FONT_BOLD,
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 4,
		})

		V.rigChip = label(bar, {
			Size = UDim2.new(0, 60, 0, 14),
			Position = UDim2.new(0, 222, 0, 15),
			Text = "RIG ?",
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 4,
		})

		V.countChip = label(bar, {
			Size = UDim2.new(0, 90, 0, 14),
			Position = UDim2.new(0, 288, 0, 15),
			Text = "0 ITEMS",
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 4,
		})

		local unloadBtn = create("TextButton", {
			Size = UDim2.new(0, 22, 0, 22),
			Position = UDim2.new(1, -58, 0, 8),
			BackgroundColor3 = C.card,
			Text = "⏻",
			Font = FONT_BOLD,
			TextSize = 13,
			TextColor3 = SUB,
			AutoButtonColor = false,
			ZIndex = 4,
		}, bar)
		corner(unloadBtn, 5)
		stroke(unloadBtn)

		local minimizeBtn = create("TextButton", {
			Size = UDim2.new(0, 22, 0, 22),
			Position = UDim2.new(1, -86, 0, 8),
			BackgroundColor3 = C.card,
			Text = "–",
			Font = FONT_BOLD,
			TextSize = 14,
			TextColor3 = SUB,
			AutoButtonColor = false,
			ZIndex = 4,
		}, bar)
		corner(minimizeBtn, 5)
		stroke(minimizeBtn)

		local closeBtn = create("TextButton", {
			Size = UDim2.new(0, 22, 0, 22),
			Position = UDim2.new(1, -30, 0, 8),
			BackgroundColor3 = C.card,
			Text = "×",
			Font = FONT_BOLD,
			TextSize = 15,
			TextColor3 = SUB,
			AutoButtonColor = false,
			ZIndex = 4,
		}, bar)
		corner(closeBtn, 5)
		stroke(closeBtn)

		unloadBtn.MouseEnter:Connect(function() unloadBtn.BackgroundColor3 = C.cardHover end)
		unloadBtn.MouseLeave:Connect(function() unloadBtn.BackgroundColor3 = C.card end)
		minimizeBtn.MouseEnter:Connect(function()
			if isBuried(minimizeBtn) then return end
			minimizeBtn.BackgroundColor3 = C.cardHover
		end)
		minimizeBtn.MouseLeave:Connect(function()
			if isBuried(minimizeBtn) then return end
			minimizeBtn.BackgroundColor3 = C.card
		end)
		closeBtn.MouseEnter:Connect(function()
			if isBuried(closeBtn) then return end
			closeBtn.BackgroundColor3 = C.cardHover
		end)
		closeBtn.MouseLeave:Connect(function()
			if isBuried(closeBtn) then return end
			closeBtn.BackgroundColor3 = C.card
		end)

		V.minimized = false
		local function applyMinimized()
			local target = V.minimized and TOPBAR or H
			minimizeBtn.Text = V.minimized and "+" or "–"
			TweenService:Create(main, TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
				Size = UDim2.new(0, W, 0, target),
			}):Play()
		end
		V.applyMinimized = applyMinimized

		minimizeBtn.MouseButton1Click:Connect(function()
			if isBuried(minimizeBtn) then return end
			V.minimized = not V.minimized
			applyMinimized()
		end)

		unloadBtn.MouseButton1Click:Connect(function() GUI.unload() end)
		closeBtn.MouseButton1Click:Connect(function()
			if isBuried(closeBtn) then return end
			V.minimized = true
			applyMinimized()
			GUI.setStatus("Minimised - press + to reopen, or the power button to unload.", "info")
		end)

		rule(main, 14, TOPBAR - 1, W - 28)

		do
			local dragging, dragStart, startPos = false, nil, nil
			bar.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch then
					dragging = true
					dragStart = input.Position
					startPos = main.Position
					local ended = false
					local function stopDrag()
						if ended then return end
						ended = true
						dragging = false
						local offset = main.Position
						State.windowOffset = { x = offset.X.Offset, y = offset.Y.Offset }
						Config.save()
					end
					track(UIS.InputEnded:Connect(function(other)
						if other == input then stopDrag() end
					end))
					if input.UserInputState == Enum.UserInputState.End then stopDrag() end
				end
			end)
			track(UIS.InputChanged:Connect(function(input)
				if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
					or input.UserInputType == Enum.UserInputType.Touch) then
					local delta = input.Position - dragStart
					main.Position = UDim2.new(
						startPos.X.Scale, startPos.X.Offset + delta.X,
						startPos.Y.Scale, startPos.Y.Offset + delta.Y
					)
				end
			end))
		end

		-- One place decides whether the window is up (the hide key and the title bar
		-- buttons all go through it).
		local function setWindowVisible(visible)
			main.Visible = visible and true or false
			if V.shadow then V.shadow.Visible = main.Visible end
		end
		V.setWindowVisible = setWindowVisible
		V.windowVisible = function() return main.Visible == true end

		track(UIS.InputBegan:Connect(function(input, gameProcessed)
			if keyListening then return end
			if gameProcessed then return end
			if isTyping() then return end
			if input.KeyCode ~= activeHideKey() then return end
			setWindowVisible(not (main.Visible == true))
		end))
	end

	local function buildTabBar()
		local host = create("Frame", {
			Size = UDim2.new(1, 0, 0, TABBAR),
			Position = UDim2.new(0, 0, 0, TOPBAR),
			BackgroundTransparency = 1,
			ZIndex = 3,
		}, V.main)
		create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, host)
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 4),
			VerticalAlignment = Enum.VerticalAlignment.Bottom,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, host)

		for index, name in ipairs(TABS) do
			local button = create("TextButton", {
				Size = UDim2.new(0, 68, 0, 22),
				BackgroundColor3 = C.bg,
				Text = tracking(name),
				Font = FONT_BOLD,
				TextSize = 10,
				TextColor3 = C.muted,
				AutoButtonColor = false,
				LayoutOrder = index,
				ZIndex = 4,
			}, host)
			button.MouseButton1Click:Connect(function()
			if isBuried(button) then return end
				GUI.selectTab(index)
			end)
			tabs[index] = button
		end

		rule(V.main, 0, TOPBAR + TABBAR - 1, W)

		V.body = create("Frame", {
			Size = UDim2.new(1, 0, 1, -(TOPBAR + TABBAR + 22)),
			Position = UDim2.new(0, 0, 0, TOPBAR + TABBAR),
			BackgroundTransparency = 1,
			ZIndex = 2,
		}, V.main)

		local statusBar = create("Frame", {
			Size = UDim2.new(1, 0, 0, 22),
			Position = UDim2.new(0, 0, 1, -22),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
			ZIndex = 3,
		}, V.main)
		rule(statusBar, 0, 0, W)
		V.statusText = label(statusBar, {
			Size = UDim2.new(1, -28, 1, 0),
			Position = UDim2.new(0, 14, 0, 0),
			Text = "Ready.",
			TextSize = 10,
			TextColor3 = SUB,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 4,
		})
	end

	local function buildPages()
		for index, name in ipairs(TABS) do
			local page = create("Frame", {
				Name = name .. "Page",
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundTransparency = 1,
				Visible = index == 1,
				ZIndex = 2,
			}, V.body)
			V.pageByIndex = V.pageByIndex or {}
			V.pageByIndex[index] = page
		end
	end

	GUI.keyName = keyName
	GUI.activeHideKey = activeHideKey
	GUI.resolveKeyCode = resolveKeyCode
	GUI.keyCapturesText = keyCapturesText

	function GUI.bindHideKey(keyCode)
		return applyHideKey(keyCode)
		end

	function GUI.selectTab(index, skipSave)
		if not TABS[index] then return end
		activeTab = index
		State.activeTab = index
		if not skipSave then Config.save() end
		for tabIndex, button in ipairs(tabs) do
			local active = tabIndex == index
			button.TextColor3 = active and TEXT or C.muted
			button.BackgroundColor3 = active and C.card or C.bg
		end
		for tabIndex, page in ipairs(V.pageByIndex or {}) do
			page.Visible = tabIndex == index
		end
		GUI.refreshActive()
	end

	function GUI.refreshActive()
		local name = TABS[activeTab]
		if name == "Items" then
			GUI.refreshItems()
		elseif name == "Preview" then
			GUI.refreshPreview()
		elseif name == "Saved" then
			GUI.refreshOutfits()
		elseif name == "Wear ID" then
			GUI.refreshWearList()
		end
	end

	local function buildCatalog()
		local page = V.pageByIndex[1]

		local searchBox = textField(page, {
			Size = UDim2.new(1, -128, 0, 30),
			Position = UDim2.new(0, 14, 0, 14),
			PlaceholderText = "Search the catalog...",
			TextSize = 13,
		})
		V.searchBox = searchBox

		local searchBtn = solidButton(page, {
			Size = UDim2.new(0, 84, 0, 30),
			Position = UDim2.new(1, -98, 0, 14),
			Text = "SEARCH",
			primary = true,
			TextSize = 11,
		})
		V.searchBtn = searchBtn

		local creatorBox = textField(page, {
			Size = UDim2.new(1, -352, 0, 28),
			Position = UDim2.new(0, 14, 0, 52),
			PlaceholderText = "Creator name (blank = off)",
		})
		V.creatorBox = creatorBox

		V.creatorPill = label(page, {
			Size = UDim2.new(0, 68, 0, 28),
			Position = UDim2.new(1, -334, 0, 52),
			Text = "OFF",
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
			BackgroundColor3 = C.card,
			BackgroundTransparency = 0,
		})
		corner(V.creatorPill, 6)
		stroke(V.creatorPill)

		local catBtn = create("TextButton", {
			Size = UDim2.new(0, 240, 0, 28),
			Position = UDim2.new(1, -258, 0, 52),
			BackgroundColor3 = C.card,
			Text = "All Items",
			Font = FONT_MED,
			TextSize = 12,
			TextColor3 = TEXT,
			TextXAlignment = Enum.TextXAlignment.Left,
			AutoButtonColor = false,
		}, page)
		corner(catBtn, 6)
		stroke(catBtn)
		create("UIPadding", { PaddingLeft = UDim.new(0, 10) }, catBtn)
		hover(catBtn, C.card, C.cardHover)
		V.catBtn = catBtn

		local results = create("ScrollingFrame", {
			Size = UDim2.new(1, -28, 1, -128),
			Position = UDim2.new(0, 14, 0, 92),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Color3.fromRGB(64, 64, 64),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, page)
		corner(results, 8)
		stroke(results)
		create("UIPadding", {
			PaddingTop = UDim.new(0, 8),
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
			PaddingBottom = UDim.new(0, 8),
		}, results)
		create("UIGridLayout", {
			CellSize = UDim2.new(0, 104, 0, 126),
			CellPadding = UDim2.new(0, 8, 0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, results)
		V.results = results

		local prevBtn = solidButton(page, {
			Size = UDim2.new(0, 68, 0, 24),
			Position = UDim2.new(0, 14, 1, -34),
			Text = "< PREV",
		})

		V.pageLabel = label(page, {
			Size = UDim2.new(1, -180, 0, 24),
			Position = UDim2.new(0, 90, 1, -34),
			Text = "page 1",
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
		})

		local nextBtn = solidButton(page, {
			Size = UDim2.new(0, 68, 0, 24),
			Position = UDim2.new(1, -82, 1, -34),
			Text = "NEXT >",
		})

		local catMenu = create("Frame", {
			Size = UDim2.new(0, 240, 0, 300),
			Position = UDim2.new(1, -258, 0, 84),
			BackgroundColor3 = C.bg,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 20,
		}, page)
		corner(catMenu, 8)
		stroke(catMenu, Color3.fromRGB(52, 52, 52))
		V.catMenu = catMenu

		sectionHead(catMenu, "Categories", 12, 10, 120)

		local catList = create("ScrollingFrame", {
			Size = UDim2.new(1, -16, 1, -34),
			Position = UDim2.new(0, 8, 0, 28),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Color3.fromRGB(64, 64, 64),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ZIndex = 21,
		}, catMenu)
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 2),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, catList)

		local catButtons = {}
		local function highlightCategory()
			for index, button in ipairs(catButtons) do
				local active = index == Market.catIndex
				button.TextColor3 = active and TEXT or C.sub
				button.BackgroundColor3 = active and C.cardHover or C.bg
			end
			catBtn.Text = Market.categories[Market.catIndex].label
		end
		V.highlightCategory = highlightCategory

		for index, category in ipairs(Market.categories) do
			local button = create("TextButton", {
				Size = UDim2.new(1, -4, 0, 22),
				BackgroundColor3 = C.bg,
				Text = category.label,
				Font = FONT,
				TextSize = 12,
				TextColor3 = C.sub,
				TextXAlignment = Enum.TextXAlignment.Left,
				LayoutOrder = index,
				AutoButtonColor = false,
				ZIndex = 22,
			}, catList)
			corner(button, 4)
			create("UIPadding", { PaddingLeft = UDim.new(0, 8) }, button)
			button.MouseButton1Click:Connect(function()
			if isBuried(button) then return end
				Market.setCategory(index)
				highlightCategory()
				catMenu.Visible = false
				Market.search(nil, 1)
			end)
			catButtons[index] = button
		end
		highlightCategory()

		catBtn.MouseButton1Click:Connect(function()
			if isBuried(catBtn) then return end
			catMenu.Visible = not catMenu.Visible
		end)

		local renderedCount = 0
		cells = {}

		local function isWorn(item)
			local id = item.headAssetId or item.id
			for _, entry in ipairs(State.worn) do
				if entry.id == id then return true end
			end
			return false
		end

		local function refreshWornMarks()
			for _, cell in ipairs(cells) do
				if cell.frame.Parent then
					cell.worn.Visible = isWorn(cell.item)
				end
			end
		end
		V.refreshWornMarks = refreshWornMarks

		local function clearResults()
			for _, child in ipairs(results:GetChildren()) do
				if child:IsA("TextButton") then child:Destroy() end
			end
			renderedCount = 0
			cells = {}
			results.CanvasPosition = Vector2.new(0, 0)
		end

		local function makeCell(item, order)
			local cell = create("TextButton", {
				Size = UDim2.new(0, 104, 0, 126),
				BackgroundColor3 = C.card,
				Text = "",
				AutoButtonColor = false,
				LayoutOrder = order,
			}, results)
			corner(cell, 7)
			stroke(cell)
			cell.MouseEnter:Connect(function()
			if isBuried(cell) then return end
				cell.BackgroundColor3 = C.cardHover
			end)
			cell.MouseLeave:Connect(function()
			if isBuried(cell) then return end
				cell.BackgroundColor3 = C.card
			end)

			local image = create("ImageLabel", {
				Size = UDim2.new(1, -12, 0, 80),
				Position = UDim2.new(0, 6, 0, 6),
				BackgroundColor3 = Color3.fromRGB(24, 24, 24),
				BorderSizePixel = 0,
				ScaleType = Enum.ScaleType.Fit,
			}, cell)
			if item.itemType == "Bundle" then
				image.Image = "rbxthumb://type=BundleThumbnail&id=" .. tostring(item.id) .. "&w=150&h=150"
			else
				image.Image = "rbxthumb://type=Asset&id=" .. tostring(item.headAssetId or item.id) .. "&w=150&h=150"
			end
			corner(image, 5)

			label(cell, {
				Size = UDim2.new(1, -12, 0, 26),
				Position = UDim2.new(0, 6, 0, 90),
				Text = tostring(item.name or "?"),
				TextSize = 10,
				TextWrapped = true,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
			})

			local typeLabel
			if item.itemType == "Bundle" then
				typeLabel = "Animation bundle"
			elseif item.kind == "head" then
				typeLabel = (item.headType == "default") and "Default head" or "Dynamic head"
			else
				typeLabel = Market.assetTypeName[item.assetType] or ("Type " .. tostring(item.assetType))
			end
			label(cell, {
				Size = UDim2.new(1, -12, 0, 10),
				Position = UDim2.new(0, 6, 0, 112),
				Text = tracking(typeLabel),
				Font = FONT_BOLD,
				TextSize = 10,
				TextColor3 = C.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
			})

			local worn = label(cell, {
				Size = UDim2.new(0, 34, 0, 13),
				Position = UDim2.new(1, -40, 0, 6),
				Text = "WORN",
				Font = FONT_BOLD,
				TextSize = 9,
				TextColor3 = DEEP,
				BackgroundColor3 = INK,
				BackgroundTransparency = 0,
				Visible = false,
			})
			corner(worn, 3)

			cell.MouseButton1Click:Connect(function()
				if isBuried(cell) then return end
				GUI.wearItem(item)
			end)
			table.insert(cells, { frame = cell, item = item, worn = worn })
		end

		function V.renderResults(items)
			if #items < renderedCount then clearResults() end
			for index = renderedCount + 1, #items do
				makeCell(items[index], index)
			end
			renderedCount = #items
			refreshWornMarks()
		end

		local function syncCreator()
			Market.creator = creatorBox.Text or ""
			if Market.creator ~= "" then
				V.creatorPill.Text = "ON"
				V.creatorPill.TextColor3 = TEXT
			else
				V.creatorPill.Text = "OFF"
				V.creatorPill.TextColor3 = C.muted
			end
		end
		creatorBox:GetPropertyChangedSignal("Text"):Connect(syncCreator)

		local function runSearch()
			Market.keyword = searchBox.Text or ""
			syncCreator()
			Market.history = {}
			Market.search(nil, 1)
		end

		searchBtn.MouseButton1Click:Connect(function()
			if isBuried(searchBtn) then return end
			runSearch()
		end)
		searchBox.FocusLost:Connect(function(enter) if enter then runSearch() end end)
		creatorBox.FocusLost:Connect(function(enter)
			syncCreator()
			if enter then
				Market.history = {}
				Market.search(nil, 1)
			end
		end)

		nextBtn.MouseButton1Click:Connect(function()
			if isBuried(nextBtn) then return end
			Market.nextPage()
		end)
		prevBtn.MouseButton1Click:Connect(function()
			if isBuried(prevBtn) then return end
			Market.prevPage()
		end)
	end

	local function thumbFrame(parent, entry, size, position, zed)
		if entry.id then
			local thumb = create("ImageLabel", {
				Size = UDim2.new(0, size, 0, size),
				Position = position,
				BackgroundColor3 = Color3.fromRGB(24, 24, 24),
				BorderSizePixel = 0,
				Image = "rbxthumb://type=Asset&id=" .. tostring(entry.id) .. "&w=150&h=150",
				ScaleType = Enum.ScaleType.Fit,
				ZIndex = zed,
			}, parent)
			corner(thumb, 5)
			return thumb
		end
		local dot = create("Frame", {
			Size = UDim2.new(0, 8, 0, 8),
			Position = UDim2.new(0, position.X.Offset + size / 2 - 4, 0, position.Y.Offset + size / 2 - 4),
			BackgroundColor3 = INK,
			BorderSizePixel = 0,
			ZIndex = zed,
		}, parent)
		create("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
		return dot
	end

	local function removeEntry(entry)
		if entry.kind == "item" then
			pcall(Avatar.unwear, entry.id)
		elseif entry.kind == "headless" then
			State.headless = false
			pcall(Avatar.revertHeadless)
			Config.save()
		elseif entry.kind == "korblox" then
			State.korblox = false
			pcall(Avatar.revertKorblox)
			Config.save()
		end
		GUI.refresh()
	end

	local function makeItemRow(parent, entry, order)
		local row = create("Frame", {
			Size = UDim2.new(1, -8, 0, 44),
			BackgroundColor3 = C.card,
			BorderSizePixel = 0,
			LayoutOrder = order,
			ZIndex = 17,
		}, parent)
		corner(row, 6)
		stroke(row)

		thumbFrame(row, entry, 32, UDim2.new(0, 6, 0, 6), 18)

		label(row, {
			Size = UDim2.new(1, -96, 0, 16),
			Position = UDim2.new(0, 46, 0, 6),
			Text = tostring(entry.label),
			Font = FONT_MED,
			TextSize = 12,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 18,
		})
		label(row, {
			Size = UDim2.new(1, -96, 0, 13),
			Position = UDim2.new(0, 46, 0, 24),
			Text = (entry.id and (tostring(entry.id) .. "   ") or "") .. tracking(tostring(entry.detail or "")),
			TextSize = 10,
			TextColor3 = C.muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 18,
		})

		local remove = create("TextButton", {
			Size = UDim2.new(0, 26, 0, 26),
			Position = UDim2.new(1, -34, 0, 9),
			BackgroundColor3 = C.card,
			Text = "×",
			Font = FONT_BOLD,
			TextSize = 14,
			TextColor3 = SUB,
			AutoButtonColor = false,
			ZIndex = 18,
		}, row)
		corner(remove, 5)
		stroke(remove)
		remove.MouseEnter:Connect(function()
			remove.BackgroundColor3 = C.cardHover
			remove.TextColor3 = TEXT
		end)
		remove.MouseLeave:Connect(function()
			remove.BackgroundColor3 = C.card
			remove.TextColor3 = SUB
		end)
		remove.MouseButton1Click:Connect(function()
			removeEntry(entry)
			GUI.setStatus("Removed " .. tostring(entry.label), "info")
		end)
	end

	local function buildItems()
		local page = V.pageByIndex[2]
		local left = create("Frame", {
			Size = UDim2.new(0, 430, 1, -118),
			Position = UDim2.new(0, 14, 0, 12),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(left, 8)
		stroke(left)

		V.itemsTitle = label(left, {
			Size = UDim2.new(1, -28, 0, 14),
			Position = UDim2.new(0, 12, 0, 10),
			Text = tracking("Worn items") .. "   (0)",
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		rule(left, 12, 30)

		local list = create("ScrollingFrame", {
			Size = UDim2.new(1, -20, 1, -46),
			Position = UDim2.new(0, 10, 0, 38),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Color3.fromRGB(64, 64, 64),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, left)
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 5),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, list)
		V.itemsList = list

		V.emptyLabel = label(list, {
			Size = UDim2.new(1, -12, 0, 40),
			Position = UDim2.new(0, 6, 0, 8),
			Text = "Nothing custom equipped.",
			TextSize = 12,
			TextColor3 = C.muted,
			TextWrapped = true,
			Visible = false,
		})

		local right = create("Frame", {
			Size = UDim2.new(1, -458, 1, -118),
			Position = UDim2.new(0, 444, 0, 12),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(right, 8)
		stroke(right)

		sectionHead(right, "Slots", 14, 12, 120)
		label(right, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 26),
			Text = "Where each item sits on the avatar.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		rule(right, 14, 44)

		local slotList = create("ScrollingFrame", {
			Size = UDim2.new(1, -24, 0, 120),
			Position = UDim2.new(0, 14, 0, 54),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Color3.fromRGB(64, 64, 64),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, right)
		local grid = create("UIGridLayout", {
			CellSize = UDim2.new(0.5, -3, 0, 34),
			CellPadding = UDim2.new(0, 3, 0, 3),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, slotList)
		V.slotList = slotList
		V.slotGrid = grid

		local resetBtn = solidButton(page, {
			Size = UDim2.new(0, 132, 0, 28),
			Position = UDim2.new(0, 448, 1, -40),
			Text = "RESET AVATAR",
			TextSize = 10,
		})
		V.resetBtn = resetBtn

		local resetArmed = false
		resetBtn.MouseButton1Click:Connect(function()
			if not resetArmed then
				resetArmed = true
				resetBtn.Text = "CONFIRM RESET"
				resetBtn.TextColor3 = TEXT
				task.delay(3, function()
					if resetArmed and resetBtn and resetBtn.Parent then
						resetArmed = false
						resetBtn.Text = "RESET AVATAR"
						resetBtn.TextColor3 = SUB
					end
				end)
				return
			end
			resetArmed = false
			resetBtn.Text = "RESET AVATAR"
			resetBtn.TextColor3 = SUB
			local wasSpoofed = State.playerSpoof ~= nil
			local ok, err = pcall(function()
				if wasSpoofed then PlayerLookup.restore() end
				Avatar.resetAll()
			end)
			GUI.refresh()
			GUI.refreshSpoof()
			local text = "Avatar reset - custom items removed."
			if wasSpoofed then text = "Avatar reset - spoof cleared, back to your own avatar." end
			GUI.setStatus(ok and text or ("Reset error: " .. tostring(err)), ok and "ok" or "err")
		end)

	end

	local function buildSlotRow(parent, slot, order)
		local row = create("Frame", {
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundColor3 = slot.worn and C.card or Color3.fromRGB(15, 15, 15),
			BorderSizePixel = 0,
			LayoutOrder = order,
		}, parent)
		corner(row, 5)
		stroke(row)

		local pip = create("Frame", {
			Size = UDim2.new(0, 6, 0, 6),
			Position = UDim2.new(0, 8, 0, 8),
			BackgroundColor3 = slot.worn and INK or Color3.fromRGB(56, 56, 56),
			BorderSizePixel = 0,
		}, row)
		create("UICorner", { CornerRadius = UDim.new(1, 0) }, pip)

		label(row, {
			Size = UDim2.new(1, -8, 0, 13),
			Position = UDim2.new(0, 20, 0, 4),
			Text = tracking(slot.slot),
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = slot.worn and TEXT or C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		label(row, {
			Size = UDim2.new(1, -100, 0, 12),
			Position = UDim2.new(0, 20, 0, 18),
			Text = tostring(slot.detail or ""),
			TextSize = 10,
			TextColor3 = C.muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		label(row, {
			Size = UDim2.new(0, 92, 0, 12),
			Position = UDim2.new(1, -96, 0, 18),
			Text = tracking(tostring(slot.kind or "")),
			Font = FONT_BOLD,
			TextSize = 9,
			TextColor3 = slot.worn and SUB or C.muted,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
	end

	function GUI.refreshItems()
		if not V.itemsList then return end
		for _, child in ipairs(V.itemsList:GetChildren()) do
			if child:IsA("Frame") or child:IsA("TextButton") or child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		if V.slotList then
			for _, child in ipairs(V.slotList:GetChildren()) do
				if child:IsA("Frame") or child:IsA("TextButton") or child:IsA("TextLabel") then
					child:Destroy()
				end
			end
		end

		local worn = Avatar.getWornList()
		V.emptyLabel.Visible = (#worn == 0)
		V.itemsTitle.Text = tracking("Worn items") .. "   (" .. #worn .. ")"

		for index, entry in ipairs(worn) do
			makeItemRow(V.itemsList, entry, index)
		end

		if V.slotList then
			for index, slot in ipairs(Avatar.getSlots()) do
				buildSlotRow(V.slotList, slot, index)
			end
		end
	end

	function GUI.refreshWearList()
		if not V.wearList then return end
		for _, child in ipairs(V.wearList:GetChildren()) do
			if child:IsA("Frame") or child:IsA("TextButton") or child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		local worn = Avatar.getWornList()
		if #worn == 0 then
			label(V.wearList, {
				Size = UDim2.new(1, -12, 0, 24),
				Position = UDim2.new(0, 6, 0, 6),
				Text = "Nothing worn yet - add an id above.",
				TextSize = 11,
				TextColor3 = C.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
				LayoutOrder = 1,
			})
			return
		end
		for index, entry in ipairs(worn) do
			local row = create("Frame", {
				Size = UDim2.new(1, -6, 0, 28),
				BackgroundColor3 = C.card,
				BorderSizePixel = 0,
				LayoutOrder = index,
			}, V.wearList)
			corner(row, 4)
			label(row, {
				Size = UDim2.new(0, 100, 0, 14),
				Position = UDim2.new(0, 8, 0, 7),
				Text = tostring(entry.id),
				Font = FONT_BOLD,
				TextSize = 10,
				TextColor3 = TEXT,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
			label(row, {
				Size = UDim2.new(0, 90, 0, 14),
				Position = UDim2.new(1, -98, 0, 7),
				Text = tracking(tostring(entry.kind or "")),
				Font = FONT_BOLD,
				TextSize = 10,
				TextColor3 = SUB,
				TextXAlignment = Enum.TextXAlignment.Right,
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
			label(row, {
				Size = UDim2.new(1, -212, 0, 14),
				Position = UDim2.new(0, 112, 0, 7),
				Text = tostring(entry.name or entry.kind or ""),
				TextSize = 10,
				TextColor3 = C.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
		end
	end

	local function avatarStateText()
		local bits = {}
		if State.headless then table.insert(bits, "Headless") end
		if State.korblox then table.insert(bits, "Korblox") end
		for _, entry in ipairs(State.worn) do
			table.insert(bits, tostring(entry.name or entry.id))
		end
		if #bits == 0 then return "Nothing applied yet - your avatar is stock." end
		return table.concat(bits, "   /   ")
	end

	local figureParts = {}

	local function buildFigure(parent)
		local holder = create("Frame", {
			Size = UDim2.new(0, 240, 1, -28),
			Position = UDim2.new(0, 14, 0, 14),
			BackgroundColor3 = Color3.fromRGB(15, 15, 15),
			BorderSizePixel = 0,
		}, parent)
		corner(holder, 8)
		stroke(holder)

		local stage = create("Frame", {
			Size = UDim2.new(0, 190, 0, 250),
			Position = UDim2.new(0.5, 0, 0, 20),
			AnchorPoint = Vector2.new(0.5, 0),
			BackgroundTransparency = 1,
		}, holder)
		V.figureStage = stage

		local function block(name, size, position, tone, radius)
			local part = create("Frame", {
				Name = name,
				Size = size,
				Position = position,
				BackgroundColor3 = tone,
				BorderSizePixel = 0,
			}, stage)
			create("UICorner", { CornerRadius = UDim.new(0, radius or 4) }, part)
			return part
		end

		figureParts.head = block("Head", UDim2.new(0, 34, 0, 34), UDim2.new(0.5, -17, 0, 6), Color3.fromRGB(96, 96, 96), 8)
		figureParts.torso = block("Torso", UDim2.new(0, 62, 0, 78), UDim2.new(0.5, -31, 0, 46), Color3.fromRGB(72, 72, 72), 6)
		figureParts.armL = block("ArmL", UDim2.new(0, 18, 0, 74), UDim2.new(0.5, -49, 0, 48), Color3.fromRGB(60, 60, 60), 5)
		figureParts.armR = block("ArmR", UDim2.new(0, 18, 0, 74), UDim2.new(0.5, 31, 0, 48), Color3.fromRGB(60, 60, 60), 5)
		figureParts.legL = block("LegL", UDim2.new(0, 24, 0, 82), UDim2.new(0.5, -29, 0, 128), Color3.fromRGB(60, 60, 60), 5)
		figureParts.legR = block("LegR", UDim2.new(0, 24, 0, 82), UDim2.new(0.5, 5, 0, 128), Color3.fromRGB(60, 60, 60), 5)

		local function tag(text, x, y, width, tone)
			local pill = label(stage, {
				Size = UDim2.new(0, width, 0, 15),
				Position = UDim2.new(0, x, 0, y),
				Text = tracking(text),
				Font = FONT_BOLD,
				TextSize = 9,
				TextColor3 = tone or SUB,
				BackgroundColor3 = Color3.fromRGB(20, 20, 20),
				BackgroundTransparency = 0,
			})
			corner(pill, 3)
			return pill
		end

		local specs = {
			{ "head", "Head", 146, 16, 42 },
			{ "hair", "Hair", 146, 36, 42 },
			{ "face", "Face", 2, 16, 42 },
			{ "chest", "Chest", 2, 78, 42 },
			{ "neck", "Neck", 146, 56, 42 },
			{ "shoulder", "Shoulder", 140, 76, 50 },
			{ "back", "Back", 146, 96, 42 },
			{ "waist", "Waist", 2, 116, 42 },
			{ "legs", "Legs", 2, 178, 42 },
			{ "korblox", "Korblox", 146, 178, 42 },
			{ "animation", "Anim", 2, 220, 42 },
		}
		figureParts.tags, figureParts.tagStrokes = {}, {}
		for _, spec in ipairs(specs) do
			local pill = tag(spec[2], spec[3], spec[4], spec[5])
			figureParts.tags[spec[1]] = pill
			figureParts.tagStrokes[spec[1]] = stroke(pill)
		end
		return holder
	end

	function GUI.refreshPreview()
		if not V.figureStage then return end

		local slots = Avatar.getSlots()
		local filled = {}
		for _, slot in ipairs(slots) do
			if slot.worn and slot.slot ~= "Head" then
				filled[slot.slot] = true
			end
		end

		for key, tag in pairs(figureParts.tags) do
			local lookup = {
				head = "Head", hair = "Hair", face = "Face", chest = "Chest", neck = "Neck",
				shoulder = "Shoulder", back = "Back torso", waist = "Waist", legs = "Legs",
				korblox = "Right leg", animation = "Animation",
			}
			local source = lookup[key]
			local on = source and filled[source] or false
			if key == "korblox" then on = State.korblox end
			if key == "animation" then on = (function()
				for _, entry in ipairs(State.worn) do
					if entry.kind == "animation" then return true end
				end
				return false
			end)() end

			tag.TextColor3 = on and DEEP or Color3.fromRGB(150, 150, 150)
			tag.BackgroundColor3 = on and TEXT or Color3.fromRGB(22, 22, 22)
			tag.BackgroundTransparency = 0
			if figureParts.tagStrokes[key] then
				figureParts.tagStrokes[key].Color = on and TEXT or HAIRLINE
			end
		end

		local headOn = State.headless or filled.Head
		figureParts.head.BackgroundColor3 = State.headless
			and Color3.fromRGB(24, 24, 24)
			or (headOn and Color3.fromRGB(112, 112, 112) or Color3.fromRGB(72, 72, 72))
		figureParts.head.BackgroundTransparency = State.headless and 0.65 or 0

		local function tone(on, base)
			return on and Color3.fromRGB(base + 40, base + 40, base + 40) or Color3.fromRGB(base, base, base)
		end
		figureParts.torso.BackgroundColor3 = tone(filled.Chest, 72)
		figureParts.legL.BackgroundColor3 = tone(filled.Legs, 60)
		figureParts.legR.BackgroundColor3 = tone(filled.Legs, 60)
		figureParts.armL.BackgroundColor3 = tone(filled.Shoulder or filled["Front torso"], 60)
		figureParts.armR.BackgroundColor3 = tone(filled.Shoulder or filled["Front torso"], 60)

		if State.korblox then
			figureParts.legR.BackgroundColor3 = Color3.fromRGB(228, 228, 228)
		elseif not filled.Legs then
			figureParts.legR.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
		end

		if V.previewSummary then
			V.previewSummary.Text = avatarStateText()
		end
		if V.previewSlots then
			for _, child in ipairs(V.previewSlots:GetChildren()) do
				if child:IsA("Frame") or child:IsA("TextButton") or child:IsA("TextLabel") then
					child:Destroy()
				end
			end
			for index, slot in ipairs(slots) do
				buildSlotRow(V.previewSlots, slot, index)
			end
		end
	end

	local function buildPreview()
		local page = V.pageByIndex[3]
		buildFigure(page)

		local right = create("Frame", {
			Size = UDim2.new(1, -276, 1, -28),
			Position = UDim2.new(0, 262, 0, 14),
			BackgroundTransparency = 1,
		}, page)

		local summaryCard = create("Frame", {
			Size = UDim2.new(1, 0, 0, 66),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, right)
		corner(summaryCard, 8)
		stroke(summaryCard)

		sectionHead(summaryCard, "Currently wearing", 14, 12, 160)
		V.previewSummary = label(summaryCard, {
			Size = UDim2.new(1, -28, 0, 30),
			Position = UDim2.new(0, 14, 0, 28),
			Text = "-",
			TextSize = 11,
			TextColor3 = SUB,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		})

		local slotCard = create("Frame", {
			Size = UDim2.new(1, 0, 1, -80),
			Position = UDim2.new(0, 0, 0, 74),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, right)
		corner(slotCard, 8)
		stroke(slotCard)

		sectionHead(slotCard, "Slot map", 14, 12, 160)
		label(slotCard, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 26),
			Text = "Dot = filled, hollow = open.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		rule(slotCard, 14, 44)

		local slotList = create("ScrollingFrame", {
			Size = UDim2.new(1, -24, 1, -56),
			Position = UDim2.new(0, 14, 0, 52),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Color3.fromRGB(64, 64, 64),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, slotCard)
		create("UIGridLayout", {
			CellSize = UDim2.new(0.5, -3, 0, 34),
			CellPadding = UDim2.new(0, 3, 0, 3),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, slotList)
		V.previewSlots = slotList
	end

	local function buildSaved()
		local page = V.pageByIndex[4]

		local saveCard = create("Frame", {
			Size = UDim2.new(1, -28, 0, 116),
			Position = UDim2.new(0, 14, 0, 14),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(saveCard, 8)
		stroke(saveCard)

		sectionHead(saveCard, "Save current look", 14, 12, 200)
		label(saveCard, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 26),
			Text = "Stores everything worn right now, plus the toggle states.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local nameBox = textField(saveCard, {
			Size = UDim2.new(1, -126, 0, 30),
			Position = UDim2.new(0, 14, 0, 46),
			PlaceholderText = "Outfit name",
			TextSize = 13,
		})
		V.outfitNameBox = nameBox

		local saveBtn = solidButton(saveCard, {
			Size = UDim2.new(0, 98, 0, 30),
			Position = UDim2.new(1, -112, 0, 46),
			Text = "SAVE LOOK",
			primary = true,
		})

		local saveNew = function()
			local name = nameBox.Text
			if name == nil or name == "" then
				name = "Outfit " .. (#State.outfits + 1)
			end
			local outfit = Config.snapshotOutfit(name)
			nameBox.Text = ""
			GUI.refreshOutfits()
			GUI.setStatus('Saved "' .. outfit.name .. '" (' .. #outfit.worn .. " items).", "ok")
		end
		saveBtn.MouseButton1Click:Connect(saveNew)
		nameBox.FocusLost:Connect(function(enter) if enter then saveNew() end end)

		local listCard = create("Frame", {
			Size = UDim2.new(1, -28, 1, -166),
			Position = UDim2.new(0, 14, 0, 130),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(listCard, 8)
		stroke(listCard)

		V.outfitTitle = label(listCard, {
			Size = UDim2.new(1, -28, 0, 14),
			Position = UDim2.new(0, 14, 0, 10),
			Text = tracking("Saved avatars") .. "   (0)",
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		local exportBtn = solidButton(listCard, {
			Size = UDim2.new(0, 118, 0, 22),
			Position = UDim2.new(1, -132, 0, 8),
			Text = "WRITE FILE",
			TextSize = 10,
		})
		exportBtn.MouseButton1Click:Connect(function()
			if isBuried(exportBtn) then return end
			local ok, note = Config.writeOutfits()
			GUI.setStatus(ok and ("Outfits written to " .. tostring(note))
				or ("Could not write: " .. tostring(note)), ok and "ok" or "warn")
		end)

		local importBtn = solidButton(listCard, {
			Size = UDim2.new(0, 108, 0, 22),
			Position = UDim2.new(1, -250, 0, 8),
			Text = "READ FILE",
			TextSize = 10,
		})
		importBtn.MouseButton1Click:Connect(function()
			if isBuried(importBtn) then return end
			local list, err = Config.readOutfits()
			if not list then
				GUI.setStatus("Outfits file: " .. tostring(err) .. ".", "warn")
				return
			end
			State.outfits = list
			GUI.refreshOutfits()
			GUI.setStatus("Loaded " .. #list .. " outfit(s) from " .. tostring(Config.outfitPath) .. ".", "ok")
		end)

		rule(listCard, 14, 30)

		local list = create("ScrollingFrame", {
			Size = UDim2.new(1, -24, 1, -46),
			Position = UDim2.new(0, 12, 0, 38),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Color3.fromRGB(64, 64, 64),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, listCard)
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 5),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, list)
		V.outfitList = list

		V.outfitEmpty = label(list, {
			Size = UDim2.new(1, -12, 0, 40),
			Position = UDim2.new(0, 6, 0, 8),
			Text = "No saved avatars yet. Build a look, then save it here.",
			TextSize = 12,
			TextColor3 = C.muted,
			TextWrapped = true,
			Visible = false,
			LayoutOrder = 0,
		})
	end

	local function makeOutfitRow(parent, outfit, index, order)
		local row = create("Frame", {
			Size = UDim2.new(1, -8, 0, 50),
			BackgroundColor3 = C.card,
			BorderSizePixel = 0,
			LayoutOrder = order,
		}, parent)
		corner(row, 6)
		stroke(row)

		label(row, {
			Size = UDim2.new(1, -200, 0, 16),
			Position = UDim2.new(0, 12, 0, 7),
			Text = tostring(outfit.name or "Outfit"),
			Font = FONT_MED,
			TextSize = 13,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local bits = { tostring(#(outfit.worn or {})) .. " items" }
		if outfit.headless then table.insert(bits, "headless") end
		if outfit.korblox then table.insert(bits, "korblox") end
		label(row, {
			Size = UDim2.new(1, -200, 0, 12),
			Position = UDim2.new(0, 12, 0, 27),
			Text = tracking(table.concat(bits, "   ")),
			TextSize = 10,
			TextColor3 = C.muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local wearBtn = solidButton(row, {
			Size = UDim2.new(0, 64, 0, 28),
			Position = UDim2.new(1, -172, 0, 11),
			Text = "WEAR",
			primary = true,
			TextSize = 10,
		})
		wearBtn.MouseButton1Click:Connect(function()
			local ok, count = pcall(Avatar.applyOutfit, outfit)
			GUI.refresh()
			if not ok then
				GUI.setStatus("Could not apply outfit: " .. tostring(count), "err")
				return
			end
			local applied = State.lastApply and State.lastApply.applied or count
			local failed = State.lastApply and State.lastApply.failed or 0
			local text = 'Wearing "' .. tostring(outfit.name) .. '" (' .. tostring(applied) .. " items"
			if failed and failed > 0 then text = text .. ", " .. failed .. " skipped" end
			GUI.setStatus(text .. ").", "ok")
		end)

		local updateBtn = solidButton(row, {
			Size = UDim2.new(0, 64, 0, 28),
			Position = UDim2.new(1, -104, 0, 11),
			Text = "UPDATE",
			TextSize = 10,
		})
		updateBtn.MouseButton1Click:Connect(function()
			outfit.headless = State.headless and true or false
			outfit.korblox = State.korblox and true or false
			outfit.worn = {}
			for _, entry in ipairs(State.worn) do
				table.insert(outfit.worn, {
					id = entry.id,
					name = entry.name,
					kind = entry.kind,
					assetType = entry.assetType,
					itemType = entry.itemType,
					bundleId = entry.bundleId,
					headType = entry.headType,
				})
			end
			Config.save()
			GUI.refreshOutfits()
			GUI.setStatus('Updated "' .. tostring(outfit.name) .. '".', "ok")
		end)

		local removeBtn = create("TextButton", {
			Size = UDim2.new(0, 24, 0, 28),
			Position = UDim2.new(1, -36, 0, 11),
			BackgroundColor3 = C.card,
			Text = "×",
			Font = FONT_BOLD,
			TextSize = 14,
			TextColor3 = SUB,
			AutoButtonColor = false,
		}, row)
		corner(removeBtn, 5)
		stroke(removeBtn)
		removeBtn.MouseEnter:Connect(function()
			removeBtn.BackgroundColor3 = C.cardHover
			removeBtn.TextColor3 = TEXT
		end)
		removeBtn.MouseLeave:Connect(function()
			removeBtn.BackgroundColor3 = C.card
			removeBtn.TextColor3 = SUB
		end)
		removeBtn.MouseButton1Click:Connect(function()
			Config.removeOutfit(index)
			GUI.refreshOutfits()
			GUI.setStatus('Deleted "' .. tostring(outfit.name) .. '".', "info")
		end)
	end

	function GUI.refreshOutfits()
		if not V.outfitList then return end
		for _, child in ipairs(V.outfitList:GetChildren()) do
			if child:IsA("Frame") or child:IsA("TextButton") or child:IsA("TextLabel") then
				child:Destroy()
			end
		end

		local outfits = Config.getOutfits()
		V.outfitEmpty.Visible = (#outfits == 0)
		V.outfitTitle.Text = tracking("Saved avatars") .. "   (" .. #outfits .. ")"

		for index, outfit in ipairs(outfits) do
			makeOutfitRow(V.outfitList, outfit, index, index)
		end
	end

	local function buildWearId()
		local page = V.pageByIndex[6]

		local card = create("Frame", {
			Size = UDim2.new(0, 420, 0, 128),
			Position = UDim2.new(0, 14, 0, 14),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(card, 8)
		stroke(card)

		sectionHead(card, "Wear by ID", 14, 12, 160)
		label(card, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 26),
			Text = "Accessories, clothing, heads and animation bundles.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local idBox = textField(card, {
			Size = UDim2.new(1, -110, 0, 30),
			Position = UDim2.new(0, 14, 0, 48),
			PlaceholderText = "Asset or bundle id",
			TextSize = 13,
		})
		V.idBox = idBox

		local idBtn = solidButton(card, {
			Size = UDim2.new(0, 82, 0, 30),
			Position = UDim2.new(1, -96, 0, 48),
			Text = "WEAR",
			primary = true,
		})
		V.idBtn = idBtn
		idBtn.MouseButton1Click:Connect(function() wearById() end)
		idBox.FocusLost:Connect(function(enter) if enter then wearById() end end)
		label(card, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 86),
			Text = "Tip: the hide key lives on the Look tab; the top bar drags the window.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local recentCard = create("Frame", {
			Size = UDim2.new(0, 420, 1, -172),
			Position = UDim2.new(0, 14, 0, 156),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(recentCard, 8)
		stroke(recentCard)

		sectionHead(recentCard, "Worn now", 14, 12, 160)
		label(recentCard, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 26),
			Text = "Everything this session has put on you, newest last.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		rule(recentCard, 14, 44)

		local wearList = create("ScrollingFrame", {
			Size = UDim2.new(1, -24, 1, -60),
			Position = UDim2.new(0, 14, 0, 52),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Color3.fromRGB(64, 64, 64),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, recentCard)
		wearList.Name = "WearListHost"
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 3),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, wearList)
		V.wearList = wearList

		local side = create("Frame", {
			Size = UDim2.new(1, -462, 1, -28),
			Position = UDim2.new(0, 448, 0, 14),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(side, 8)
		stroke(side)

		sectionHead(side, "How it lands", 14, 12, 160)
		label(side, {
			Size = UDim2.new(1, -28, 0, 132),
			Position = UDim2.new(0, 14, 0, 28),
			Text = "An asset id is looked up as an asset, then as a bundle, then as a game pass-free item. Accessories are welded with the engine's own attachment, clothing and body colours replace what you wear, and animation bundles swap the Animate tracks. Anything it cannot resolve is reported in the status bar instead of being dropped silently.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		rule(side, 14, 172)
		sectionHead(side, "Examples", 14, 184, 160)
		label(side, {
			Size = UDim2.new(1, -28, 0, 96),
			Position = UDim2.new(0, 14, 0, 200),
			Text = "Hair     12843310575\nHat      17662761784\nShirt    606849621\nFace     8560915\nAnimation 507768375",
			TextSize = 10,
			TextColor3 = C.sub,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
	end


	local function buildSpoofer()
		local page = V.pageByIndex[5]

		local card = create("Frame", {
			Size = UDim2.new(0, 440, 1, -44),
			Position = UDim2.new(0, 14, 0, 14),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(card, 8)
		stroke(card)

		sectionHead(card, "Spoof a player", 14, 12, 200)
		label(card, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 26),
			Text = "Username or user id. Uses the engine's own avatar API.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local targetBox = textField(card, {
			Size = UDim2.new(1, -110, 0, 30),
			Position = UDim2.new(0, 14, 0, 46),
			PlaceholderText = "Username or user id",
			TextSize = 13,
		})
		V.spoofBox = targetBox

		local loadBtn = solidButton(card, {
			Size = UDim2.new(0, 82, 0, 30),
			Position = UDim2.new(1, -96, 0, 46),
			Text = "APPLY",
			primary = true,
		})

		local restoreBtn = solidButton(card, {
			Size = UDim2.new(0, 130, 0, 30),
			Position = UDim2.new(0, 14, 0, 84),
			Text = "BACK TO MINE",
		})

		local outfitBtn = solidButton(card, {
			Size = UDim2.new(0, 130, 0, 30),
			Position = UDim2.new(0, 150, 0, 84),
			Text = "SAVE AS OUTFIT",
		})

		local preview = create("Frame", {
			Size = UDim2.new(0, 96, 0, 96),
			Position = UDim2.new(0, 296, 0, 84),
			BackgroundColor3 = C.card,
			BorderSizePixel = 0,
		}, card)
		corner(preview, 48)
		stroke(preview)
		V.spoofImage = create("ImageLabel", {
			Size = UDim2.new(1, -2, 1, -2),
			Position = UDim2.new(0, 1, 0, 1),
			BackgroundTransparency = 1,
			Image = "",
		}, preview)
		create("UICorner", { CornerRadius = UDim.new(1, 0) }, V.spoofImage)

		rule(card, 14, 190)

		local spoofLookup
		local spoofFromBox

		V.spoofAvatarToggle = makeToggle(card, UDim2.new(0, 14, 0, 200), "Avatar", "copy them item for item", State.playerSpoof ~= nil, function(on)
			if on then
				if State.changerEnabled ~= false then
					State.changerEnabled = false
					pcall(Avatar.suspendLook)
					if V.changerToggle then V.changerToggle.Set(false) end
				end
				if State.playerSpoof and State.playerSpoof.userId then
					local spoof = State.playerSpoof
					task.spawn(function()
						pcall(PlayerLookup.apply, spoof)
						GUI.refreshSpoof()
						GUI.refresh()
					end)
				else
					local target = V.spoofTarget
					if target then
						spoofLookup(target.name or tostring(target.userId), true)
					else
						GUI.setStatus("Type a username or id, then hit APPLY.", "warn")
					end
				end
			else
				PlayerLookup.restore()
				Config.save()
				GUI.refreshSpoof()
				GUI.refresh()
			end
		end)

		V.spoofNameToggle = makeToggle(card, UDim2.new(0, 14, 0, 252), "Profile name", "your display name in the player list", State.profileSpoofName == true, function(on)
			State.profileSpoofName = on
			Config.save()
			if on then ProfileSpoof.apply() else ProfileSpoof.restore() end
		end)

		V.spoofUserToggle = makeToggle(card, UDim2.new(0, 14, 0, 304), "Profile username", "your @name in the player list", State.profileSpoofUser == true, function(on)
			State.profileSpoofUser = on
			Config.save()
			if on then ProfileSpoof.apply() else ProfileSpoof.restore() end
		end)

		V.spoofShotToggle = makeToggle(card, UDim2.new(0, 14, 0, 356), "Headshot", "swap your thumbnail for theirs", State.profileSpoofShot ~= false, function(on)
			State.profileSpoofShot = on
			Config.save()
			if on then ProfileSpoof.apply() else ProfileSpoof.restore() end
		end)

		label(page, {
			Size = UDim2.new(0, 440, 0, 24),
			Position = UDim2.new(0, 14, 1, -24),
			Text = "Client side only. Nobody else sees the profile or the avatar.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
		})

		local infoCard = create("Frame", {
			Size = UDim2.new(1, -468, 1, -28),
			Position = UDim2.new(0, 454, 0, 14),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(infoCard, 8)
		stroke(infoCard)

		sectionHead(infoCard, "Target", 14, 12, 120)
		V.spoofTitle = label(infoCard, {
			Size = UDim2.new(1, -28, 0, 16),
			Position = UDim2.new(0, 14, 0, 30),
			Text = "NOTHING LOADED",
			Font = FONT_BOLD,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		V.spoofMeta = label(infoCard, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 50),
			Text = "Enter a name above and hit APPLY.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		rule(infoCard, 14, 70)
		sectionHead(infoCard, "Wearing", 14, 82, 120)
		V.spoofCount = label(infoCard, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 96),
			Text = "0 ITEMS",
			Font = FONT_BOLD,
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local list = create("ScrollingFrame", {
			Size = UDim2.new(1, -28, 1, -128),
			Position = UDim2.new(0, 14, 0, 114),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = C.stroke,
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, infoCard)
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 4),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, list)
		V.spoofList = list

		V.spoofEmpty = label(list, {
			Size = UDim2.new(1, -4, 0, 28),
			Text = "No target yet.",
			TextSize = 11,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = 1,
		})

		function GUI.refreshSpoof()
			if not V.spoofList then return end
			for _, child in ipairs(V.spoofList:GetChildren()) do
				if child.Name == "TargetItem" then child:Destroy() end
			end

			local spoof = State.playerSpoof
			if V.spoofAvatarToggle then V.spoofAvatarToggle.Set(spoof ~= nil) end
			if V.spoofNameToggle then V.spoofNameToggle.Set(State.profileSpoofName == true) end
			if V.spoofUserToggle then V.spoofUserToggle.Set(State.profileSpoofUser == true) end
			if V.spoofShotToggle then V.spoofShotToggle.Set(State.profileSpoofShot ~= false) end
			if V.spoofEmpty then V.spoofEmpty.Visible = (spoof == nil) end
			if V.spoofImage then V.spoofImage.Image = spoof and spoof.headshot or "" end

			if not spoof then
				V.spoofTitle.Text = "NOTHING LOADED"
				V.spoofMeta.Text = "Enter a name above and hit APPLY."
				V.spoofCount.Text = "0 ITEMS"
				return
			end

			local title = spoof.displayName or spoof.name or "?"
			if spoof.displayName and spoof.name and spoof.displayName ~= spoof.name then
				title = spoof.displayName .. " (@" .. spoof.name .. ")"
			end
			V.spoofTitle.Text = title

			local bits = { "User " .. tostring(spoof.userId) }
			if spoof.rig then table.insert(bits, tostring(spoof.rig)) end
			if spoof.accessories and spoof.accessories > 0 then
				table.insert(bits, spoof.accessories .. " accessories")
			end
			V.spoofMeta.Text = table.concat(bits, "   ")

			local outfit = spoof.outfit or {}
			V.spoofCount.Text = tracking(#outfit .. " item" .. (#outfit == 1 and "" or "s"))

			for index, entry in ipairs(outfit) do
				local row = label(V.spoofList, {
					Size = UDim2.new(1, -4, 0, 22),
					Text = tostring(entry.name or entry.kind or "item") .. "   " .. tostring(entry.id),
					TextSize = 11,
					TextColor3 = C.sub,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					LayoutOrder = index + 1,
				})
				row.Name = "TargetItem"
			end
		end

		spoofLookup = function(query, thenApply)
			query = tostring(query or "")
			if query == "" then
				GUI.setStatus("Enter a username or user id.", "warn")
				return
			end
			loadBtn.Text = "..."
			GUI.setStatus("Reading " .. query .. "'s avatar ...", "info")

			task.spawn(function()
				local ok, target, err = pcall(PlayerLookup.fetch, query)
				loadBtn.Text = "APPLY"
				if not ok then
					GUI.setStatus("Lookup failed: " .. tostring(target), "err")
					return
				end
				if not target then
					GUI.setStatus("Lookup failed: " .. tostring(err), "err")
					return
				end

				V.spoofTarget = target
				if not thenApply then
					GUI.setStatus("Found " .. tostring(target.name) .. " (" .. tostring(target.rig) .. "). Hit APPLY.", "ok")
					return
				end

				local okApply, applied, why, mode = pcall(PlayerLookup.apply, target)
				if not okApply or not applied then
					GUI.setStatus("Spoof failed: " .. tostring(okApply and why or applied), "err")
					return
				end

				State.profileSpoofName, State.profileSpoofUser, State.profileSpoofShot = true, true, true
				Config.save()
				ProfileSpoof.apply()
				GUI.refresh()
				GUI.refreshSpoof()
				GUI.refreshOutfits()
				local note = ModCheck.note()
				local text = "Spoofing " .. tostring(target.name) .. "."
				if mode and string.find(tostring(mode), "^engine") then
					text = text .. " Engine applied the full description."
				else
					text = text .. " Copied manually (" .. tostring(mode) .. ")."
				end
				local skipped = State.playerSpoof and State.playerSpoof.failed or 0
				if skipped > 0 then
					text = text .. " " .. skipped .. " accessory slot(s) refused by the rig."
				end
				if note then text = text .. " " .. note end
				GUI.setStatus(text, note and "warn" or "ok")
			end)
		end

		spoofFromBox = function()
			spoofLookup(targetBox.Text, true)
		end

		loadBtn.MouseButton1Click:Connect(function() spoofFromBox() end)
		targetBox.FocusLost:Connect(function(enter) if enter then spoofFromBox() end end)

		restoreBtn.MouseButton1Click:Connect(function()
			PlayerLookup.restore()
			State.profileSpoofName, State.profileSpoofUser = false, false
			ProfileSpoof.restore()
			V.spoofTarget = nil
			targetBox.Text = ""
			Config.save()
			GUI.refreshSpoof()
			GUI.refresh()
			GUI.setStatus("Back to your own avatar and profile.", "ok")
		end)

		outfitBtn.MouseButton1Click:Connect(function()
			local spoof = State.playerSpoof
			if not spoof or not spoof.outfit or #spoof.outfit == 0 then
				GUI.setStatus("Spoof someone first.", "warn")
				return
			end
			local outfit = Config.snapshotOutfit(spoof.name .. " avatar", spoof.outfit, false)
			GUI.refreshOutfits()
			GUI.setStatus('Saved "' .. tostring(outfit.name) .. '" to Saved Avatars.', "ok")
		end)

		V.spoofTarget = State.playerSpoof
		GUI.refreshSpoof()
	end

	local function startKeyCapture(onCaptured, onCancel)
		if keyListening then return end
		keyListening = true

		local conn
		local function finish(keyCode)
			keyListening = false
			Util.disconnect(conn)
			if keyCode then
				onCaptured(keyCode)
			elseif onCancel then
				onCancel()
			end
		end

		conn = UIS.InputBegan:Connect(function(input, gameProcessed)
			if _G.__AVATAR_CHANGER_DEBUG then
				_G.__AVATAR_CHANGER_DEBUG.captureFired = (_G.__AVATAR_CHANGER_DEBUG.captureFired or 0) + 1
				_G.__AVATAR_CHANGER_DEBUG.captureProcessed = gameProcessed
				_G.__AVATAR_CHANGER_DEBUG.captureKey = tostring(input and input.KeyCode and input.KeyCode.Name)
			end
			if gameProcessed then return end
			local keyCode = input.KeyCode
			if not keyCode or keyCode == Enum.KeyCode.Unknown then return end
			if keyCode == Enum.KeyCode.Escape then
				finish(nil)
				return
			end
			if keyCapturesText(keyCode) then
				GUI.setStatus("Pick a key that is not a letter or number.", "warn")
				return
			end
			finish(keyCode)
		end)

		task.delay(6, function()
			if keyListening and conn then
				finish(nil)
			end
		end)
	end

	local function buildConfig()
		local page = V.pageByIndex[8]

		local left = create("Frame", {
			Size = UDim2.new(0, 430, 1, -24),
			Position = UDim2.new(0, 14, 0, 12),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(left, 8)
		stroke(left)

		local right = create("Frame", {
			Size = UDim2.new(1, -458, 1, -24),
			Position = UDim2.new(0, 444, 0, 12),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(right, 8)
		stroke(right)

		sectionHead(left, "Configs", 14, 12, 160)

		local nameBox = textField(left, {
			Size = UDim2.new(1, -28, 0, 30),
			Position = UDim2.new(0, 14, 0, 34),
			PlaceholderText = "config name",
			TextSize = 13,
		})
		nameBox.Text = Config.presetName()
		V.configName = nameBox

		local listHost = create("Frame", {
			Size = UDim2.new(1, -28, 1, -230),
			Position = UDim2.new(0, 14, 0, 72),
			BackgroundColor3 = C.card,
			BorderSizePixel = 0,
			ClipsDescendants = true,
		}, left)
		corner(listHost, 6)
		stroke(listHost)
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, 2),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, listHost)
		V.configList = listHost
		V.configRows = {}

		local function renderList()
			for _, row in ipairs(V.configRows) do Util.destroy(row) end
			V.configRows = {}

			local names = Config.list()
			if #names == 0 then
				local empty = label(listHost, {
					Size = UDim2.new(1, -12, 0, 24),
					Position = UDim2.new(0, 6, 0, 6),
					Text = "no saved configs yet",
					TextSize = 11,
					TextColor3 = C.muted,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 1,
				})
				table.insert(V.configRows, empty)
				return
			end

			for index, name in ipairs(names) do
				local row = create("TextButton", {
					Size = UDim2.new(1, -8, 0, 24),
					BackgroundColor3 = C.card,
					Text = "",
					AutoButtonColor = false,
					LayoutOrder = index,
				}, listHost)
				corner(row, 4)
				label(row, {
					Size = UDim2.new(1, -12, 1, 0),
					Position = UDim2.new(0, 8, 0, 0),
					Text = (name == State.autoload) and (name .. "   (autoload)") or name,
					TextSize = 11,
					TextColor3 = (name == Config.presetName()) and TEXT or C.sub,
					TextXAlignment = Enum.TextXAlignment.Left,
				})
				row.MouseButton1Click:Connect(function()
					if isBuried(row) then return end
					nameBox.Text = name
				end)
				row.MouseEnter:Connect(function()
					if isBuried(row) then return end
					row.BackgroundColor3 = C.cardHover
				end)
				row.MouseLeave:Connect(function()
					if isBuried(row) then return end
					row.BackgroundColor3 = C.card
				end)
				table.insert(V.configRows, row)
			end
		end
		V.renderConfigList = renderList
		renderList()

		local function configName()
			local text = (nameBox.Text or ""):gsub("^%s+", ""):gsub("%s+$", "")
			if text == "" then text = "default" end
			return text
		end

		local function afterChange()
			Config.save()
			renderList()
			GUI.refresh()
			if GUI.refreshSpoof then GUI.refreshSpoof() end
		end

		local halfW = 196
		local saveBtn = solidButton(left, {
			Size = UDim2.new(0, halfW, 0, 28),
			Position = UDim2.new(0, 14, 1, -124),
			Text = "SAVE",
			primary = true,
		})
		local loadBtn = solidButton(left, {
			Size = UDim2.new(0, halfW, 0, 28),
			Position = UDim2.new(0, 218, 1, -124),
			Text = "LOAD",
		})
		local deleteBtn = solidButton(left, {
			Size = UDim2.new(0, halfW, 0, 28),
			Position = UDim2.new(0, 14, 1, -92),
			Text = "DELETE",
		})
		local refreshBtn = solidButton(left, {
			Size = UDim2.new(0, halfW, 0, 28),
			Position = UDim2.new(0, 218, 1, -92),
			Text = "REFRESH",
		})

		saveBtn.MouseButton1Click:Connect(function()
			if isBuried(saveBtn) then return end
			local ok, note = Config.savePreset(configName())
			renderList()
			GUI.setStatus(ok and ("Saved config " .. configName() .. (note == "memory only" and " (session only)." or "."))
				or ("Save failed: " .. tostring(note)), ok and "ok" or "err")
		end)

		loadBtn.MouseButton1Click:Connect(function()
			if isBuried(loadBtn) then return end
			local ok, applied, failed = Config.loadPreset(configName())
			if not ok then
				GUI.setStatus("No config named " .. configName() .. ".", "warn")
				return
			end
			afterChange()
			local text = "Loaded " .. configName() .. " (" .. tostring(applied) .. " setting(s)"
			if failed and failed > 0 then text = text .. ", " .. failed .. " failed" end
			GUI.setStatus(text .. ").", "ok")
		end)

		deleteBtn.MouseButton1Click:Connect(function()
			if isBuried(deleteBtn) then return end
			local ok, note = Config.deletePreset(configName())
			renderList()
			GUI.setStatus(ok and ("Deleted config " .. configName() .. ".")
				or ("Delete failed: " .. tostring(note)), ok and "ok" or "warn")
		end)

		refreshBtn.MouseButton1Click:Connect(function()
			if isBuried(refreshBtn) then return end
			renderList()
			GUI.setStatus("Config list refreshed.", "info")
		end)

		local autoloadBtn = solidButton(left, {
			Size = UDim2.new(0, halfW, 0, 26),
			Position = UDim2.new(0, 14, 1, -60),
			Text = "AUTOLOAD ON",
			TextSize = 10,
		})
		autoloadBtn.MouseButton1Click:Connect(function()
			if isBuried(autoloadBtn) then return end
			local ok, note = Config.setAutoload(configName())
			GUI.setStatus(ok and ("Autoload set to " .. tostring(note) .. ".")
				or ("Autoload failed: " .. tostring(note)), ok and "ok" or "warn")
		end)

		local clearAutoloadBtn = solidButton(left, {
			Size = UDim2.new(0, halfW, 0, 26),
			Position = UDim2.new(0, 218, 1, -60),
			Text = "AUTOLOAD OFF",
			TextSize = 10,
		})
		clearAutoloadBtn.MouseButton1Click:Connect(function()
			if isBuried(clearAutoloadBtn) then return end
			Config.clearAutoload()
			GUI.setStatus("Autoload cleared.", "info")
		end)

		sectionHead(right, "Files", 14, 12, 120)

		local pathLabel = label(right, {
			Size = UDim2.new(1, -28, 0, 46),
			Position = UDim2.new(0, 14, 0, 34),
			Text = tostring(Config.path or "config unavailable"),
			TextSize = 10,
			TextColor3 = C.muted,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		pathLabel.Text = tostring(Config.path) .. "\n" .. tostring(Config.assetPath)
			.. "\n" .. tostring(Config.presetFolder) .. "/name.json"
		V.configPath = pathLabel

		local function quick(lines)
			local box = label(right, {
				Size = UDim2.new(1, -28, 1, -140),
				Position = UDim2.new(0, 14, 0, 88),
				Text = table.concat(lines, "\n"),
				TextSize = 11,
				TextColor3 = C.sub,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
			})
			return box
		end

		local summary = quick({ "loading..." })
		V.configSummary = summary

		local function renderSummary()
			local lines = {}
			table.insert(lines, "worn ids      " .. #Config.assetIds(State.worn))
			for _, entry in ipairs(State.worn) do
				table.insert(lines, "  " .. tostring(entry.id) .. "  " .. tostring(entry.kind or "?"))
			end
			table.insert(lines, "")
			table.insert(lines, "outfits       " .. #State.outfits)
			for _, outfit in ipairs(State.outfits) do
				table.insert(lines, "  " .. tostring(outfit.name) .. "  " .. #Config.assetIds(outfit.worn))
			end
			if State.playerSpoof then
				table.insert(lines, "")
				table.insert(lines, "spoof         " .. tostring(State.playerSpoof.name))
				for _, entry in ipairs(State.playerSpoof.outfit or {}) do
					table.insert(lines, "  " .. tostring(entry.id))
				end
			end
			summary.Text = table.concat(lines, "\n")
		end
		V.renderConfigSummary = renderSummary
		renderSummary()

		local writeBtn = solidButton(right, {
			Size = UDim2.new(0, 112, 0, 28),
			Position = UDim2.new(0, 256, 1, -38),
			TextSize = 10,
			Text = "WRITE ASSETS",
		})
		local copyBtn = solidButton(right, {
			Size = UDim2.new(0, 112, 0, 28),
			Position = UDim2.new(0, 135, 1, -38),
			TextSize = 10,
			Text = "COPY IDS",
		})
		local refreshSide = solidButton(right, {
			Size = UDim2.new(0, 112, 0, 28),
			Position = UDim2.new(0, 14, 1, -38),
			TextSize = 10,
			Text = "REFRESH",
		})

		writeBtn.MouseButton1Click:Connect(function()
			if isBuried(writeBtn) then return end
			local ok, note = Config.writeAssets()
			GUI.setStatus(ok and ("Asset ids written to " .. tostring(note)) or
				("Could not write: " .. tostring(note)), ok and "ok" or "warn")
		end)

		copyBtn.MouseButton1Click:Connect(function()
			if isBuried(copyBtn) then return end
			local ids = Config.assetIds(State.worn)
			local text = table.concat(ids, ",")
			local setclipboard = Exec.get("setclipboard")
			if setclipboard then
				local ok = pcall(setclipboard, text)
				GUI.setStatus(ok and ("Copied " .. #ids .. " id(s).") or "Clipboard refused.",
					ok and "ok" or "warn")
			else
				GUI.setStatus(text == "" and "Nothing worn." or text, "info")
			end
		end)

		refreshSide.MouseButton1Click:Connect(function()
			if isBuried(refreshSide) then return end
			renderSummary()
			renderList()
			GUI.setStatus("Refreshed.", "info")
		end)

		V.refreshConfig = function()
			if V.renderConfigList then V.renderConfigList() end
			if V.renderConfigSummary then V.renderConfigSummary() end
		end
	end

	Config.setShaders = function(on)
		if on then
			local ok, note = Shaders.apply()
			return ok, note
		end
		Shaders.revert()
		return true
	end

	local function buildLook()
		local page = V.pageByIndex[7]

		local left = create("Frame", {
			Size = UDim2.new(0, 430, 1, -118),
			Position = UDim2.new(0, 14, 0, 12),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(left, 8)
		stroke(left)

		local right = create("Frame", {
			Size = UDim2.new(1, -458, 1, -118),
			Position = UDim2.new(0, 444, 0, 12),
			BackgroundColor3 = C.panel,
			BorderSizePixel = 0,
		}, page)
		corner(right, 8)
		stroke(right)

		-- left: the avatar switches, then the whole shader block
		sectionHead(left, "Avatar", 14, 12, 120)
		V.headlessToggle = makeToggle(left, UDim2.new(0, 12, 0, 28),
			"Headless head", "hide head and face", State.headless, function(on)
				State.headless = on
				if on then
					Avatar.applyHeadless()
				else
					Avatar.revertHeadless()
				end
				Config.save()
				GUI.refresh()
			end)

		V.korbloxToggle = makeToggle(left, UDim2.new(0, 12, 0, 78),
			"Korblox leg", "right leg stand-in", State.korblox, function(on)
				State.korblox = on
				local ok, result = pcall(on and Avatar.applyKorblox or Avatar.revertKorblox)
				Config.save()
				if not ok then
					GUI.setStatus("Korblox error: " .. tostring(result), "err")
				elseif on and result ~= "STANDIN" then
					GUI.setStatus("Korblox could not be applied.", "err")
				else
					GUI.setStatus(on and "Korblox leg applied." or "Korblox removed.", on and "ok" or "info")
				end
				GUI.refresh()
			end)


		local lookCard = create("Frame", {
			Size = UDim2.new(1, -24, 0, 148),
			Position = UDim2.new(0, 12, 0, 132),
			BackgroundColor3 = C.card,
			BorderSizePixel = 0,
		}, left)
		corner(lookCard, 6)
		stroke(lookCard)

		sectionHead(lookCard, "Shaders", 14, 10, 160)
		label(lookCard, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 24),
			Text = "Bloom, rays, colour and depth - client side only.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		rule(lookCard, 14, 42)

		V.shaderToggle = makeToggle(lookCard, UDim2.new(0, 12, 0, 48),
			"Shaders / RTX", "bloom, rays, colour, depth of field", State.shaderOn == true, function(on)
				local ok, note = Shaders.toggle(on)
				Config.save()
				if on and not ok then
					GUI.setStatus("Lighting refused: " .. tostring(note or "unknown") .. ".", "warn")
				elseif on then
					GUI.setStatus("Shaders on - post-processing applied.", "ok")
				else
					GUI.setStatus("Shaders off - lighting restored.", "ok")
				end
			end)

		local levels = { "OFF", "LOW", "MED", "HIGH", "MAX" }
		local levelsBtn = solidButton(lookCard, {
			Size = UDim2.new(0, 120, 0, 24),
			Position = UDim2.new(0, 14, 0, 104),
			Text = tracking("Strength") .. "  " .. levels[State.shaderLevel or 3],
			TextSize = 10,
		})
		levelsBtn.MouseButton1Click:Connect(function()
			if isBuried(levelsBtn) then return end
			if not State.shaderOn then
				GUI.setStatus("Turn Shaders / RTX on first.", "warn")
				return
			end
			State.shaderLevel = ((State.shaderLevel or 3) % #levels) + 1
			if State.shaderLevel == 1 then State.shaderLevel = 2 end
			local ok = Shaders.intensity(State.shaderLevel)
			levelsBtn.Text = tracking("Strength") .. "  " .. levels[State.shaderLevel]
			Config.save()
			GUI.setStatus(ok and ("Shader strength: " .. levels[State.shaderLevel] .. ".")
				or "Shaders are off.", ok and "ok" or "warn")
		end)

		label(lookCard, {
			Size = UDim2.new(1, -160, 0, 24),
			Position = UDim2.new(0, 144, 0, 104),
			Text = "Post-processing is client side only.",
			TextSize = 9,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		-- right: the hide key, then what the window does
		sectionHead(right, "Hide key", 14, 12, 120)
		label(right, {
			Size = UDim2.new(1, -28, 0, 12),
			Position = UDim2.new(0, 14, 0, 26),
			Text = "Click change, then press the key you want.",
			TextSize = 10,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local keyPill = create("Frame", {
			Size = UDim2.new(0, 150, 0, 30),
			Position = UDim2.new(0, 14, 0, 44),
			BackgroundColor3 = C.card,
			BorderSizePixel = 0,
		}, right)
		corner(keyPill, 6)
		stroke(keyPill)
		V.keyPill = label(keyPill, {
			Size = UDim2.new(1, -16, 1, 0),
			Position = UDim2.new(0, 10, 0, 0),
			Text = tracking(keyName(activeHideKey())),
			Font = FONT_BOLD,
			TextSize = 11,
			TextColor3 = TEXT,
			TextXAlignment = Enum.TextXAlignment.Left,
		})

		local rebindBtn = solidButton(right, {
			Size = UDim2.new(0, 92, 0, 30),
			Position = UDim2.new(0, 172, 0, 44),
			Text = "CHANGE KEY",
			TextSize = 10,
		})
		local resetKeyBtn = solidButton(right, {
			Size = UDim2.new(0, 74, 0, 30),
			Position = UDim2.new(0, 270, 0, 44),
			Text = "RESET",
			TextSize = 10,
		})

		rebindBtn.MouseButton1Click:Connect(function()
			if keyListening then return end
			V.keyPill.Text = tracking("press a key")
			GUI.setStatus("Listening for a key... Escape cancels.", "info")
			startKeyCapture(function(keyCode)
				local bound = applyHideKey(keyCode)
				GUI.setStatus("Hide key set to " .. bound .. ".", "ok")
			end, function()
				if V.keyPill then V.keyPill.Text = tracking(keyName(activeHideKey())) end
				GUI.setStatus("Rebind cancelled.", "info")
			end)
		end)

		resetKeyBtn.MouseButton1Click:Connect(function()
			local bound = applyHideKey(DEFAULT_HIDE_KEY)
			GUI.setStatus("Hide key reset to " .. bound .. ".", "ok")
		end)

		rule(right, 14, 88)
		sectionHead(right, "Controls", 14, 100, 120)
		local controls = {
			{ keyName(activeHideKey()), "show or hide the window" },
			{ "Top bar", "drag to move the window" },
			{ "-", "collapse to the title bar" },
			{ "×", "close the window" },
		}
		for index, pair in ipairs(controls) do
			local y = 118 + (index - 1) * 24
			label(right, {
				Size = UDim2.new(0, 100, 0, 14),
				Position = UDim2.new(0, 14, 0, y),
				Text = pair[1],
				Font = FONT_BOLD,
				TextSize = 11,
				TextColor3 = TEXT,
				TextXAlignment = Enum.TextXAlignment.Left,
			})
			label(right, {
				Size = UDim2.new(1, -140, 0, 14),
				Position = UDim2.new(0, 120, 0, y),
				Text = pair[2],
				TextSize = 11,
				TextColor3 = C.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
			})
		end

		rule(right, 14, 212)
		sectionHead(right, "Session", 14, 224, 120)
		label(right, {
			Size = UDim2.new(1, -28, 0, 44),
			Position = UDim2.new(0, 14, 0, 240),
			Text = "Nothing here leaves your client: the avatar, the switches and the shaders are local. Saves go to the executor workspace when a file API exists, otherwise the session only.",
			TextSize = 9,
			TextColor3 = C.muted,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		})

		-- footer: what the changer does for this session, and how big the window is
		V.changerToggle = makeToggle(page, UDim2.new(0, 14, 1, -100),
			"Avatar changer", "wear items from this script", State.changerEnabled ~= false, function(on)
				State.changerEnabled = on
				if on then
					if State.playerSpoof then
						PlayerLookup.restore()
						State.profileSpoofName, State.profileSpoofUser = false, false
						ProfileSpoof.restore()
						GUI.refreshSpoof()
					end
					pcall(Avatar.reapplyWorn)
					pcall(Avatar.refreshHeadVisuals)
					pcall(Avatar.notifyRig)
					GUI.setStatus("Avatar changer on - spoofer off.", "ok")
				else
					pcall(Avatar.suspendLook)
					pcall(Avatar.refreshHeadVisuals)
					pcall(Avatar.notifyRig)
					GUI.setStatus("Avatar changer off - worn items hidden, spoofer free to apply.", "info")
				end
				Config.save()
				GUI.refresh()
				if GUI.refreshSpoof then GUI.refreshSpoof() end
			end, UDim2.new(0, 336, 0, 44))

		V.autoToggle = makeToggle(page, UDim2.new(0, 422, 1, -100),
			"Auto-restore", "reload look on join", State.autoRestore ~= false, function(on)
				State.autoRestore = on
				local ok, note = Config.save()
				if on then
					if ok and note == "memory only" then
						GUI.setStatus("Auto-restore on (session only - no file API).", "warn")
					else
						GUI.setStatus(ok and "Auto-restore on - look saved." or ("Save failed: " .. tostring(note)),
							ok and "ok" or "warn")
					end
				else
					GUI.setStatus("Auto-restore off - look will not reload.", "info")
				end
			end, UDim2.new(0, 336, 0, 44))

		local scaleBtn = solidButton(page, {
			Size = UDim2.new(0, 120, 0, 24),
			Position = UDim2.new(1, -134, 1, -40),
			Text = "UI SCALE  100%",
			TextSize = 10,
		})
		local scaleSteps = { 0.75, 0.85, 0.95, 1, 1.1, 1.25 }
		local function nearestScale(value)
			local best, gap = 1, math.huge
			for _, step in ipairs(scaleSteps) do
				local distance = math.abs(step - (tonumber(value) or 1))
				if distance < gap then best, gap = step, distance end
			end
			return best
		end
		local function showScale()
			scaleBtn.Text = "UI SCALE  " .. string.format("%d%%", math.floor(nearestScale(State.uiScale) * 100 + 0.5))
		end
		showScale()
		scaleBtn.MouseButton1Click:Connect(function()
			if isBuried(scaleBtn) then return end
			local current = nearestScale(State.uiScale)
			local nextIndex = 1
			for index, step in ipairs(scaleSteps) do
				if math.abs(step - current) < 0.001 then
					nextIndex = (index % #scaleSteps) + 1
					break
				end
			end
			State.uiScale = scaleSteps[nextIndex]
			showScale()
			if V.applyUiScale then V.applyUiScale() end
			Config.save()
			GUI.setStatus("UI scale " .. scaleBtn.Text:gsub("UI SCALE%s+", "") .. ".", "ok")
		end)
	end

	local wearing = {}

	function GUI.wearItem(item)
		if wearing[item.id] then return end
		wearing[item.id] = true
		GUI.setStatus("Loading " .. tostring(item.name) .. " ...", "info")

		task.spawn(function()
			local ok, success, how = pcall(Avatar.wear, item.id, {
				name = item.name,
				assetType = item.assetType,
				itemType = item.itemType,
				kind = item.kind,
				headAssetId = item.headAssetId,
				headBundleId = item.bundleId,
				headType = item.headType,
			})
			if ok and success then
				GUI.setStatus("Worn: " .. tostring(item.name) .. " (" .. tostring(how) .. ")", "ok")
			else
				GUI.setStatus("Failed: " .. tostring(ok and how or success), "err")
			end
			wearing[item.id] = nil
			GUI.refresh()
		end)
	end

	function wearById()
		local id = tonumber(V.idBox.Text)
		if not id then
			GUI.setStatus("Enter a numeric asset or bundle id.", "warn")
			return
		end
		if wearing[id] then return end
		wearing[id] = true
		V.idBtn.Text = "..."
		GUI.setStatus("Looking up " .. id .. " ...", "info")

		task.spawn(function()
			local itemName = "Asset " .. id
			local ok, success, how

			local bundle = Http.getJson("/v1/bundles/" .. tostring(id) .. "/details")
			if bundle and bundle.bundleType == "AvatarAnimations" then
				itemName = bundle.name or itemName
				ok, success, how = pcall(Avatar.wear, id, {
					name = itemName,
					itemType = "Bundle",
					kind = "animation",
				})
			else
				local info = Http.getJson("/v2/assets/" .. tostring(id) .. "/details", "economy")
				local assetType = info and (info.AssetTypeId or info.assetTypeId)
				if info then itemName = info.Name or info.name or itemName end

				local meta = { name = itemName, assetType = assetType, itemType = "Asset" }
				if assetType == 17 or assetType == 79 then
					meta.kind = "head"
					meta.headAssetId = id
					meta.headType = (assetType == 17) and "default" or "dynamic"
				end
				ok, success, how = pcall(Avatar.wear, id, meta)
			end

			if ok and success then
				GUI.setStatus("Worn: " .. tostring(itemName) .. " (" .. tostring(how) .. ")", "ok")
			else
				GUI.setStatus("Failed: " .. tostring(ok and how or success), "err")
			end
			wearing[id] = nil
			V.idBtn.Text = "WEAR"
			GUI.refresh()
		end)
	end

	function GUI.refresh()
		if not V.main then return end

		if V.headlessToggle then V.headlessToggle.Set(State.headless) end
		if V.korbloxToggle then V.korbloxToggle.Set(State.korblox) end
		if V.autoToggle then V.autoToggle.Set(State.autoRestore ~= false) end

		local rig = Avatar.getRigType()
		V.rigChip.Text = tracking("Rig " .. string.upper(rig or "?"))
		V.rigChip.TextColor3 = rig and TEXT or C.muted

		local count = #State.worn + (State.headless and 1 or 0) + (State.korblox and 1 or 0)
		V.countChip.Text = tracking(count .. (count == 1 and " item" or " items"))

		if V.refreshWornMarks then V.refreshWornMarks() end
		if V.wearList then GUI.refreshWearList() end
		GUI.refreshActive()
	end

	function GUI.unload(reason)
		if State.unloaded then return end
		State.unloaded = true
		if State.pixelFlagsAPI then pcall(State.pixelFlagsAPI.destroy); State.pixelFlagsAPI = nil end
		if not State.playerSpoof then pcall(Avatar.suspendLook) end
		State.uiConns = State.uiConns or {}
		for connection in pairs(State.grave) do
			if typeof(connection) == "RBXScriptConnection" then pcall(function() connection:Disconnect() end) end
		end
		for _, connection in ipairs(State.uiConns) do
			bury(connection)
			pcall(function() connection:Disconnect() end)
		end
		State.uiConns = {}
		for _, name in ipairs({ "charConn", "appearanceConn", "watchdogConn", "weldConn", "headGuardConn",
			"hideConn", "rigConn", "shaderGuardConn", "shaderLightingConn", "shaderLightingRemovedConn" }) do
			bury(State[name])
			if State[name] then pcall(function() State[name]:Disconnect() end) end
		end
		pcall(function() RunService:UnbindFromRenderStep("IceAvatarHeadGuard") end)
		pcall(function() RunService:UnbindFromRenderStep("IceAvatarHeadGuardV2") end)
		pcall(Avatar.stopAnimations)
		pcall(ProfileSpoof.stop)
		if State.shaderOn then pcall(Shaders.revert) end
		pcall(Avatar.refreshHeadVisuals)

		if V.screenGui then pcall(function() V.screenGui:Destroy() end) end
		for _, name in ipairs({ "PixelAvatarChanger", "IcesAvatarChanger" }) do
			pcall(function()
				local gui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
				local existing = gui and gui:FindFirstChild(name)
				if existing then existing:Destroy() end
			end)
		end
		pcall(function()
			local core = game:GetService("CoreGui")
			local existing = core and core:FindFirstChild("PixelAvatarChanger")
			if existing then existing:Destroy() end
		end)
		V = {}
		toastHost = nil
		Avatar.setRigListener(nil)
		pcall(Config.flush)
		print("[Pixel] Unloaded" .. (reason and (" - " .. tostring(reason)) or "") .. ".")
	end

	function GUI.teardown()
		if State.pixelFlagsAPI then pcall(State.pixelFlagsAPI.destroy); State.pixelFlagsAPI = nil end
		for _, connection in ipairs(State.uiConns or {}) do Util.disconnect(connection) end
		State.uiConns = {}
		if V.screenGui then pcall(function() V.screenGui:Destroy() end) end
		toastHost = nil
		V = {}
	end

	function GUI.build()
		buildShell()
		buildTabBar()
		buildPages()
		buildCatalog()
		buildItems()
		buildPreview()
		buildSaved()
		buildSpoofer()
		buildWearId()
		buildLook()
		buildConfig()
		buildToast()
		if State.pixelFlagsAPI then pcall(State.pixelFlagsAPI.destroy) end
		local flagsOk, flagsResult = pcall(startPixelFlags, V.pageByIndex[9])
		if flagsOk then
			State.pixelFlagsAPI = flagsResult
		else
			State.pixelFlagsAPI = nil
			warn("[Pixel] FFlags editor could not start: " .. tostring(flagsResult))
			GUI.setStatus("FFlags editor failed to start; see console.", "warn")
		end

		Market.onStatus = function(message, kind)
			GUI.setStatus(message, kind)
		end
		Market.onResults = function(items, page, hasNext)
			V.renderResults(items)
			V.pageLabel.Text = tracking("Page " .. tostring(page) .. "   /   " .. #items .. " items")
		end
		Market.onBusy = function(busy)
			V.searchBtn.Text = busy and "..." or "SEARCH"
		end

		Avatar.setRigListener(function() GUI.refresh() end)
		if State.profileSpoofName == true or State.profileSpoofUser == true
			or (State.profileSpoofShot ~= false and State.playerSpoof ~= nil) then
			task.spawn(function()
				task.wait(1)
				pcall(ProfileSpoof.apply)
			end)
		end
		local wantedTab = tonumber(State.activeTab)
		if not wantedTab or not TABS[wantedTab] then wantedTab = 1 end
		GUI.selectTab(wantedTab, true)
		GUI.refresh()

		switchesArmed = true
		State.armSwitches = function()
			local mine = deferredSwitches
			deferredSwitches = {}
			switchesArmed = true
			for _, call in ipairs(mine or {}) do pcall(call) end
		end
	end
end

do
	local previous = State
	local replacing = not previous.unloaded
	previous.unloaded = true

	-- anything the last instance left behind answers to this table
	for connection in pairs(previous.grave or {}) do
		pcall(function() connection:Disconnect() end)
	end
	for _, connection in ipairs(previous.uiConns or {}) do
		previous.grave[connection] = true
		pcall(function() connection:Disconnect() end)
	end
	for _, key in ipairs({ "charConn", "appearanceConn", "watchdogConn", "weldConn", "headGuardConn",
		"hideConn", "rigConn", "renderBind" }) do
		local connection = previous[key]
		if connection then
			previous.grave[connection] = true
			pcall(function() connection:Disconnect() end)
			previous[key] = nil
		end
	end
	previous.uiConns = {}
	previous.wornInst = {}
	pcall(function() RunService:UnbindFromRenderStep("IceAvatarHeadGuard") end)
	pcall(function() RunService:UnbindFromRenderStep("IceAvatarHeadGuardV2") end)

	for _, name in ipairs({ "PixelAvatarChanger", "IcesAvatarChanger", "ShaderTogglePanel" }) do
		pcall(function()
			local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
			local existing = playerGui and playerGui:FindFirstChild(name)
			if existing then existing:Destroy() end
			local core = game:GetService("CoreGui")
			local inCore = core and core:FindFirstChild(name)
			if inCore then inCore:Destroy() end
		end)
	end

	if replacing then
		pcall(function()
			local previousLook = previous.worn
			if type(previousLook) == "table" and #previousLook > 0 then
				State.pendingRestore = {}
				for _, entry in ipairs(previousLook) do table.insert(State.pendingRestore, entry) end
			end
		end)
	end

	State.unloaded = false
	State.grave = {}
	pcall(function() ProfileSpoof.stop() end)
end

-- ==========================================================================
-- 12. STARTUP - boot cleanup, event wiring, first paint
-- ==========================================================================
do
	Util.disconnect(State.charConn)
	Util.disconnect(State.appearanceConn)
	Util.disconnect(State.watchdogConn)
	Util.disconnect(State.weldConn)
	Util.disconnect(State.headGuardConn)
	for _, connection in ipairs(State.uiConns or {}) do Util.disconnect(connection) end
	State.uiConns = {}
	pcall(function() RunService:UnbindFromRenderStep("IceAvatarHeadGuard") end)
	pcall(function() RunService:UnbindFromRenderStep("IceAvatarHeadGuardV2") end)
	pcall(function() RunService:UnbindFromRenderStep("PixelShaderGuard") end)
	pcall(Avatar.stopAnimations)
	pcall(Config.flush)
	pcall(ProfileSpoof.stop)

	local restoredCount, restoreNote
	if not State.sessionLive then
		local ok, result = Config.loadIntoState()
		if ok then
			restoredCount = result
		else
			restoreNote = result
		end
		end
	State.sessionLive = true

	GUI.build()
	if State.armSwitches then State.armSwitches() end
	Avatar.startWatchdog()

	local function spoofTarget()
		if State.spoofPersist == false then return nil end
		local spoof = State.playerSpoof
		if not spoof or not spoof.userId then return nil end
		return spoof
	end

	local function reapplyLook()
		local spoof = spoofTarget()
		if spoof then
			local character = LocalPlayer.Character
			if not character then return false end
			local ok, result = pcall(Avatar.spoofAvatar, spoof.userId, character, true)
			return ok and result == true
		end
		if State.changerEnabled == false then return false end
		local pending = State.pendingRestore
		State.pendingRestore = nil
		if type(pending) == "table" and #pending > 0 then
			pcall(Avatar.applyLook, pending, State.headless, State.korblox)
		end
		pcall(Avatar.reapplyWorn)
		if State.headless then pcall(Avatar.applyHeadless) end
		return false
	end
	Avatar.reapplyLook = reapplyLook

	local reapplyToken = 0
	local function scheduleReapply(delay)
		reapplyToken = reapplyToken + 1
		local token = reapplyToken
		task.delay(delay, function()
			if token ~= reapplyToken then return end
			local character = LocalPlayer.Character
			if not character or not character.Parent then return end

			pcall(Avatar.cleanupStrayKorblox, character)
			if State.korblox then pcall(Avatar.applyKorblox) end
			reapplyLook()
			Avatar.refreshHeadVisuals()
			Avatar.notifyRig()
			GUI.refresh()
		end)
		end

	State.charConn = LocalPlayer.CharacterAdded:Connect(function(character)
		pcall(Config.flush)
		pcall(Avatar.stopAnimations)
		character:WaitForChild("Humanoid", 10)
		character:WaitForChild("Head", 10)
		scheduleReapply(0.8)
		end)

	State.appearanceConn = LocalPlayer.CharacterAppearanceLoaded:Connect(function(character)
		if character ~= LocalPlayer.Character then return end
		scheduleReapply(0.25)
		end)


	task.spawn(function()
		local okSweep, strays = pcall(Avatar.cleanupStrayKorblox)
		if okSweep and strays and strays > 0 then
			print("[Pixel] Removed " .. strays .. " leftover Korblox part(s).")
		end

		if State.korblox then pcall(Avatar.applyKorblox) end
		reapplyLook()
		Avatar.refreshHeadVisuals()
		Avatar.notifyRig()
		GUI.refresh()

		if restoredCount and restoredCount >= 0 then
			local bits = {}
			if State.playerSpoof and State.playerSpoof.name then
				table.insert(bits, "spoofing " .. tostring(State.playerSpoof.name))
			end
			if restoredCount > 0 then
				table.insert(bits, restoredCount .. " item" .. (restoredCount == 1 and "" or "s"))
			end
			if State.headless then table.insert(bits, "headless") end
			if State.korblox then table.insert(bits, "korblox") end
			if #bits > 0 then
				GUI.setStatus("Restored " .. table.concat(bits, ", ") .. " from config.", "ok")
			end
		elseif restoreNote and string.find(tostring(restoreNote), "no file API") then
			GUI.setStatus("Session only - " .. tostring(restoreNote) .. ".", "warn")
		end
	end)

	Market.search(nil, 1)

	print("[Pixel] Avatar Changer ready - config: " .. tostring(Config.path))
	print("[Pixel] Executor file API: " .. Exec.availability())
end

if _G.__AVATAR_CHANGER_TEST then
	_G.__AVATAR_CHANGER_TEST.Config = Config
	_G.__AVATAR_CHANGER_TEST.GUI = GUI
	_G.__AVATAR_CHANGER_TEST.Avatar = Avatar
	_G.__AVATAR_CHANGER_TEST.PlayerLookup = PlayerLookup
	_G.__AVATAR_CHANGER_TEST.ProfileSpoof = ProfileSpoof
	_G.__AVATAR_CHANGER_TEST.ModCheck = ModCheck
	_G.__AVATAR_CHANGER_TEST.Shaders = Shaders
	_G.__AVATAR_CHANGER_TEST.State = State
end
