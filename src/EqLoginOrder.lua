-- EqLogin: the player's own order for the character list.
--
-- Only the rows move. A character keeps the number the server gave it, and
-- each row's button takes that number as its ID, so selecting, entering,
-- renaming and deleting still reach the right character.

local FILE = "EqLoginOrder.txt"     -- Nampower keeps it in <game>\CustomData
local ROWS = MAX_CHARACTERS_DISPLAYED
local PARTS = { "Name", "Info", "Location" }

EqLoginOrder = {
	saved = {},                     -- realm -> { character names, top first }
	rows = {},                      -- row -> the server's character number
}

local function Realm()
	return GetServerName() or ""
end

local function Load()
	if type(ReadCustomFile) ~= "function" then return end
	local ok, text = pcall(ReadCustomFile, FILE)
	if not ok or type(text) ~= "string" then return end
	EqLoginOrder.saved = {}
	for line in string.gfind(text, "[^\r\n]+") do
		local _, _, realm, list = string.find(line, "^([^\t]*)\t(.+)$")
		if realm then
			local names = {}
			for name in string.gfind(list, "[^,]+") do table.insert(names, name) end
			EqLoginOrder.saved[realm] = names
		end
	end
end

local function Store()
	if type(WriteCustomFile) ~= "function" then return end
	local lines = {}
	for realm, names in pairs(EqLoginOrder.saved) do
		table.insert(lines, realm .. "\t" .. table.concat(names, ","))
	end
	pcall(WriteCustomFile, FILE, table.concat(lines, "\n") .. "\n")
end

-- Saved names first, in their saved order; anything new follows.
local function Rows()
	local count = math.min(GetNumCharacters(), ROWS)
	local number, taken, rows = {}, {}, {}
	for i = 1, count do
		local name = GetCharacterInfo(i)
		if name then number[name] = i end
	end
	local names = EqLoginOrder.saved[Realm()] or {}
	for n = 1, table.getn(names) do
		local i = number[names[n]]
		if i and not taken[i] then
			taken[i] = true
			table.insert(rows, i)
		end
	end
	for i = 1, count do
		if not taken[i] then table.insert(rows, i) end
	end
	return rows
end

local function SelectedRow()
	local selected = CharacterSelect.selectedIndex
	for row = 1, table.getn(EqLoginOrder.rows) do
		if EqLoginOrder.rows[row] == selected then return row end
	end
	return nil
end

local function Arrow(arrow, button, depth, usable)
	arrow:ClearAllPoints()
	arrow:SetPoint("RIGHT", button, "TOPLEFT", 224.5, depth)
	arrow:SetFrameLevel(button:GetFrameLevel() + 5)
	if usable then arrow:Enable() else arrow:Disable() end
	arrow:Show()
end

-- Replaces the client's: the lit row is the one holding the selection.
function UpdateCharacterSelection()
	for i = 1, ROWS do
		getglobal("CharSelectCharacterButton" .. i):UnlockHighlight()
	end
	local row = SelectedRow()
	local count = table.getn(EqLoginOrder.rows)
	if not row then
		EqLoginOrderUp:Hide()
		EqLoginOrderDown:Hide()
		return
	end
	local button = getglobal("CharSelectCharacterButton" .. row)
	button:LockHighlight()
	if count < 2 then
		EqLoginOrderUp:Hide()
		EqLoginOrderDown:Hide()
		return
	end
	-- Equal gaps to the top, bottom and right of the lit zone.
	Arrow(EqLoginOrderUp, button, -17.25, row > 1)
	Arrow(EqLoginOrderDown, button, -39.25, row < count)
end

-- The client has written character i on row i; move the texts to their rows.
local function Arrange()
	local text = {}
	for i = 1, ROWS do
		text[i] = {}
		for p = 1, 3 do
			local part = getglobal("CharSelectCharacterButton" .. i .. "ButtonText" .. PARTS[p])
			text[i][p] = part:GetText()
		end
	end
	EqLoginOrder.rows = Rows()
	for row = 1, ROWS do
		local i = EqLoginOrder.rows[row] or row
		getglobal("CharSelectCharacterButton" .. row):SetID(i)
		for p = 1, 3 do
			getglobal("CharSelectCharacterButton" .. row .. "ButtonText" .. PARTS[p]):SetText(text[i][p])
		end
	end
end

local ClientList = UpdateCharacterList
function UpdateCharacterList()
	ClientList()
	Load()
	Arrange()
	UpdateCharacterSelection()
end

-- Move the selected character up (-1) or down (1) one row.
function EqLoginOrder_Move(by)
	local row = SelectedRow()
	local other = row and row + by
	if not other or not EqLoginOrder.rows[other] then return end
	local rows = EqLoginOrder.rows
	local names, listed = {}, {}
	for r = 1, table.getn(rows) do
		local at = r
		if r == row then at = other elseif r == other then at = row end
		names[r] = GetCharacterInfo(rows[at])
		listed[names[r]] = true
	end
	-- Keep names not on this list (another account on the same realm).
	local old = EqLoginOrder.saved[Realm()] or {}
	for n = 1, table.getn(old) do
		if not listed[old[n]] then table.insert(names, old[n]) end
	end
	EqLoginOrder.saved[Realm()] = names
	Store()
	PlaySound("igMainMenuOptionCheckBoxOn")
	-- The client rewrites every row in server order, then we arrange it.
	UpdateCharacterList()
end

-- Arrow keys walk the list as it is shown.
local ClientKeyDown = CharacterSelect_OnKeyDown
function CharacterSelect_OnKeyDown()
	local by
	if arg1 == "UP" or arg1 == "LEFT" then by = -1 end
	if arg1 == "DOWN" or arg1 == "RIGHT" then by = 1 end
	local row = by and SelectedRow()
	if not row then return ClientKeyDown() end
	local count = table.getn(EqLoginOrder.rows)
	if count < 2 then return end
	row = row + by
	if row < 1 then row = count end
	if row > count then row = 1 end
	CharacterSelect_SelectCharacter(EqLoginOrder.rows[row])
end
