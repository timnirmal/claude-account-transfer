import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'python'))
import claude_accounts as ca
import save_sessions

A = '11111111-1111-1111-1111-111111111111'
B = '22222222-2222-2222-2222-222222222222'
W = '33333333-3333-3333-3333-333333333333'


def write(root, account, local, **fields):
    folder = root / account / W
    folder.mkdir(parents=True, exist_ok=True)
    data = {'sessionId': 'local_' + local, 'cliSessionId': local, 'title': local, 'cwd': r'C:\work\app', **fields}
    (folder / f'local_{local}.json').write_text(json.dumps(data), encoding='utf-8')


class Transfer(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name) / 'claude-code-sessions'
        write(self.root, A, 'chat-1', lastActivityAt=5, interruptedByQuitAt=1)
        write(self.root, A, 'chat-2', lastActivityAt=9, spawnedFrom={'sessionId': 'local_chat-1'})
        write(self.root, A, 'chat-3', isArchived=True)
        write(self.root, A, 'chat-4')
        (self.root / A / W / 'deleted_chat-4').write_text('', encoding='utf-8')
        (self.root / B / W).mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def test_save_skips_archived_and_deleted_and_keeps_tree(self):
        chats = {c['cliSessionId']: c for c in save_sessions.collect(self.root, A)}
        self.assertEqual(set(chats), {'chat-1', 'chat-2'})
        self.assertEqual(chats['chat-2']['parent'], 'chat-1')
        self.assertEqual(chats['chat-1']['project'], 'app')

    def test_plan_and_copy(self):
        entries = ca.read_entries(self.root)
        deleted = ca.deleted_ids(self.root)
        self.assertEqual(ca.plan(entries, deleted, 'chat-1', self.root, A)[0], 'have')
        self.assertEqual(ca.plan(entries, deleted, 'nope', self.root, B)[0], 'skip')
        self.assertEqual(ca.plan(entries, deleted, 'chat-4', self.root, B)[0], 'skip')  # deleted: never brought back
        action, (source, data) = ca.plan(entries, deleted, 'chat-1', self.root, B)
        self.assertEqual(action, 'copy')
        backup = Path(self.tmp.name) / 'backup'
        dest = ca.copy_into(source, data, self.root, B, W, backup)
        copied = json.loads(dest.read_text(encoding='utf-8'))
        self.assertNotIn('interruptedByQuitAt', copied)
        self.assertEqual(copied['title'], 'chat-1')
        self.assertTrue(any(backup.iterdir()))
        with self.assertRaises(ValueError):  # never overwrites
            ca.copy_into(source, data, self.root, B, W, backup)
        self.assertEqual(ca.plan(ca.read_entries(self.root), deleted, 'chat-1', self.root, B)[0], 'have')

    def test_save_records_archived_chats_separately(self):
        chats = save_sessions.collect(self.root, A)
        self.assertEqual(save_sessions.archived_ids(self.root, A, chats), ['chat-3'])  # chat-4 is deleted, not archived

    def test_chat_can_be_copied_into_a_second_windows_folder(self):
        second = Path(self.tmp.name) / 'second' / 'claude-code-sessions'
        (second / A / W).mkdir(parents=True)  # the same account id is signed in in the second window too
        both = ca.read_entries(self.root) + ca.read_entries(second)
        deleted = ca.deleted_ids(self.root)
        action, (source, data) = ca.plan(both, deleted, 'chat-2', second, A)
        self.assertEqual(action, 'copy')  # lacking in the second folder, even though account A has it in the first
        self.assertEqual(ca.root_of(source), self.root)
        dest = ca.copy_into(source, data, second, A, W, Path(self.tmp.name) / 'backup2')
        self.assertEqual(ca.root_of(dest), second)
        both = ca.read_entries(self.root) + ca.read_entries(second)
        self.assertEqual(ca.plan(both, deleted, 'chat-2', second, A)[0], 'have')

    def test_profile_folders_and_name_check(self):
        self.assertEqual(ca.sessions_root('account2'), Path.home() / 'ClaudeProfiles' / 'account2' / 'claude-code-sessions')
        with self.assertRaises(ValueError):
            ca.app_folder('..\\evil')

    def test_set_fields_changes_only_those_fields_and_backs_up(self):
        path = self.root / A / W / 'local_chat-2.json'
        before = json.loads(path.read_text(encoding='utf-8'))
        backup = Path(self.tmp.name) / 'backup3'
        ca.set_fields(path, {'model': 'claude-sonnet-5-5', 'effort': 'medium'}, backup)
        after = json.loads(path.read_text(encoding='utf-8'))
        self.assertEqual(after, {**before, 'model': 'claude-sonnet-5-5', 'effort': 'medium'})
        self.assertEqual(json.loads(next(backup.iterdir()).read_text(encoding='utf-8')), before)
        self.assertEqual([p.name for p in path.parent.glob('*.tmp-*')], [])

    def test_home_workspace(self):
        self.assertEqual(ca.home_workspace(self.root, A), W)
        self.assertIsNone(ca.home_workspace(self.root, '44444444-4444-4444-4444-444444444444'))


if __name__ == '__main__':
    unittest.main()
