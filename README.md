# EqLogin

Saved accounts, account switching and auto-login on the OctoWoW 1.12.1 login
screen.

- Lists accounts you have logged in with. Click to select, double-click to log in.
  Each box shows one `*` per password letter, so the
  password's length is kept unencrypted in `EqLogin.txt`.
- "Auto-login this character" is ticked per character, one per account. It enters
  that character once after each login. `CustomData\EqLoginTrace.txt` records
  what it did.
- Each account has two icons: X clears its auto-login character, the trash
  removes its login details.
- Keeps four accounts at most.
- Sort characters with the arrows beside the selected one. The order is kept per realm.

## Passwords

Nampower encrypts each password with Windows' data protection, mixed with a key.
`EqLogin.dll` gives the game that key, so no launcher or updater has to. Both
are text files in `CustomData` in the game folder:

- `EqLogin.txt` holds the accounts, with each password encrypted.
- `EqLoginKey.txt` holds the key, made on first start. A `WOW_ENCRYPTION_KEY`
  you already had is copied into it.

What this protects:

- A saved password works on the computer and Windows account that saved it.
  Elsewhere, type it again.
- Anyone who can run programs as you can decrypt it.
- On Linux/Wine the protection is much weaker. Treat a copy of `CustomData`
  as a copy of your passwords, and never sync or share it.
- Old vanilla-autologin entries in `Config.wtf` are encrypted and removed from
  it on first start. Backups of `Config.wtf` still hold them: delete those.

## Install

Needs Nampower with `EncryptPassword`, and a loader that reads `dlls.txt`.

EqUpdater's Mods page installs it for you. By hand, take `EqLogin.zip` from the
latest release and:

1. Put `EqLogin.dll` in the game folder and add `EqLogin.dll` to `dlls.txt`.
2. Put `patch-K.mpq` in `Data`. It replaces the client's `GlueXML.toc`, so
   rebuild it after a client update changes that file.

## Build and test

    tools\build-dll.cmd
    python tools/build.py --client D:/Octowow --equpdater <EqUpdater checkout>
    python tests/test_dll.py
    lua tests/test_eqlogin.lua <folder holding the client's AccountLogin.lua>
    lua tests/test_order.lua <folder holding the client's CharacterSelect.lua>

The Lua tests use a stand-in for Nampower. They do not run the game.

## Credit and licence

Feature idea: [vanilla-autologin](https://github.com/Haaxor1689/vanilla-autologin)
by Haaxor1689. That repository has no licence, so none of its code is included.
EqLogin's code is new.
