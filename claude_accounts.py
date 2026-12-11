"""Read and copy the small per-account chat index files that Claude Desktop keeps for its Code tab.

Layout: <sessions root>/<account uuid>/<workspace uuid>/local_<id>.json. Every account's file for the same chat
points at the same Claude Code transcript through "cliSessionId", so a chat can be added to another account by
copying its index file. Only index files are ever written; chat history is not touched."""
import json
import os
import re
import shutil
import subprocess
import sys
import uuid
from datetime import datetime
from pathlib import Path

UUID = re.compile(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
# Flags Claude Desktop sets when a chat was cut off by quitting; they make no sense in a new account.
STALE_FLAGS = ('interruptedByQuitAt', 'interruptedUnseenResume', 'interruptedAwaitingPerson')


def _app_data():
    if sys.platform == 'darwin':
        return Path.home() / 'Library/Application Support/Claude'
    if os.name == 'nt' and os.environ.get('APPDATA'):
        return Path(os.environ['APPDATA']) / 'Claude'
    return Path.home() / '.config/Claude'


def app_folder(profile=None):
    """Claude Desktop's data folder. A second window started by second-account/ keeps its own, in
    ~/ClaudeProfiles/<name>, with its own sign-in and chat list; without a profile name this is the normal window's."""
    if profile is None:
        return _app_data()
    if not re.fullmatch(r'[A-Za-z0-9_-]{1,40}', profile):
        raise ValueError('A profile name may only use letters, digits, - and _.')
    return Path.home() / 'ClaudeProfiles' / profile


def sessions_root(profile=None):
    return app_folder(profile) / 'claude-code-sessions'


def known_roots():
    """Every chat folder that exists on this computer: the normal window's and each second window's."""
    roots = [sessions_root()]
    profiles = Path.home() / 'ClaudeProfiles'
    if profiles.is_dir():
        roots += [p / 'claude-code-sessions' for p in sorted(profiles.iterdir()) if p.is_dir()]
    return [r for r in roots if r.is_dir()]


def signed_in_account(profile=None):
    """The account that window last reported as signed in, or None."""
    try:
        data = json.loads((app_folder(profile) / 'config.json').read_text(encoding='utf-8'))
        account = data.get('lastKnownAccountUuid') if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None
    return account if isinstance(account, str) and UUID.fullmatch(account) else None


def accounts(root):
    return sorted(p for p in root.iterdir() if p.is_dir() and UUID.fullmatch(p.name)) if root.is_dir() else []


def home_workspace(root, account):
    """The workspace folder an account really uses: the one holding the most chats (newest wins a tie)."""
    folders = [p for p in (root / account).iterdir() if p.is_dir() and UUID.fullmatch(p.name)] if (root / account).is_dir() else []
    if not folders:
        return None
    return max(folders, key=lambda p: (sum(1 for _ in p.glob('local_*.json')), p.stat().st_mtime)).name


def read_entries(root):
    """Every chat index file as a (path, data) pair."""
    found = []
    for path in root.glob('*/*/local_*.json'):
        try:
            data = json.loads(path.read_text(encoding='utf-8'))
        except (OSError, ValueError):
            continue
        if isinstance(data, dict) and isinstance(data.get('cliSessionId'), str):
            found.append((path, data))
    return found


def account_of(path):
    return path.parent.parent.name


def root_of(path):
    return path.parent.parent.parent


def deleted_ids(root):
    return {p.name.removeprefix('deleted_') for p in root.glob('*/*/deleted_*') if p.is_file()}


def activity(data):
    value = data.get('lastActivityAt')
    return value if isinstance(value, (int, float)) and not isinstance(value, bool) else 0


def desktop_running(profile=None):
    """True while Claude Desktop is running: the normal window, or with `profile` the second window of that name."""
    if sys.platform == 'darwin':
        names = subprocess.run(['ps', '-axo', 'ucomm='], capture_output=True, text=True).stdout.splitlines()
        return any(name.strip() == 'Claude' for name in names)
    if os.name == 'nt':
        # Never counts the `claude` command-line tool (same file name). The normal window has no --user-data-dir.
        if profile is None:
            test = r"""$_.CommandLine -notmatch 'user-data-dir'"""
        else:
            app_folder(profile)  # validates the name
            test = r"""$_.CommandLine -match 'ClaudeProfiles\\""" + re.escape(profile) + r"""("|\s|$)'"""
        script = (r"""Get-CimInstance Win32_Process -Filter "Name='Claude.exe'" | Where-Object { """
                  r"""$_.ExecutablePath -match 'WindowsApps\\Claude_|\\AnthropicClaude\\|\\Programs\\Claude\\' """
                  r"""-and """ + test + r""" } | Measure-Object | Select-Object -ExpandProperty Count""")
        out = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', script],
                             capture_output=True, text=True).stdout.strip()
        return out.isdigit() and int(out) > 0
    return False


def plan(entries, deleted, session, target_root, account):
    """Decide what adding a chat to `account` in the chat folder `target_root` would do:
    ('have', None) | ('copy', (path, data)) | ('skip', reason). The file to copy may be in another window's folder.
    `entries` come from read_entries (all folders to copy from); `deleted` is a set of deleted_ids."""
    mine = [1 for path, data in entries
            if data['cliSessionId'] == session and account_of(path) == account and root_of(path) == target_root]
    if mine:
        return 'have', None
    sources = [(path, data) for path, data in entries if data['cliSessionId'] == session]
    if not sources:
        return 'skip', 'no chat index file found for it on this computer'
    if any(path.stem.removeprefix('local_') in deleted for path, _ in sources):
        return 'skip', 'it was deleted in Claude Desktop'
    return 'copy', max(sources, key=lambda item: (activity(item[1]), item[0].stat().st_mtime))


def copy_into(source, data, root, account, workspace, backup_dir):
    """Write the chat's index file into the target account. Never overwrites; backs the source file up first."""
    target = root / account / workspace
    dest = target / source.name
    if dest.exists() or (target / ('deleted_' + source.stem.removeprefix('local_'))).exists():
        raise ValueError('the target already has this chat or a deletion marker for it')
    backup_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    shutil.copyfile(source, backup_dir / (source.parent.parent.name[:8] + '-' + source.name))
    copied = {k: v for k, v in data.items() if k not in STALE_FLAGS}
    fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)  # exclusive: never replaces a file Claude made
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as out:
            json.dump(copied, out, ensure_ascii=False)
    except OSError:
        dest.unlink(missing_ok=True)
        raise
    return dest


def set_fields(entry_path, fields, backup_dir):
    """Change top-level text fields (for example "model") of one chat's index file, leaving the rest as it was.
    The file is backed up first, rewritten through a temporary file, and checked to still be valid JSON."""
    backup_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    name = account_of(entry_path)[:8] + '-' + entry_path.name
    n = 2
    while (backup_dir / name).exists():
        name = f'{n}-' + account_of(entry_path)[:8] + '-' + entry_path.name
        n += 1
    shutil.copyfile(entry_path, backup_dir / name)
    data = json.loads(entry_path.read_text(encoding='utf-8'))
    data.update(fields)
    text = json.dumps(data, ensure_ascii=False)
    if any(json.loads(text).get(k) != v for k, v in fields.items()):
        raise ValueError('could not set the new values')
    temp = entry_path.with_name(entry_path.name + '.tmp-' + uuid.uuid4().hex[:6])
    temp.write_text(text, encoding='utf-8')
    os.replace(temp, entry_path)


def new_backup_dir(base):
    return Path(base) / 'desktop-backups' / (datetime.now().strftime('%Y%m%d-%H%M%S') + '-' + uuid.uuid4().hex[:6])
