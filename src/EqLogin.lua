-- EqLogin: saved accounts and auto-login for the 1.12 login screen.
-- Login-screen (glue) Lua 5.0. It wraps the client's own functions, so the
-- client's login and character screens stay as they are.
--
-- Rule: a password reaches disk only as Nampower's ":encrypted:..." text.

local FILE = "EqLogin.txt"          -- Nampower keeps it in <game>\CustomData
local PREFIX = ":encrypted:"
local MAX = 4                       -- accounts, one box each
local ENTER_DELAY = 1               -- seconds the character list must hold still
local TRACE = "EqLoginTrace.txt"    -- what auto-login did last; no passwords

EqLogin = {
	accounts = {},                  -- { name, secret, character, length }
	current = nil,                  -- index of the account on screen
	last = nil,                     -- name of the account last logged in
	pending = nil,                  -- character to enter once, after a login
	wait = nil,                     -- seconds left before entering it
}

local trace = {}
local function Trace(text)
	table.insert(trace, text)
	if type(WriteCustomFile) == "function" then
		pcall(WriteCustomFile, TRACE, table.concat(trace, "\n") .. "\n")
	end
end

local function IsEncrypted(text)
	return type(text) == "string" and string.sub(text, 1, string.len(PREFIX)) == PREFIX
end

local function CanStore()
	return type(ReadCustomFile) == "function" and type(WriteCustomFile) == "function"
end

-- The encrypted form of a password, or nil when it cannot be encrypted.
-- A password that itself starts with the prefix is refused: it could be
-- handed back unchanged and reach disk as it was typed.
local function Encrypt(password)
	if type(EncryptPassword) ~= "function" or IsEncrypted(password) then return nil end
	local ok, secret = pcall(EncryptPassword, password)
	if ok and IsEncrypted(secret) and secret ~= PREFIX .. password then return secret end
	return nil
end

function EqLogin_Find(name)
	local wanted = string.lower(name or "")
	for i = 1, table.getn(EqLogin.accounts) do
		if string.lower(EqLogin.accounts[i].name) == wanted then return i end
	end
	return nil
end

function EqLogin_Load()
	EqLogin.accounts = {}
	EqLogin.last = nil
	if not CanStore() then return end
	local ok, text = pcall(ReadCustomFile, FILE)
	if not ok or type(text) ~= "string" then return end
	for line in string.gfind(text, "[^\r\n]+") do
		local _, _, last = string.find(line, "^@last\t([^\t]+)$")
		local _, _, name, secret, rest = string.find(line, "^([^\t]+)\t([^\t]*)(.*)$")
		if last then
			EqLogin.last = last
		elseif name then
			local _, _, character = string.find(rest, "^\t([^\t]*)")
			local _, _, length = string.find(rest, "^\t[^\t]*\t(%d+)")
			if not IsEncrypted(secret) then secret = nil end
			if character == "" then character = nil end
			table.insert(EqLogin.accounts,
				{ name = name, secret = secret, character = character, length = tonumber(length) })
		end
	end
end

function EqLogin_Store()
	if not CanStore() then return false end
	local lines = { "# EqLogin: passwords are encrypted for this computer only" }
	if EqLogin.last then table.insert(lines, "@last\t" .. EqLogin.last) end
	for i = 1, table.getn(EqLogin.accounts) do
		local a = EqLogin.accounts[i]
		local secret = "-"
		if IsEncrypted(a.secret) then secret = a.secret end
		table.insert(lines, a.name .. "\t" .. secret .. "\t" .. (a.character or "") .. "\t" .. (a.length or ""))
	end
	return (pcall(WriteCustomFile, FILE, table.concat(lines, "\n") .. "\n"))
end

-- vanilla-autologin kept "name password [character];..." in plain text in
-- Config.wtf's account name. Move it here, encrypted, then clear it there.
-- Nothing is changed unless every password could be encrypted and written.
function EqLogin_Import()
	local saved = GetSavedAccountName()
	if not saved or not string.find(saved, ";") or not CanStore() then return end
	local found, passwords = {}, {}
	for name, password, character in string.gfind(saved, "(%S+) (%S+) *(%d*);") do
		local _, _, ref = string.find(password, "^~(%d+)$")   -- "same as entry N"
		if ref and passwords[tonumber(ref)] then password = passwords[tonumber(ref)] end
		local secret = Encrypt(password)
		if not secret then return end
		table.insert(passwords, password)
		if character == "" then character = nil end
		table.insert(found, { name = name, secret = secret, character = character,
			length = string.len(password) })
	end
	if table.getn(found) == 0 then return end
	for i = 1, table.getn(found) do
		local at = EqLogin_Find(found[i].name)
		if at then EqLogin.accounts[at] = found[i] else table.insert(EqLogin.accounts, found[i]) end
	end
	if EqLogin_Store() then SetSavedAccountName(found[1].name) end
end

---------------------------------------------------------------- login screen

local function Status()
	if not CanStore() then return "Nampower is missing:\naccounts cannot be saved." end
	if not Encrypt("probe") then
		return "Passwords are not being saved.\nEqLogin.dll is not loaded."
	end
	return ""
end

local function Stars(a)
	if not a.secret then return "" end
	-- Entries saved before the length was kept show eight until typed again.
	return string.rep("*", a.length or 8)
end

function EqLogin_Update()
	EqLoginTip:Hide()                   -- its icon may be about to go
	for i = 1, MAX do
		local box = "EqLoginAccount" .. i
		local button = getglobal(box)
		local a = EqLogin.accounts[i]
		if a then
			getglobal(box .. "User"):SetText(a.name)
			getglobal(box .. "Pass"):SetText(Stars(a))
			-- the X is faded when there is no auto-login character to clear
			getglobal(box .. "Clear"):SetAlpha(a.character and 1 or 0.35)
			button:SetBackdropColor(0, 0, 0, 0.85)
			if i == EqLogin.current then
				button:SetBackdropBorderColor(1, 0.82, 0)
			else
				button:SetBackdropBorderColor(0.5, 0.5, 0.5)
			end
			button:Show()
		else
			button:Hide()
		end
	end
	-- the panel closes round the boxes shown: 10 above and below, 4 between
	local shown = math.min(table.getn(EqLogin.accounts), MAX)
	if shown > 0 then
		EqLoginRows:SetHeight(16 + shown * 60)
		EqLoginRows:Show()
	else
		EqLoginRows:Hide()
	end
	EqLoginStatus:SetText(Status())
end

function EqLogin_Tip(owner, text)
	EqLoginTipText:SetText(text)
	EqLoginTip:SetWidth(EqLoginTipText:GetStringWidth() + 18)
	EqLoginTip:ClearAllPoints()
	EqLoginTip:SetPoint("LEFT", owner, "RIGHT", 8, 0)
	EqLoginTip:Show()
end

function EqLogin_Select(at)
	local a = EqLogin.accounts[at]
	if not a then return end
	EqLogin.current = at
	-- The client's OnTextChanged forgets the remembered name when the box
	-- says something else, so the remembered name changes first.
	if AccountLoginSaveAccountName:GetChecked() then SetSavedAccountName(a.name) end
	AccountLoginAccountEdit:SetText(a.name)
	AccountLoginPasswordEdit:SetText("")
	if not a.secret then AccountLogin_FocusPassword() end
	EqLogin_Update()
end

function EqLogin_RowClick(row, login)
	EqLogin_Select(row)
	if login then AccountLogin_Login() end
end

-- The trash icon: forget one account. The login fields are only emptied when
-- they were showing that account.
function EqLogin_Remove(row)
	local a = EqLogin.accounts[row]
	if not a then return end
	table.remove(EqLogin.accounts, row)
	if a.name == EqLogin.last then EqLogin.last = nil end
	local shown = row == EqLogin.current
	if shown then
		EqLogin.current = nil
	elseif EqLogin.current and EqLogin.current > row then
		EqLogin.current = EqLogin.current - 1
	end
	EqLogin_Store()
	if shown or GetSavedAccountName() == a.name then SetSavedAccountName("") end
	if shown then
		AccountLoginAccountEdit:SetText("")
		AccountLoginPasswordEdit:SetText("")
	end
	EqLogin_Update()
end

-- The X icon: that account no longer enters a character by itself.
function EqLogin_ClearCharacter(row)
	local a = EqLogin.accounts[row]
	if not a then return end
	a.character = nil
	EqLogin_Store()
	EqLogin_Update()
end

local ClientOnShow = AccountLogin_OnShow
function AccountLogin_OnShow()
	EqLogin_Load()
	EqLogin_Import()                -- before the client reads the saved name
	ClientOnShow()
	EqLogin.pending = nil
	EqLogin.wait = nil
	EqLogin.current = nil
	local at = EqLogin_Find(GetSavedAccountName()) or 1
	if EqLogin.accounts[at] then EqLogin_Select(at) else EqLogin_Update() end
end

local ClientLogin = AccountLogin_Login
function AccountLogin_Login()
	local name = AccountLoginAccountEdit:GetText()
	local password = AccountLoginPasswordEdit:GetText()
	local at = EqLogin_Find(name)
	local a = at and EqLogin.accounts[at]
	EqLogin.pending = nil

	if password == "" and a and a.secret then
		PlaySound("gsLogin")
		if not pcall(EncryptedServerLogin, name, a.secret) then
			EqLoginStatus:SetText("The saved password could not be read.\nType it again.")
			return
		end
		if AccountLoginSaveAccountName:GetChecked() then
			SetSavedAccountName(name)
		else
			SetSavedAccountName("")
		end
	else
		-- Encrypt first. The game's login blanks the password where it lies in
		-- memory, and that is the very string held here.
		local secret = password ~= "" and Encrypt(password) or nil
		ClientLogin()
		if name == "" or password == "" then return end
		-- A name with a tab or newline cannot be kept in the file.
		if string.find(name, "[\t\r\n]") then return end
		if not a and table.getn(EqLogin.accounts) >= MAX then
			-- Full. The login goes ahead; nothing is kept, and the character
			-- screen must not treat it as the last saved account.
			EqLogin.current, EqLogin.last, EqLogin.wait = nil, nil, nil
			EqLogin_Store()
			EqLogin_Update()
			EqLoginStatus:SetText("Four accounts are saved.\nRemove one to save another.")
			return
		end
		if not a then
			a = { name = name }
			table.insert(EqLogin.accounts, a)
			at = table.getn(EqLogin.accounts)
		end
		-- When it cannot be encrypted the old secret goes too: it is stale.
		a.secret = secret
		a.length = secret and string.len(password) or nil
	end

	EqLogin.current = at
	EqLogin.pending = a.character
	EqLogin.wait = nil
	EqLogin.last = a.name
	EqLogin_Store()
	trace = {}
	Trace("login: auto-login character [" .. (a.character or "") .. "]")
	EqLogin_Update()
end

------------------------------------------------------------ character screen

-- A character is kept by name. Imported entries carry a list position.
local function CharacterIndex(wanted)
	if tonumber(wanted) then
		if tonumber(wanted) <= GetNumCharacters() then return tonumber(wanted) end
		return nil
	end
	for i = 1, GetNumCharacters() do
		if GetCharacterInfo(i) == wanted then return i end
	end
	return nil
end

-- The login screens are loaded afresh after leaving the world, so the account
-- in use is read back from the file.
local function Account()
	if not EqLogin.current then
		EqLogin_Load()
		EqLogin.current = EqLogin.last and EqLogin_Find(EqLogin.last)
	end
	return EqLogin.current and EqLogin.accounts[EqLogin.current]
end

-- The box belongs to the character on screen, not to the account.
function EqLogin_ShowCharacterCheck()
	local a = Account()
	local selected = CharacterSelect.selectedIndex
	if not a or not selected or selected < 1 or selected > GetNumCharacters() then
		EqLoginCharacterCheck:Hide()
		return
	end
	EqLoginCharacterCheck:Show()
	EqLoginCharacterCheck:SetChecked(a.character and CharacterIndex(a.character) == selected and 1 or 0)
end

function EqLogin_CharacterChecked()
	local a = Account()
	if not a then return end
	a.character = nil
	if EqLoginCharacterCheck:GetChecked() then
		a.character = GetCharacterInfo(CharacterSelect.selectedIndex)
	end
	EqLogin.pending, EqLogin.wait = nil, nil
	EqLogin_Store()
end

local ClientCharacterEvent = CharacterSelect_OnEvent
function CharacterSelect_OnEvent()
	ClientCharacterEvent()
	if event ~= "CHARACTER_LIST_UPDATE" then return end
	EqLogin_ShowCharacterCheck()
	if not EqLogin.pending then return end
	-- The list can arrive more than once. Each arrival restarts the wait, and
	-- a list without the character leaves it waiting for the next.
	local index = CharacterIndex(EqLogin.pending)
	Trace("list: " .. GetNumCharacters() .. " characters, found at " .. (index or "-"))
	EqLogin.wait = index and ENTER_DELAY or nil
end

function EqLogin_OnUpdate(elapsed)
	if not EqLogin.wait then return end
	EqLogin.wait = EqLogin.wait - elapsed
	if EqLogin.wait > 0 then return end
	local index = EqLogin.pending and CharacterIndex(EqLogin.pending)
	EqLogin.pending, EqLogin.wait = nil, nil     -- once per login
	if not index then return end
	Trace("entering world with character " .. index)
	CharacterSelect_SelectCharacter(index, 1)
	EnterWorld()
end

local ClientSelection = UpdateCharacterSelection
function UpdateCharacterSelection()
	ClientSelection()
	EqLogin_ShowCharacterCheck()
end

-- Clicking a character means the player has taken over.
local ClientCharacterClick = CharacterSelectButton_OnClick
function CharacterSelectButton_OnClick()
	EqLogin.pending, EqLogin.wait = nil, nil
	ClientCharacterClick()
end
