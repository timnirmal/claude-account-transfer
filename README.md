# claude-account-transfer

Move your **Claude Code chats between Claude Desktop accounts** without losing the list.

When you sign Claude Desktop into a different account, the Code tab starts empty, even though your chats are still on
your computer. Claude Desktop keeps one small index file per chat per account. These scripts save your chat list and
tree, then add the chats to whichever account you switched to. Everything stays on your computer.

## Requirements
- **Windows:** nothing to install. The `.bat` files use Windows PowerShell, which is built into Windows.
- **macOS / Linux:** [Python 3.9+](https://www.python.org/downloads/). No packages needed.
- Claude Desktop.

## Use on Windows
1. **Before you switch:** let running chats finish, then double-click `save_sessions.bat`.
   It writes `exports\session-tree.txt` (a readable list of projects and chat trees) and
   `exports\session-manifest.json` (what the restore uses). Archived chats are not included.
2. **Switch accounts:** sign in to the other account in Claude Desktop and open the **Code** tab once.
3. **Restore:** double-click `restore_chats.bat`.
   - Check the `TARGET` line. It must be the account you want the chats in.
   - It shows how many chats are missing. If some chats were archived in the account you saved from but are not
     archived in the target account, it lists them and **asks whether to archive them there too** (default: no).
   - Then it waits for you to quit Claude Desktop (also from the system tray).
   - Reopen Claude Desktop. The chats are there with their titles and tree.

To preview without changing anything, run `restore_chats.ps1` with no switches:
`powershell -ExecutionPolicy Bypass -File restore_chats.ps1`.

## Use on macOS (or if you prefer Python)
```
python3 save_sessions.py             # before you switch
python3 restore_chats.py             # preview, after signing in to the other account
python3 restore_chats.py --apply     # do it (quit Claude Desktop first)
```
The Python and PowerShell versions share the same saved list, so you can save with one and restore with the other.
Options: `--profile <name>` (`-Profile` in PowerShell) works on a second window (see below), `--to <account-uuid>`
(`-To`) picks a target account, `--root <folder>` (`-Root`) uses one specific `claude-code-sessions` folder.

## Run two accounts at the same time (Windows)
Instead of signing out and in, keep each account signed in to its own Claude Desktop window.
1. Double-click `second-account\open_second_claude.bat`. A second Claude Desktop opens with an empty profile.
2. Sign in there with your other account. It stays signed in; open it again any time with the same file.
3. For a third account, run `second-account\open_second_claude.bat work` (any name using letters, digits, `-` or `_`).

Your normal Claude shortcut still opens your first account. Each extra account keeps its profile in
`%USERPROFILE%\ClaudeProfiles\<name>`, outside this repo.
This works by starting Claude Desktop with Electron's `--user-data-dir` option, which Claude Desktop does not
officially support; it may stop working after an update. Updates are the usual cause: a Store update closes every
open window (only the main one comes back) and can change how the app must be started. The launcher tries the app's
start entries in turn (`ClaudeDirect`, then `Claude`, then the `claude-desktop.exe` shortcut) and writes which one
worked to `%TEMP%\claude-second-window.log`; if a window refuses to open after an update, read that log first.

### If signing in sends you back to the main window
Signing in opens your browser, which ends with a `claude://` link. Windows hands that link to the **main** Claude
Desktop window, not to the second window that started the sign-in, so the second window never logs in (and the main
window may even sign itself in to that account). Two helpers fix this:

**Recommended: `second-account\redirect_login.bat <name>`**
1. Open the window: `open_second_claude.bat <name>`. Don't start or restart the main window meanwhile.
2. Run `redirect_login.bat <name>`. For the length of one sign-in it points the per-user Windows setting that opens
   `claude://` links (`HKCU\Software\Classes\claude`) at a small forwarder, so the link reaches that window.
3. In that window click sign in, and finish in the browser. It works even if your browser always opens Claude links
   without asking.
4. It puts the original setting back by itself when the window is signed in, after 5 minutes, or when you press **Q**.
   If it is ever interrupted (window closed, power cut), run `restore_login_handler.bat`. A short log of each run
   (no links) is kept in `%TEMP%\claude-login-redirect.log`.
   To pass the window name from a double-click, make a tiny launcher that calls `redirect_login.bat <name>`, like
   `open_second_claude_<name>.bat` does for opening the window.

The original setting is saved to `%LOCALAPPDATA%\claude-account-transfer` first. The forwarder accepts only text that
starts with `claude://`, never shows or saves the link, and logs a one-line note (no link) to
`%TEMP%\claude-login-forward.log`. While the redirect is on, every `claude://` link on your computer goes to that window.

**Manual fallback: `second-account\deliver_login_link.bat <name>`** (for when you would rather not change the setting)
1. In the second window click sign in; in the browser, when it offers to open Claude, click **Cancel**.
2. Copy the `claude://` link (for example right-click the "Open Claude" button, then "Copy link address").
3. Run `deliver_login_link.bat <name>` and paste it. It is hidden as you paste and never saved.

The link is a one-time sign-in code: use it within a minute or two and treat it like a password. This only works if
your browser actually asks before opening Claude (a remembered "always allow" skips that). Both helpers depend on how
Claude Desktop handles deep links, so they may not work on every version; if the window stays signed out, try again.

### If the restore says it is waiting for Claude Desktop to close
Closing a window with its X button does not quit Claude Desktop: it keeps running in the system tray, and the restore
waits for it. Quit it from the tray icon, or stop it for real with one of these (Windows):
- `second-account\stop_second_window.bat`: stops the second window only (`... other-name` for another profile).
- `stop_normal_window.bat`: stops the normal window (this also ends any Claude Code chat running in it).
- `stop_all_claude.bat`: stops every Claude Desktop window.

They ask before stopping anything, and anything unsaved in that window is lost. They never touch the `claude`
command-line tool. Skip the question with `stop_claude.ps1 -Target <normal|all|name> -Yes`.

### Save and restore chats with the second window
Each window has its own chat list, so the scripts take a profile name (`account2` unless you chose another).
In the second window, sign in, open the **Code** tab and start a chat once, so it creates its chat folder.
- `second-account\save_from_second_window.bat` saves that window's chat list.
- `second-account\restore_into_second_window.bat` adds the saved chats to the account signed in there. The chats can
  come from the normal window's folder or any other window's: the restore looks in all of them. Quit the second
  window first (the script waits for it).
- The same, from a command line: `save_sessions.bat account2`, `restore_chats.bat account2`,
  `python3 restore_chats.py --profile account2 --apply`.

The saved list is one file, `exports\session-manifest.json`: the newest save wins (older ones are kept under
`exports\session-snapshots\`). So to move chats from the normal window to the second one, save from the normal
window first, then restore into the second.

## Change the model of chats
Each chat's index file stores the model (and effort level) it uses. `set_model` changes them for many chats at once.
It previews unless you add `-Apply`, and you must quit that Claude Desktop window first.
```
set_model.bat -Title Edge -Model claude-sonnet-5-5 -Limit 1            preview, trying it on one chat
set_model.bat -Title Edge -Model claude-sonnet-5-5 -Limit 1 -Apply     do it for that one chat
set_model.bat -Title Edge -Model claude-sonnet-5-5 -Apply              do it for every chat with "Edge" in its title
set_model.bat -FromModel claude-opus-5-5 -Model claude-sonnet-5-5      preview: move everything off one model
```
Options: `-Title <text>` (title contains this; `-Title 'a|b'` for several), `-FromModel <id>`, `-Effort <low|medium|high|xhigh>`, `-Limit <n>`,
`-IncludeArchived`, `-Profile <name>` (a second window). Python: `python3 set_model.py --title Edge --model ... --apply`.
- A model or effort that no chat on your computer uses yet is refused as a likely typo, unless you add
  `-AllowNewModel` (`--allow-new-model`).
- Only those fields change; each file is backed up to `desktop-backups\` first.
- This edits Claude Desktop's own files, which is not an official feature. **Try it on one chat first**, reopen
  Claude Desktop, send a message in that chat and check it answers with the new model.

## Delete many chats at once (`delete_chats.ps1`, Windows)
Removes chats from **one window's account** the way Claude Desktop's own delete does (the chat's file is removed and a
small `deleted_<id>` marker is left). Other accounts keep their own copies.
```
delete_chats.ps1 -Profile work -Folder C:\code\my-project -Keep 'Title one|Title two'          preview
delete_chats.ps1 -Profile work -Folder C:\code\my-project -Keep 'Title one|Title two' -Apply   do it
```
- It previews by default, needs `-Folder` and/or `-Title` (so it cannot delete everything by accident), skips archived
  chats unless `-IncludeArchived`, and asks you to type `DELETE` before writing (`-Yes` skips that for scripts).
- Quit that Claude Desktop window first; the script waits for you.
- Every file is backed up to `desktop-backups\` first, and `-Undo "<backup folder>" -Apply` puts a whole run back.
- Leave out `-Profile` to work on the normal window.

## Carry a second window's changes to the main window (`sync_profile_to_main.bat <name>`)
Each window keeps its own copy of every chat, so changes do not follow you from one window to the other. This does two
things for the main window, using what you did in the second window `<name>`:
1. **Copies** chats the second window has and main does not, and offers to **archive** chats you archived there.
2. **Carries deletions over**: chats you deleted in the second window are deleted in main too (`delete_chats.ps1
   -SyncDeletionsFrom <name>`). You must type `DELETE`. A chat you used in main *after* it was deleted in the second
   window is left alone, and everything is backed up with an undo.

Add `-PreviewOnly` to see what would happen, or `-NoDelete` to copy without deleting anything. Run it from Explorer
(not from inside Claude): the main window must be closed while it writes, which ends any Claude Code chat running in it.
A copy of what it printed is kept in `exports\sync-last-run.txt`.

## About archived chats
Archive status is stored separately for each account, so archiving a chat in one account does not archive it in
another. The saved list only contains chats that are not archived, so archived chats are never copied to another
account. `save_sessions` also records *which* chats were archived, and `restore_chats` offers to archive those same
chats in the target account (only chats the target already has). Skip the question with `-Archive` / `-NoArchive`
(`--archive` / `--no-archive` in Python). Saved lists from before this feature simply have nothing to ask about.

## Safe by design
- Only chat index files are written. Chat history is stored elsewhere and shared between accounts.
- Existing chats are never overwritten, and chats you deleted in Claude Desktop are never brought back.
- Before writing, the source index files are copied to `desktop-backups\`.
- `exports\` and `desktop-backups\` contain your chat titles and are git-ignored. Don't commit or share them.

## Good to know
- Keep the old account's folder: the restore copies from it.
- Connectors, memory and settings belong to the account, not the chat index, so they are not moved.
- To label a project differently in the tree file, edit `PROJECT_NAMES` in `save_sessions.py` (or `$ProjectNames` in
  `save_sessions.ps1`).
- This relies on Claude Desktop's current on-disk layout, which is not a documented interface and may change.
  Use at your own risk, and quit Claude Desktop before restoring.

## Tests
- Python: `python -m unittest discover -s tests`
- PowerShell: `powershell -ExecutionPolicy Bypass -File tests\test_transfer.ps1`

## License
MIT. Not affiliated with Anthropic.
