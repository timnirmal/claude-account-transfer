#!/usr/bin/env python3
"""Add the chats saved by save_sessions.py to the Claude Desktop account that is signed in now.

With no arguments this only previews. Add --apply to write. Chats the account already lists are left alone and
chats you deleted are never brought back. Quit Claude Desktop before applying.

--profile <name> restores into a second Claude Desktop window (see second-account/) instead of the normal one;
the chats can come from either window's folder."""
import argparse
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import claude_accounts as ca

HERE = Path(__file__).resolve().parent.parent  # repo root


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--apply', action='store_true', help='write the changes (default: preview only)')
    parser.add_argument('--profile', help='restore into a second window of this name instead of the normal one')
    parser.add_argument('--to', help='target account UUID (default: the account that window is signed in to)')
    parser.add_argument('--root', type=Path, help='use one specific claude-code-sessions folder only')
    parser.add_argument('--also-root', type=Path, action='append', default=[], help='another folder to copy chats from')
    parser.add_argument('--manifest', type=Path, default=HERE / 'exports' / 'session-manifest.json')
    parser.add_argument('--archive', action='store_true', help='also archive chats that were archived where the list was saved (skips the question)')
    parser.add_argument('--no-archive', action='store_true', help='leave archive status alone (skips the question)')
    args = parser.parse_args()
    try:
        saved = json.loads(args.manifest.read_text(encoding='utf-8'))
        chats = saved['chats']
    except (OSError, ValueError, KeyError):
        raise SystemExit(f'No saved chat list at {args.manifest}. Run save_sessions.py first.')
    target = args.to or ca.signed_in_account(args.profile)
    if not target:
        hint = f" Open the '{args.profile}' window, sign in, open the Code tab and start a chat, then try again." if args.profile else ''
        raise SystemExit(f'Could not tell which account is signed in. Sign in to Claude Desktop, or pass --to <uuid>.{hint}')
    custom_root = args.root is not None
    root = args.root or ca.sessions_root(args.profile)
    workspace = ca.home_workspace(root, target)
    if not workspace:
        raise SystemExit('That account has no workspace folder yet. Open Claude Desktop, sign in, open the Code tab once, then try again.')

    # Chat files can be copied from any window's folder on this computer (a custom --root only looks where you point it).
    read_roots = [root] + list(args.also_root) + ([] if custom_root else ca.known_roots())
    unique = []
    for folder in read_roots:
        if folder.is_dir() and folder not in unique:
            unique.append(folder)
    entries, deleted = [], set()
    for folder in unique:
        entries += ca.read_entries(folder)
        deleted |= ca.deleted_ids(folder)
    window = f"second window '{args.profile}'" if args.profile else 'the normal Claude Desktop window'
    print(f'Saved chat list: {len(chats)} chats, saved {saved.get("savedAt", "?")}')
    print(f'Restoring into {window}.')
    print('Accounts on this computer:')
    for folder in unique:
        label = 'normal window' if folder == ca.sessions_root() else folder.parent.name
        for account in ca.accounts(folder):
            count = sum(1 for path, _ in entries if ca.root_of(path) == folder and ca.account_of(path) == account.name)
            notes = []
            if folder == root and account.name == target:
                notes.append('TARGET - chats will be added to this account')
            if account.name == saved.get('account'):
                notes.append('the chat list was saved from this account')
            print(f'  {label:<14} {account.name[:8]}  {count:>4} chats  {"; ".join(notes)}')

    have, todo, problems = 0, [], []
    for chat in chats:
        action, detail = ca.plan(entries, deleted, chat['cliSessionId'], root, target)
        if action == 'have':
            have += 1
        elif action == 'copy':
            todo.append((chat, detail))
        else:
            problems.append((chat['title'], detail))
    print(f'\n  Already in the target account: {have}\n  Missing, would be added:       {len(todo)}\n  Cannot be added:               {len(problems)}')
    for title, why in problems:
        print(f'    - {title}: {why}')

    # Chats that were archived in the account the list was saved from, but are not archived in the target account.
    archived_there = set(saved.get('archived') or [])
    to_archive = [(p, d) for p, d in entries
                  if ca.root_of(p) == root and ca.account_of(p) == target and d['cliSessionId'] in archived_there
                  and not d.get('isArchived') and p.stem.removeprefix('local_') not in deleted]
    print(f'  Archived there, not archived here: {len(to_archive)}')
    if not todo and not to_archive:
        print('\nNothing to do. The target account already has every saved chat.')
        print('To move chats into a different account, sign in to it in Claude Desktop, open its Code tab once,')
        print('and run this again. The TARGET line above must show that account.')
        return
    for chat, _ in todo[:15]:
        print('    +', chat['title'])
    if len(todo) > 15:
        print(f'    ... and {len(todo) - 15} more')
    if to_archive:
        print('\nThese chats are archived in the account the list was saved from, but not archived in the target account:')
        for _, d in to_archive[:10]:
            print('    ~', d.get('title'))
        if len(to_archive) > 10:
            print(f'    ... and {len(to_archive) - 10} more')
    if not args.apply:
        if to_archive:
            print('\nWhen you restore for real, it will ask whether to archive those chats here too.')
        print('\nPreview only. Quit that Claude Desktop window, then run again with --apply (or double-click restore_chats.bat).')
        return
    # Ask before anything is written. Only an explicit yes archives; no answer means no.
    do_archive = False
    if to_archive:
        if args.archive:
            do_archive = True
        elif not args.no_archive:
            try:
                answer = input(f'\nAlso archive those {len(to_archive)} chats in the target account? (archived chats are hidden from the Code tab list) [y/N] ')
            except EOFError:
                answer = ''
            do_archive = answer.strip().lower() in ('y', 'yes')
        print(f'OK: those {len(to_archive)} chats will be archived.' if do_archive else 'OK: archive status will be left as it is.')
    if not custom_root and ca.desktop_running(args.profile):
        print(f'\nClaude Desktop ({window}) is running. Quit it fully (also from the system tray); this continues when it closes...')
        print('Closing the window with the X button is not enough: it keeps running in the tray. Quit it from the tray icon,')
        stop_file = r'second-account\stop_second_window.bat' if args.profile else 'stop_normal_window.bat'
        print(f'or double-click {stop_file} in another window to stop it.', flush=True)
        while ca.desktop_running(args.profile):
            time.sleep(2)
        time.sleep(2)
    backup = ca.new_backup_dir(HERE)
    done = 0
    for chat, (source, data) in todo:
        try:
            ca.copy_into(source, data, root, target, workspace, backup)
            done += 1
            print('  added:', chat['title'])
        except (ValueError, OSError) as error:
            print(f'  skipped: {chat["title"]} - {error}')
    archived_now = 0
    if do_archive:
        for path, d in to_archive:
            try:
                ca.set_fields(path, {'isArchived': True}, backup)
                archived_now += 1
                print('  archived:', d.get('title'))
            except (ValueError, OSError) as error:
                print(f"  could not archive: {d.get('title')} - {error}")
    extra = f', archived {archived_now}' if do_archive else ''
    print(f'\nAdded {done} chats{extra}. Backup of the original files: {backup}\nReopen Claude Desktop to see them.')


if __name__ == '__main__':
    main()
