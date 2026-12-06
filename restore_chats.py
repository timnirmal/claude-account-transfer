#!/usr/bin/env python3
"""Add the chats saved by save_sessions.py to the Claude Desktop account that is signed in now.

With no arguments this only previews. Add --apply to write. Chats the account already lists are left alone and
chats you deleted are never brought back. Quit Claude Desktop before applying."""
import argparse
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import claude_accounts as ca

HERE = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='write the changes (default: preview only)')
    parser.add_argument('--to', help='target account UUID (default: the account Claude Desktop is signed in to)')
    parser.add_argument('--root', type=Path, default=ca.sessions_root(), help='claude-code-sessions folder')
    parser.add_argument('--manifest', type=Path, default=HERE / 'exports' / 'session-manifest.json')
    args = parser.parse_args()
    try:
        saved = json.loads(args.manifest.read_text(encoding='utf-8'))
        chats = saved['chats']
    except (OSError, ValueError, KeyError):
        raise SystemExit(f'No saved chat list at {args.manifest}. Run save_sessions.py first.')
    target = args.to or ca.signed_in_account()
    if not target:
        raise SystemExit('Could not tell which account is signed in. Sign in to Claude Desktop, or pass --to <uuid>.')
    workspace = ca.home_workspace(args.root, target)
    if not workspace:
        raise SystemExit('That account has no workspace folder yet. Open Claude Desktop, sign in, open the Code tab once, then try again.')
    entries = ca.read_entries(args.root)
    print(f'Saved chat list: {len(chats)} chats, saved {saved.get("savedAt", "?")}')
    print('Accounts on this computer:')
    for folder in ca.accounts(args.root):
        count = sum(1 for path, _ in entries if ca.account_of(path) == folder.name)
        notes = []
        if folder.name == target:
            notes.append('TARGET - chats will be added to this account')
        if folder.name == saved.get('account'):
            notes.append('the chat list was saved from this one')
        print(f'  {folder.name[:8]}  {count:>4} chats  {"; ".join(notes)}')

    have, todo, problems = 0, [], []
    for chat in chats:
        action, detail = ca.plan(args.root, entries, chat['cliSessionId'], target)
        if action == 'have':
            have += 1
        elif action == 'copy':
            todo.append((chat, detail))
        else:
            problems.append((chat['title'], detail))
    print(f'\n  Already in the target account: {have}\n  Missing, would be added:       {len(todo)}\n  Cannot be added:               {len(problems)}')
    for title, why in problems:
        print(f'    - {title}: {why}')
    if not todo:
        print('\nNothing to add. The signed-in account already has every saved chat.')
        print('To move chats into a different account, sign in to it in Claude Desktop, open its Code tab once,')
        print('and run this again. The TARGET line above must show that account.')
        return
    for chat, _ in todo[:15]:
        print('    +', chat['title'])
    if len(todo) > 15:
        print(f'    ... and {len(todo) - 15} more')
    if not args.apply:
        print('\nPreview only. Quit Claude Desktop, then run again with --apply (or double-click restore_chats.bat).')
        return
    uses_real_folder = args.root == ca.sessions_root()  # Claude Desktop only matters for its own folder
    if uses_real_folder and ca.desktop_running():
        print('\nClaude Desktop is running. Quit it fully (also from the system tray); this continues when it closes...', flush=True)
        while ca.desktop_running():
            time.sleep(2)
        time.sleep(2)
    backup = ca.new_backup_dir(HERE)
    done = 0
    for chat, (source, data) in todo:
        try:
            ca.copy_into(source, data, args.root, target, workspace, backup)
            done += 1
            print('  added:', chat['title'])
        except (ValueError, OSError) as error:
            print(f'  skipped: {chat["title"]} - {error}')
    print(f'\nAdded {done} chats. Backup of the source files: {backup}\nReopen Claude Desktop to see them.')


if __name__ == '__main__':
    main()
