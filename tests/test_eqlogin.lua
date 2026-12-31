-- lua tests/test_eqlogin.lua <dir holding the client's AccountLogin.lua>
local client = assert(arg[1], "pass the directory with the client's AccountLogin.lua")
table.getn = function(t) return #t end
string.gfind = string.gmatch
function getglobal(n) return _G[n] end

local fails, count = 0, 0
local function check(cond, what)
  count = count + 1
  if not cond then fails = fails + 1; print("FAIL " .. what) end
end

-- The game's login blanks the password's bytes where they lie, and Lua shares
-- one copy of equal strings: every holder of that text then reads it as empty.
local wiped

local function widget()
  local w = { shown = true, checked = nil, text = "" }
  function w:SetText(t) wiped[t] = nil; self.text = t; if self.changed then self.changed() end end
  function w:GetText() return self.text end
  function w:Show() self.shown = true end
  function w:Hide() self.shown = false end
  function w:SetChecked(v) self.checked = (v and v ~= 0) and 1 or nil end
  function w:GetChecked() return self.checked end
  function w:LockHighlight() end
  function w:UnlockHighlight() end
  function w:SetFocus() end
  function w:SetBackdropColor() end
  function w:SetBackdropBorderColor(r, g) self.gold = g > 0.6 end
  function w:SetWidth() end
  function w:SetHeight(h) self.height = h end
  function w:SetAlpha(a) self.alpha = a end
  function w:GetStringWidth() return string.len(self.text) * 6 end
  function w:ClearAllPoints() end
  function w:SetPoint() end
  return w
end

-- A fresh glue state over the same "disk" and Config.wtf, like a client restart.
local disk, cvar, key, sent, entered, characters
local function boot()
  wiped = {}
  for _, n in ipairs({ "AccountLoginAccountEdit", "AccountLoginPasswordEdit", "AccountLoginSaveAccountName",
      "AccountLoginRealmName", "EqLoginStatus", "EqLoginCharacterCheck", "EqLoginTip", "EqLoginTipText", "EqLoginRows" }) do _G[n] = widget() end
  for i = 1, 4 do
    for _, part in ipairs({ "", "User", "Pass", "Clear" }) do _G["EqLoginAccount" .. i .. part] = widget() end
  end
  function GetSavedAccountName() return cvar end
  function SetSavedAccountName(n) cvar = n end
  AccountLoginAccountEdit.changed = function()     -- the client's OnTextChanged
    if cvar ~= "" and cvar ~= AccountLoginAccountEdit.text then
      cvar = ""; AccountLoginSaveAccountName:SetChecked(0)
    end
  end
  AccountLoginSaveAccountName:SetChecked(cvar ~= "" and 1 or 0)
  function GetServerName() return "Test" end
  function AcceptTOS() end; function AcceptEULA() end; function PlaySound() end
  function DefaultServerLogin(n, p)
    table.insert(sent, { "plain", n, p })
    wiped[p] = true
  end
  -- Nampower: the fake cipher is reversible and keyed, and errors with no key.
  function EncryptPassword(p)
    if not key then error("EncryptPassword: WOW_ENCRYPTION_KEY is not set") end
    return ":encrypted:" .. key .. "|" .. string.reverse(wiped[p] and "" or p)
  end
  function EncryptedServerLogin(n, s)
    local k, body = string.match(s, "^:encrypted:(.-)|(.*)$")
    if not key or k ~= key then error("failed to decrypt password") end
    table.insert(sent, { "secret", n, string.reverse(body) })
  end
  function ReadCustomFile() if not disk then error("Failed to open file for reading.") end return disk end
  function WriteCustomFile(file, content) if file == "EqLogin.txt" then disk = content end end
  function GetNumCharacters() return #characters end
  function GetCharacterInfo(i) return characters[i] end
  function EnterWorld() table.insert(entered, CharacterSelect.selectedIndex) end
  CharacterSelect = { selectedIndex = 1 }
  dofile(client .. "/AccountLogin.lua")
  function CharacterSelect_OnEvent() end
  function CharacterSelect_SelectCharacter(i) CharacterSelect.selectedIndex = i end
  function CharacterSelect_EnterWorld() EnterWorld() end
  function UpdateCharacterSelection() end
  function CharacterSelectButton_OnClick() end
  dofile("src/EqLogin.lua")
  AccountLogin_OnShow()
end
local function reset(k) disk, cvar, key, sent, entered, characters = nil, "", k, {}, {}, { "Alpha", "Bravo" } end
local function login(n, p) AccountLoginAccountEdit:SetText(n); AccountLoginPasswordEdit:SetText(p); AccountLogin_Login() end
local function noplain(p) return not (disk or ""):find(p, 1, true) and not cvar:find(p, 1, true) end

reset("k1"); boot()
login("tester", "test-pass-1"); login("second", "test-pass-2")
check(noplain("test-pass-1") and noplain("test-pass-2"), "nothing plain on disk")
check(sent[1][1] == "plain" and sent[1][3] == "test-pass-1", "typed password goes to the client's login")
boot()
check(#EqLogin.accounts == 2, "both accounts survive a restart")
EqLogin_RowClick(2, 1)
check(sent[#sent][1] == "secret" and sent[#sent][2] == "second" and sent[#sent][3] == "test-pass-2",
      "double-click switches account using the saved password")
EqLogin_RowClick(1)
check(AccountLoginAccountEdit.text == "tester" and AccountLoginPasswordEdit.text == "", "select fills name only")
check(EqLoginAccount1User.text == "tester" and EqLoginAccount1Pass.text == "***********", "box shows name and one star a letter")
check(EqLoginAccount1.gold and not EqLoginAccount2.gold, "selected box has the gold border")
check(cvar == "", "box unticked: nothing is remembered")

-- remember-name stays ticked while switching
local function remember(n, p)     -- tick after typing, as a player does
  AccountLoginAccountEdit:SetText(n); AccountLoginPasswordEdit:SetText(p)
  AccountLoginSaveAccountName:SetChecked(1); AccountLogin_Login()
end
reset("k1"); boot(); remember("one", "test-pass-1"); remember("two", "test-pass-2")
boot(); check(AccountLoginAccountEdit.text == "two", "remembered account is selected on start")
EqLogin_RowClick(1)
check(cvar == "one" and AccountLoginSaveAccountName:GetChecked() == 1, "remember box follows the selection")

-- auto-login character: per character, once, after the list holds still
local function list() event = "CHARACTER_LIST_UPDATE"; CharacterSelect_OnEvent() end
local function tick(name_index)
  CharacterSelect.selectedIndex = name_index
  EqLoginCharacterCheck:SetChecked(1); EqLogin_CharacterChecked()
end
reset("k1"); boot(); login("tester", "test-pass-1"); list()
EqLogin_OnUpdate(2)
check(#entered == 0 and EqLoginCharacterCheck.shown, "no character saved, no auto enter")
tick(2)
check(disk:find("\tBravo\t", 1, true) ~= nil, "ticking saves at once")
CharacterSelect.selectedIndex = 1; UpdateCharacterSelection()
check(not EqLoginCharacterCheck:GetChecked(), "another character is not ticked")
CharacterSelect.selectedIndex = 2; UpdateCharacterSelection()
check(EqLoginCharacterCheck:GetChecked() == 1, "its own character is")

boot(); entered = {}; EqLogin_RowClick(1, 1)
characters = {}; list()                        -- an empty list arrives first
characters = { "Bravo", "Alpha" }; list()
EqLogin_OnUpdate(0.5)
check(#entered == 0, "waits for the list to hold still")
EqLogin_OnUpdate(0.6)
check(#entered == 1 and entered[1] == 1, "then enters the ticked character by name")
list(); EqLogin_OnUpdate(5)
check(#entered == 1, "does not enter again on returning to the list")

-- back from the world: the screens load afresh and the login screen never shows
do
  local keep = disk
  boot(); disk = keep; EqLogin.current = nil; EqLoginCharacterCheck:Hide(); entered = {}
  list(); EqLogin_OnUpdate(5)
  check(EqLoginCharacterCheck.shown and #entered == 0, "box is back after logging out, without entering")
end

boot(); entered = {}; EqLogin_RowClick(1, 1); list()
CharacterSelectButton_OnClick(); EqLogin_OnUpdate(5)
check(#entered == 0, "clicking a character cancels auto-login")
EqLogin_ClearCharacter(1); boot(); entered = {}; EqLogin_RowClick(1, 1); list(); EqLogin_OnUpdate(5)
check(#entered == 0, "clear character")
EqLogin_Remove(1); boot()
check(#EqLogin.accounts == 0, "remove account")

-- four accounts at most: a fifth logs in and is not kept
reset("k1"); boot()
for i = 1, 4 do login("acc" .. i, "test-pass") end
login("acc5", "test-pass-5")
check(sent[#sent][2] == "acc5" and #EqLogin.accounts == 4 and not disk:find("acc5", 1, true), "fifth account is not saved")
check(EqLoginStatus.text:find("Four accounts") ~= nil and EqLogin.current == nil and EqLogin.last == nil,
      "and the screen says why")
login("acc2", "test-pass-new")
check(#EqLogin.accounts == 4 and EqLogin.current == 2, "a saved account still updates when full")

-- an icon acts on its own box, not on the selected one
boot(); EqLogin_RowClick(3); remember("acc3", "test-pass")
EqLogin_Remove(1)
check(EqLogin.current == 2 and EqLoginAccount2User.text == "acc3" and EqLoginAccount2.gold, "selection follows its account")
check(AccountLoginAccountEdit.text == "acc3" and cvar == "acc3", "removing another account leaves the fields")
check(EqLoginAccount3User.text == "acc4" and not EqLoginAccount4.shown, "the boxes close up")
EqLogin_Remove(2)
check(EqLogin.current == nil and AccountLoginAccountEdit.text == "" and cvar == "", "removing the selected account empties them")
reset("k1"); disk = "a\t-\tAlpha\t\nb\t-\tBravo\t\n"; boot()
check(EqLoginAccount1Clear.alpha == 1 and EqLoginAccount2Clear.alpha == 1, "X is solid with a character")
EqLogin_ClearCharacter(2)
check(EqLoginAccount1Clear.alpha == 1 and EqLoginAccount2Clear.alpha < 1, "and fades once cleared")
boot()
check(EqLogin.accounts[1].character == "Alpha" and EqLogin.accounts[2].character == nil, "X clears only its own account")

-- a file holding more than four keeps them all; the hidden one moves up
reset("k1"); disk = "a\t-\t\t\nb\t-\t\t\nc\t-\t\t\nd\t-\t\t\ne\t-\t\t\n"; boot()
EqLogin_Remove(1); boot()
check(#EqLogin.accounts == 4 and EqLoginAccount4User.text == "e", "nothing is dropped from a longer file")

check(EqLoginRows.shown and EqLoginRows.height == 256, "the panel holds four boxes")
EqLogin_Tip(EqLoginAccount1, "Remove login details")
check(EqLoginTip.shown and EqLoginTipText.text == "Remove login details", "tooltip shows")
EqLogin_Remove(1)
check(not EqLoginTip.shown, "tooltip does not outlive its box")

reset("k1"); boot()
check(not EqLoginRows.shown, "no accounts, no panel")
login("solo", "test-pass"); check(EqLoginRows.shown and EqLoginRows.height == 76, "one box, a short panel")

-- an entry saved before the length was kept
reset("k1"); disk = "tester\t:encrypted:k1|x\t\n"; boot()
check(EqLoginAccount1Pass.text == "********", "unknown length shows eight")

-- no key: nothing is stored, the login still happens
reset(nil); boot(); login("tester", "test-pass-1")
check(sent[1][1] == "plain" and noplain("test-pass-1"), "no key: login works, password not stored")
check(EqLoginStatus.text:find("not being saved") ~= nil, "no key: the screen says so")

-- wrong key (another machine): says so, sends nothing
reset("k1"); boot(); login("tester", "test-pass-1"); key = "k2"; boot(); sent = {}
EqLogin_RowClick(1, 1)
check(#sent == 0 and EqLoginStatus.text:find("could not be read") ~= nil, "foreign secret is refused")

-- a password that looks encrypted is never stored as typed
reset("k1"); boot(); login("tester", ":encrypted:test-pass-9")
check(noplain("test-pass-9"), "prefix-shaped password not stored")

-- import of upstream's plain Config.wtf format, with its ~N duplicates
reset("k1"); cvar = "tester test-pass-1 2;second ~1;"; boot()
check(noplain("test-pass-1") and #EqLogin.accounts == 2 and cvar == "tester", "import encrypts and scrubs")
entered = {}; EqLogin_RowClick(2, 1)
check(sent[#sent][3] == "test-pass-1", "import resolves ~N")
EqLogin_RowClick(1, 1); list(); EqLogin_OnUpdate(5)
check(entered[1] == 2, "imported list position still works")
reset(nil); cvar = "tester test-pass-1;"
local ok = pcall(boot)
check(ok and disk == nil, "import without a key writes nothing")

print(string.format("%d checks, %d failed", count, fails))
os.exit(fails == 0 and 0 or 1)
