#!/usr/bin/env python3
"""Change the model (and optionally the effort level) stored for chats in Claude Desktop's Code tab.

With no --apply this only previews what would change. Quit that Claude Desktop window before using --apply.

  python3 set_model.py --title Edge --model claude-sonnet-5-5 --limit 1     preview, then add --apply

This edits Claude Desktop's own files, which is not an official feature: try it on one chat first."""
import argparse
import re
import sys
import time
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import claude_accounts as ca

HERE = Path(__file__).resolve().parent.parent  # repo root
SAFE = re.compile(r'^[A-Za-z0-9._:-]{1,80}$')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--title', action='append', help='only chats whose title contains this text (not case sensitive); repeat or use a|b for several')
    parser.add_argument('--from-model', help='only chats currently using this model')
    parser.add_argument('--model', help='the model to set')
    parser.add_argument('--effort', help='the effort level to set (optional)')
    parser.add_argument('--limit', type=int, default=0, help='change at most this many chats (1 to try it out)')
    parser.add_argument('--apply', action='store_true', help='write the changes (default: preview only)')
    parser.add_argument('--include-archived', action='store_true')
    parser.add_argument('--allow-new-model', action='store_true', help='allow a model or effort no chat uses yet')
    parser.add_argument('--profile', help='work on a second Claude Desktop window instead of the normal one')
    parser.add_argument('--account', help='account UUID (default: the account that window is signed in to)')
    parser.add_argument('--root', type=Path, help='use one specific claude-code-sessions folder')
    args = parser.parse_args()
    args.title = [t for text in (args.title or []) for t in text.split('|') if t] or None  # 'a|b' also works
    for flag, value in (('--model', args.model), ('--effort', args.effort), ('--from-model', args.from_model)):
        if value and not SAFE.match(value):
            raise SystemExit(f'{flag} may only use letters, digits and . _ : -')
    custom_root = args.root is not None
    root = args.root or ca.sessions_root(args.profile)
    account = args.account or ca.signed_in_account(args.profile)
    if not account:
        raise SystemExit('Could not tell which account is signed in. Pass --account <uuid>.')
    if not root.is_dir():
        raise SystemExit(f'No chat folder at {root} yet.')

    entries = ca.read_entries(root)
    deleted = ca.deleted_ids(root)
    mine = [(p, d) for p, d in entries if ca.account_of(p) == account and p.stem.removeprefix('local_') not in deleted]
    known = {field: {d[field] for _, d in entries if isinstance(d.get(field), str) and d[field]} for field in ('model', 'effort')}
    show = lambda field: ', '.join(f'{k} ({v})' for k, v in Counter(d.get(field) for _, d in mine).most_common())
    print(f'Account {account[:8]}: {len(mine)} chats.')
    print(f'Models in use:  {show("model")}\nEffort levels:  {show("effort")}')
    if not args.model and not args.effort:
        print('\nNothing to change: pass --model and/or --effort.')
        return
    for field, value in (('model', args.model), ('effort', args.effort)):
        if value and value not in known[field] and not args.allow_new_model:
            print(f"\nNo chat on this computer uses {field} '{value}'. Known: {', '.join(sorted(known[field]))}.")
            raise SystemExit('If it is spelled right and you really want it, add --allow-new-model.')

    picked = [(p, d) for p, d in mine
              if (args.include_archived or not d.get('isArchived'))
              and (not args.title or any(t.lower() in str(d.get('title') or '').lower() for t in args.title))
              and (not args.from_model or d.get('model') == args.from_model)]
    picked.sort(key=lambda item: -ca.activity(item[1]))
    changes = [(p, d) for p, d in picked if (args.model and d.get('model') != args.model) or (args.effort and d.get('effort') != args.effort)]
    already = len(picked) - len(changes)
    held_back = 0
    if args.limit > 0 and len(changes) > args.limit:
        held_back = len(changes) - args.limit
        changes = changes[:args.limit]
    extra = f', {held_back} more held back by --limit' if held_back else ''
    print(f'\n{len(picked)} chats match: {len(changes)} would change, {already} already have the requested values{extra}.')
    for _, d in changes[:25]:
        print(f"  {d.get('title')}\n      {d.get('model')} / {d.get('effort')}  ->  {args.model or d.get('model')} / {args.effort or d.get('effort')}")
    if len(changes) > 25:
        print(f'  ... and {len(changes) - 25} more')
    if not changes:
        return
    if not args.apply:
        print('\nPreview only. Quit that Claude Desktop window, then run again with --apply.')
        return
    window = f"second window '{args.profile}'" if args.profile else 'the normal Claude Desktop window'
    if not custom_root and ca.desktop_running(args.profile):
        print(f'\nClaude Desktop ({window}) is running. Quit it fully (also from the system tray); this continues when it closes...')
        print('Closing the window with the X is not enough. Quit from the tray icon, or stop it with the stop_*.bat files.', flush=True)
        while ca.desktop_running(args.profile):
            time.sleep(2)
        time.sleep(2)
    fields = {k: v for k, v in (('model', args.model), ('effort', args.effort)) if v}
    backup = ca.new_backup_dir(HERE)
    done = 0
    for path, d in changes:
        try:
            ca.set_fields(path, fields, backup)
            done += 1
            print('  changed:', d.get('title'))
        except (ValueError, OSError) as error:
            print(f"  skipped: {d.get('title')} - {error}")
    print(f'\nChanged {done} chats. Backup of the original files: {backup}')
    print('Reopen Claude Desktop, then send a message in one of them to see which model it uses.')


if __name__ == '__main__':
    main()
