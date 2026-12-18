# claude-account-transfer

Tools for people who use **more than one Claude Desktop account** and want their **Claude Code chats** to follow them.

When you sign Claude Desktop into a different account, the Code tab starts empty, even though your chats are still on
your computer: Claude Desktop keeps one small index file per chat per account. These tools save your chat list, add it
to another account, keep two accounts open side by side, and tidy chats in bulk. Everything stays on your computer.

> Relies on Claude Desktop's on-disk layout, which is not a documented interface and can change with an update.
> Use at your own risk, quit Claude Desktop before anything writes, and try new things on one chat first.

## Quick start (Windows)
| I want to... | Double-click |
|---|---|
| Move my chats to the account I just switched to | `save_sessions.bat` before switching, then `restore_chats.bat` after |
| Keep two accounts open at once | `second-account\open_second_claude.bat` |
| Copy a second window's new chats into the main window | `sync_profile_to_main.bat <name>` |
| Fully quit Claude (the X button leaves it running in the tray) | `stop_normal_window.bat` or `stop_all_claude.bat` |

Everything else (changing models, deleting in bulk, signing in a second window) is below. **Nothing needs installing
on Windows**: the `.bat` launchers use Windows PowerShell, which is built in. On macOS/Linux use the Python versions
(Python 3.9+, no packages).

## What is where
```
save_sessions.bat  restore_chats.bat  set_model.bat  delete_chats.bat      everyday launchers (double-click)
sync_profile_to_main.bat  stop_normal_window.bat  stop_all_claude.bat
scripts\          the PowerShell code behind the launchers (and the shared helpers in ClaudeAccounts.ps1)
python\           the same tools for macOS / Linux (save, restore, set model)
second-account\   running a second Claude Desktop window
    open_second_claude.bat  stop_second_window.bat  save_from_second_window.bat  restore_into_second_window.bat
    sign-in\      helpers for when the browser sends the sign-in to the wrong window
    scripts\      how the second window is started
tests\            tests for both versions
my-launchers\     your own shortcuts, e.g. one that always opens a named window (git-ignored, create it yourself)
exports\          your saved chat lists and chat trees        (git-ignored, contains chat titles)
desktop-backups\  a backup of every file the tools touch      (git-ignored, contains chat data)
```

## 1. Move chats between accounts
1. **Before you switch:** let running chats finish, then double-click `save_sessions.bat`. It writes
   `exports\session-tree.txt` (a readable list of your projects and chat trees) and `exports\session-manifest.json`
   (what the restore reads). Archived chats are not in the list.
2. **Switch accounts:** sign in to the other account in Claude Desktop and open the **Code** tab once.
3. **Restore:** double-click `restore_chats.bat`.
   - Check the `TARGET` line: it must be the account you want the chats in.
   - It shows how many chats are missing. If some were archived in the account you saved from but are not archived in
     the target, it lists them and **asks whether to archive them there too** (default: no).
   - Then it waits for you to quit Claude Desktop, and copies the chats. Reopen Claude Desktop to see them.

To preview without changing anything run `powershell -ExecutionPolicy Bypass -File scripts\restore_chats.ps1`.

**macOS / Linux, or if you prefer Python** (same saved list, so you can mix the two versions):
```
python3 python/save_sessions.py             # before you switch
python3 python/restore_chats.py             # preview, after signing in to the other account
python3 python/restore_chats.py --apply     # do it (quit Claude Desktop first)
```
Options: `--profile <name>` (`-Profile`) works on a second window (section 2), `--to <account-uuid>` (`-To`) picks a
target account, `--root <folder>` (`-Root`) uses one specific `claude-code-sessions` folder, `--archive` /
`--no-archive` (`-Archive` / `-NoArchive`) answer the archive question in advance.

## 2. Run two accounts at the same time (Windows)
Each extra account runs in its own Claude Desktop window with its own sign-in.
1. Double-click `second-account\open_second_claude.bat`. A second window opens with an empty profile.
2. Sign in there with your other account. It stays signed in; open it again with the same file.
3. For a third window pass a name: `second-account\open_second_claude.bat work` (letters, digits, `-`, `_`).

Your normal Claude shortcut still opens your first account. Each extra window keeps its data in
`%USERPROFILE%\ClaudeProfiles\<name>`, outside this repo. This uses Electron's `--user-data-dir` option, which Claude
Desktop does not officially support. A Store **update** is the usual reason a window stops opening: it closes every
open window (only the main one comes back) and can change how the app must be started. The launcher tries the app's
start entries in turn (`ClaudeDirect`, `Claude`, then the `claude-desktop.exe` shortcut) and logs which one worked to
`%TEMP%\claude-second-window.log`; read that first if a window refuses to open.

**Save and restore with a second window.** In the second window sign in, open the **Code** tab and start one chat so
it creates its chat folder. Then:
- `second-account\save_from_second_window.bat` saves that window's chat list.
- `second-account\restore_into_second_window.bat` adds the saved chats to the account signed in there. Chats can come
  from any window's folder. Quit the second window first (the script waits).
- Same from a command line: `save_sessions.bat account2`, `restore_chats.bat account2`.

The saved list is one file and the newest save wins (older ones stay in `exports\session-snapshots\`). To move chats
from the normal window to a second one, save from the normal window first, then restore into the second.

**Carry a second window's changes to the main window:** `sync_profile_to_main.bat <name>`. Each window keeps its own
copy of every chat, so changes do not follow you. This (1) copies chats the second window has and main does not and
offers to archive chats you archived there, and (2) carries deletions over, so chats you deleted in the second window
are deleted in main too (`delete_chats.ps1 -SyncDeletionsFrom <name>`; you type `DELETE`, and a chat you used in main
*after* deleting it elsewhere is left alone). Add `-PreviewOnly` to see what would happen, or `-NoDelete` to copy only.
Run it from Explorer, not from inside Claude: the main window must be closed while it writes, which ends any Claude
Code chat running in it. A copy of the output is kept in `exports\sync-last-run.txt`.

### If a window will not quit
Closing a window with its X does not quit Claude Desktop: it keeps running in the tray, and the tools wait for it.
Quit from the tray icon, or use `second-account\stop_second_window.bat [name]`, `stop_normal_window.bat`
(also ends any Claude Code chat running in it) or `stop_all_claude.bat`. They ask first, anything unsaved in that window
is lost, and they never touch the `claude` command-line tool. Skip the question with
`scripts\stop_claude.ps1 -Target <normal|all|name> -Yes`.

### If signing in sends you back to the main window
Signing in ends in your browser with a `claude://` link, and Windows hands that to the **main** window, so a second
window never logs in (and the main window may sign itself in to that account). Two helpers, in `second-account\sign-in\`:

**Recommended: `redirect_login.bat <name>`**
1. Open the window (`open_second_claude.bat <name>`). Don't start or restart the main window meanwhile.
2. Run `redirect_login.bat <name>`. For one sign-in it points the per-user Windows setting that opens `claude://` links
   (`HKCU\Software\Classes\claude`) at a small forwarder, so the link reaches that window.
3. In that window click sign in and finish in the browser. This works even if your browser always opens Claude links
   without asking.
4. It restores the original setting by itself when the window is signed in, after 5 minutes, or when you press **Q**.
   If it is ever interrupted, run `restore_login_handler.bat`. A log without links is in `%TEMP%\claude-login-redirect.log`.

The original setting is saved to `%LOCALAPPDATA%\claude-account-transfer` first. The forwarder only accepts text that
starts with `claude://` and never shows or saves the link. While the redirect is on, every `claude://` link on your
computer goes to that window.

**Manual fallback: `deliver_login_link.bat <name>`.** Click sign in, click **Cancel** when the browser offers to open
Claude, copy the `claude://` link (for example right-click "Open Claude" > Copy link address), run the helper and paste
it (hidden, never saved). The link is a one-time code: use it within a minute or two and treat it like a password. It
only works if your browser actually asks (a remembered "always allow" skips that). Both helpers depend on how Claude
Desktop handles deep links and may not work on every version.

## 3. Tidy your chats
**Change the model** (`set_model.bat`): every chat's index file stores the model and effort it uses.
```
set_model.bat -Title Edge -Model claude-sonnet-5-5 -Limit 1            preview, trying it on one chat
set_model.bat -Title Edge -Model claude-sonnet-5-5 -Limit 1 -Apply     do it for that one chat
set_model.bat -FromModel claude-opus-5-5 -Model claude-sonnet-5-5      preview: move everything off one model
```
Options: `-Title <text>` (`'a|b'` for several), `-FromModel <id>`, `-Effort <low|medium|high|xhigh>`, `-Limit <n>`,
`-IncludeArchived`, `-Profile <name>`. A model or effort no chat uses yet is refused as a likely typo unless you add
`-AllowNewModel`. This edits Claude Desktop's own files: **try it on one chat first**, reopen Claude Desktop, send a
message and check it answers with the new model. Python: `python3 python/set_model.py --title Edge --model ... --apply`.

**Delete many chats** (`delete_chats.bat`, Windows): removes chats from **one window's account** the way Claude
Desktop's own delete does (the file is removed and a small `deleted_<id>` marker is left). Other accounts keep their
copies.
```
delete_chats.bat -Profile work -Folder C:\code\my-project -Keep "Title one|Title two"           preview
delete_chats.bat -Profile work -Folder C:\code\my-project -Keep "Title one|Title two" -Apply    do it
```
It previews by default, needs `-Folder` and/or `-Title` (so it cannot delete everything by accident), skips archived
chats unless `-IncludeArchived`, asks you to type `DELETE`, and waits for you to quit that window. Every file is backed
up first and `-Undo "<backup folder>" -Apply` puts a whole run back. Leave out `-Profile` for the normal window.

**About archived chats.** Archive status is stored separately per account, so archiving in one account does not archive
elsewhere. The saved list only contains chats that are not archived, so archived chats are never copied. The save also
records *which* chats were archived, and the restore offers to archive those in the target (only chats it already has).

## Safe by design
- Only chat index files are written. Chat history is stored elsewhere and shared between accounts.
- Existing chats are never overwritten, and chats you deleted in Claude Desktop are never brought back.
- Before writing, the files involved are copied to `desktop-backups\`.
- `exports\` and `desktop-backups\` hold your chat titles and are git-ignored. Don't commit or share them.

## Good to know
- Keep the old account's folder: the restore copies from it.
- Connectors, memory and settings belong to the account, not the chat index, so they are not moved.
- To label a project differently in the tree file, edit `PROJECT_NAMES` in `python/save_sessions.py` (or `$ProjectNames` in
  `scripts\save_sessions.ps1`).
- Your own named shortcuts (for example one that opens the window called `work`) belong in `my-launchers\`, which git
  ignores: `call "%~dp0..\second-account\open_second_claude.bat" work`.

## Tests
- Python: `python -m unittest discover -s tests`
- PowerShell: `powershell -ExecutionPolicy Bypass -File tests\test_transfer.ps1`

## License
MIT. Not affiliated with Anthropic.
