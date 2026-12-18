#!/usr/bin/env python3
"""Save the signed-in Claude Desktop account's chat list (archived chats left out) and its project/session tree.

Writes exports/session-manifest.json (read by restore_chats.py) and exports/session-tree.txt (for reading), plus a
dated copy of both under exports/session-snapshots/. Run it before you switch accounts."""
import argparse
import json
import re
import sys
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import claude_accounts as ca

OUT = Path(__file__).resolve().parent.parent / 'exports'  # repo root
# To label a project differently from its folder name, add its full path here, e.g. {r'C:\work\app': 'app (monorepo)'}.
PROJECT_NAMES = {}


def project_of(data):
    cwd = data.get('originCwd') or data.get('cwd') or ''
    cwd = re.sub(r'[\\/]\.claude[\\/]worktrees[\\/].*$', '', cwd)  # a worktree belongs to its main folder
    if not cwd or 'scratch-workspaces' in cwd:
        return 'No folder'
    return PROJECT_NAMES.get(cwd) or Path(cwd).name or cwd


def collect(root, account):
    deleted = ca.deleted_ids(root)
    best = {}
    for path, data in ca.read_entries(root):
        if ca.account_of(path) != account or data.get('isArchived') or path.stem.removeprefix('local_') in deleted:
            continue
        key = data['cliSessionId']
        if key not in best or ca.activity(data) > ca.activity(best[key][1]):
            best[key] = (path, data)
    local_to_cli = {path.stem: data['cliSessionId'] for path, data in best.values()}
    chats = []
    for path, data in best.values():
        spawned = data.get('spawnedFrom')
        parent = local_to_cli.get(spawned.get('sessionId')) if isinstance(spawned, dict) else None
        chats.append({'cliSessionId': data['cliSessionId'], 'title': data.get('title') or '(untitled)',
                      'project': project_of(data), 'parent': parent, 'lastActivityAt': ca.activity(data)})
    return chats


def archived_ids(root, account, chats):
    """Chats archived in this account (and not active in any other copy here): the restore can offer to archive them elsewhere too."""
    deleted = ca.deleted_ids(root)
    active = {c['cliSessionId'] for c in chats}
    return sorted({data['cliSessionId'] for path, data in ca.read_entries(root)
                   if ca.account_of(path) == account and data.get('isArchived')
                   and path.stem.removeprefix('local_') not in deleted and data['cliSessionId'] not in active})


def render(chats, account):
    by_id = {c['cliSessionId']: c for c in chats}
    children, roots = {}, {}
    for chat in sorted(chats, key=lambda c: -c['lastActivityAt']):
        parent = by_id.get(chat['parent'])
        if parent and parent['project'] == chat['project']:
            children.setdefault(parent['cliSessionId'], []).append(chat)
        else:
            roots.setdefault(chat['project'], []).append(chat)
    lines = [f'Claude Desktop chats - saved {datetime.now():%Y-%m-%d %H:%M}', f'Account: {account}',
             f'{len(chats)} chats (archived chats not included)', '']

    def walk(chat, depth):
        lines.append('    ' * depth + '- ' + chat['title'])
        for child in children.get(chat['cliSessionId'], []):
            walk(child, depth + 1)

    for project in sorted(roots, key=lambda p: (p == 'No folder', p.lower())):
        lines.append(f'{project}  ({sum(1 for c in chats if c["project"] == project)})')
        for chat in roots[project]:
            walk(chat, 1)
        lines.append('')
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--profile', help='read a second Claude Desktop window (see second-account/) instead of the normal one')
    parser.add_argument('--root', type=Path, help='claude-code-sessions folder (default: the normal window\'s, or the profile\'s)')
    parser.add_argument('--account', help='account UUID (default: the account that window is signed in to)')
    args = parser.parse_args()
    root = args.root or ca.sessions_root(args.profile)
    account = args.account or ca.signed_in_account(args.profile)
    if not account:
        hint = f" Open the '{args.profile}' window, sign in, open the Code tab and start a chat, then try again." if args.profile else ''
        raise SystemExit(f'Could not tell which account is signed in. Pass --account <uuid>.{hint}')
    if not root.is_dir():
        hint = f" Open the '{args.profile}' window, sign in, open the Code tab and start a chat, then try again." if args.profile else ''
        raise SystemExit(f'No chat folder at {root} yet.{hint}')
    args.root = root
    chats = collect(args.root, account)
    if not chats:
        raise SystemExit('No chats found for that account.')
    manifest = {'savedAt': datetime.now().isoformat(timespec='seconds'), 'account': account, 'chats': chats,
                'archived': archived_ids(args.root, account, chats)}
    text = render(chats, account)
    snapshot = OUT / 'session-snapshots' / datetime.now().strftime('%Y%m%d-%H%M%S')
    snapshot.mkdir(parents=True, exist_ok=True)
    for folder in (OUT, snapshot):
        (folder / 'session-manifest.json').write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding='utf-8')
        (folder / 'session-tree.txt').write_text(text, encoding='utf-8')
    print(f'Saved {len(chats)} chats.\n  {OUT / "session-tree.txt"}\n  {OUT / "session-manifest.json"}\n  dated copy: {snapshot}')


if __name__ == '__main__':
    main()
