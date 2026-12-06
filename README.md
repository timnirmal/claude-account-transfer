# claude-account-transfer

Move your **Claude Code chats between Claude Desktop accounts** without losing the list.

When you sign Claude Desktop into a different account, the Code tab starts empty, even though your chats are still on
your computer. Claude Desktop keeps one small index file per chat per account. These scripts save your chat list and
tree, then add the chats to whichever account you switched to. Everything stays on your computer.

## Requirements
- Claude Desktop (Windows or macOS) and [Python 3.9+](https://www.python.org/downloads/) on your PATH.
- No packages to install.

## Use
1. **Before you switch:** let running chats finish, then double-click `save_sessions.bat`.
   It writes `exports/session-tree.txt` (a readable list of projects and chat trees) and
   `exports/session-manifest.json` (what the restore uses). Archived chats are not included.
2. **Switch accounts:** sign in to the other account in Claude Desktop and open the **Code** tab once.
3. **Restore:** double-click `restore_chats.bat`.
   - Check the `TARGET` line. It must be the account you want the chats in.
   - It shows how many chats are missing, then waits for you to quit Claude Desktop (also from the system tray).
   - Reopen Claude Desktop. The chats are there with their titles and tree.

To preview without changing anything: `python restore_chats.py`.
On macOS run `python3 save_sessions.py` and `python3 restore_chats.py --apply` instead of the `.bat` files.

## Safe by design
- Only chat index files are written. Chat history is stored elsewhere and shared between accounts.
- Existing chats are never overwritten, and chats you deleted in Claude Desktop are never brought back.
- Before writing, the source index files are copied to `desktop-backups/`.
- `exports/` and `desktop-backups/` contain your chat titles and are git-ignored. Don't commit or share them.

## Good to know
- Keep the old account's folder: the restore copies from it.
- Connectors, memory and settings belong to the account, not the chat index, so they are not moved.
- `restore_chats.py --to <account-uuid>` picks a target; `--root <folder>` uses a different profile folder.
- This relies on Claude Desktop's current on-disk layout, which is not a documented interface and may change.
  Use at your own risk, and quit Claude Desktop before restoring.

## Tests
`python -m unittest discover -s tests`

## License
MIT. Not affiliated with Anthropic.
