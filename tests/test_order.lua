-- lua tests/test_order.lua <dir holding the client's CharacterSelect.lua>
local client = assert(arg[1], "pass the directory with the client's CharacterSelect.lua")
table.getn = function(t) return #t end
string.gfind = string.gmatch
format = string.format
function getglobal(n) return _G[n] end

local fails, count = 0, 0
local function check(cond, what)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. what) end
end

local function widget()
  local w = { shown = true, enabled = true, lit = false, text = "", id = 0, level = 1 }
  function w:SetText(t) self.text = t end
  function w:GetText() return self.text end
  function w:Show() self.shown = true end
  function w:Hide() self.shown = false end
  function w:Enable() self.enabled = true end
  function w:Disable() self.enabled = false end
  function w:LockHighlight() self.lit = true end
  function w:UnlockHighlight() self.lit = false end
  function w:SetID(i) self.id = i end
  function w:GetID() return self.id end
  function w:SetFrameLevel(l) self.level = l end
  function w:GetFrameLevel() return self.level end
  function w:ClearAllPoints() end
  function w:SetPoint(_, to) self.anchor = to end
  return w
end

local disk, chars, picked, realm
local function boot()
  for _, n in ipairs({ "CharSelectCreateCharacterButton", "CharacterSelectDeleteButton",
      "CharSelectEnterWorldButton", "CharSelectCharacterName", "EqLoginOrderUp", "EqLoginOrderDown" }) do
    _G[n] = widget()
  end
  for i = 1, 10 do
    local b = "CharSelectCharacterButton" .. i
    _G[b] = widget(); _G[b]:SetID(i)
    for _, p in ipairs({ "Name", "Info", "Location" }) do _G[b .. "ButtonText" .. p] = widget() end
  end
  CHARACTER_SELECT_INFO, CHARACTER_SELECT_INFO_GHOST = "Level %d %s", "Level %d %s (Ghost)"
  CLASS_COLORS = {}
  function GetServerName() return realm end
  function IsConnectedToServer() return 1 end
  function GetNumCharacters() return #chars end
  function GetCharacterInfo(i)
    local c = chars[i]
    if c then return c, "Orc", "Rogue", 10 + i, "Zone of " .. c, "orc" end
  end
  function SetBackgroundModel() end
  function PlaySound() end
  function SelectCharacter(i)                  -- the game answers with an event
    picked = i
    event, arg1 = "UPDATE_SELECTED_CHARACTER", i
    this = CharacterSelect
    CharacterSelect_OnEvent()
  end
  function ReadCustomFile() if not disk then error("no file") end return disk end
  function WriteCustomFile(_, content) disk = content end
  dofile(client .. "/CharacterSelect.lua")
  CharacterSelect = { selectedIndex = 0, selectLast = 0, createIndex = 0, currentModel = "" }
  dofile("src/EqLoginOrder.lua")
  UpdateCharacterList()
end

local function shown()
  local t = {}
  for row = 1, #chars do t[row] = _G["CharSelectCharacterButton" .. row .. "ButtonTextName"].text end
  return table.concat(t, " ")
end
local function lit()
  local t = {}
  for row = 1, 10 do if _G["CharSelectCharacterButton" .. row].lit then t[#t + 1] = row end end
  return table.concat(t, " ")
end
local function click(row)
  this = _G["CharSelectCharacterButton" .. row]
  CharacterSelectButton_OnClick()
end

chars, disk, realm = { "Ann", "Bob", "Cat" }, nil, "One"
boot()
check(shown() == "Ann Bob Cat" and lit() == "1", "server order until the player sorts")
check(EqLoginOrderUp.shown and not EqLoginOrderUp.enabled and EqLoginOrderDown.enabled, "top row: up greyed")
click(3)
check(picked == 3 and lit() == "3" and not EqLoginOrderDown.enabled, "bottom row: down greyed")
check(EqLoginOrderUp.anchor == CharSelectCharacterButton3, "arrows sit on the selected row")

EqLoginOrder_Move(-1)
check(shown() == "Ann Cat Bob", "moved up one")
check(CharacterSelect.selectedIndex == 3 and picked == 3 and lit() == "2", "same character stays selected and lit")
check(EqLoginOrderUp.anchor == CharSelectCharacterButton2, "arrows follow it")
check(CharSelectCharacterButton2ButtonTextInfo.text == "Level 13 Rogue"
      and CharSelectCharacterButton2ButtonTextLocation.text == "Zone of Cat", "level and zone move with the name")
EqLoginOrder_Move(-1)
check(shown() == "Cat Ann Bob" and lit() == "1", "moved to the top")
EqLoginOrder_Move(-1)
check(shown() == "Cat Ann Bob", "no move past the top")

click(2)
check(picked == 1 and lit() == "2", "clicking a moved row selects the character it shows")
this = CharacterSelect; arg1 = "DOWN"; CharacterSelect_OnKeyDown()
check(picked == 2 and lit() == "3", "down arrow key follows the shown order")
this = CharacterSelect; arg1 = "DOWN"; CharacterSelect_OnKeyDown()
check(picked == 3 and lit() == "1", "and wraps")

boot()
check(shown() == "Cat Ann Bob", "order survives a restart")
chars = { "Ann", "Cat", "Dee" }; boot()
check(shown() == "Cat Ann Dee", "a deleted character drops out, a new one goes last")
realm = "Two"; boot()
check(shown() == "Ann Cat Dee", "each realm has its own order")
chars = { "Solo" }; boot()
check(not EqLoginOrderUp.shown and not EqLoginOrderDown.shown, "one character: no arrows")
chars = {}; boot()
check(not EqLoginOrderUp.shown and lit() == "", "no characters")

realm, chars, disk = "One", { "Ann", "Bob" }, "One\tZed,Yan\n"; boot()
EqLoginOrder_Move(1)
check(disk:find("One\tBob,Ann,Zed,Yan", 1, true) ~= nil, "another account's names are kept")

print(string.format("%d checks, %d failed", count, fails))
os.exit(fails == 0 and 0 or 1)
