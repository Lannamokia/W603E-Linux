#!/usr/bin/python3
"""Run only in the release validator's disposable overlay as the desktop user."""
import json
import os
from pathlib import Path
import runpy
import tempfile
from unittest.mock import Mock, patch

assert os.getuid() == 1000
m = runpy.run_path('/usr/local/bin/w603e-wiliwili-hwdec', run_name='hwdec')
configure = m['configure']
app = m['APP']
with tempfile.TemporaryDirectory() as d:
    os.environ['HOME'] = d
    profile = Path(d) / '.var/app' / app / 'config/wiliwili/wiliwili_config.json'
    calls = []

    def fake(*args):
        calls.append(args)
        if args[1] == 'ps':
            return [app] if busy else []
        assert args == ('/bin/bash', m['APPLY'])
        if incompatible:
            raise RuntimeError('bad ABI')

    # A probe instance can stay visible briefly after flatpak run returns.
    # A real player opened in the meantime must still prevent any JSON write.
    with patch.dict(configure.__globals__) as env, patch('time.sleep') as wait:
        env['run'] = Mock(side_effect=[[], [], [app], [app], []])
        assert '已启用' in configure()[0] and wait.call_count == 2
        assert json.loads(profile.read_text()) == {'setting': {'player_hwdec': True}}
        profile.unlink()
        env['run'] = Mock(side_effect=[[], [], [app], [app]])
        with patch('time.monotonic', side_effect=[0, 1, 2, 8]):
            assert '手动' in configure()[0] and not profile.exists()

    with patch.dict(configure.__globals__, run=fake):
        for busy, incompatible in ((True, False), (False, True)):
            try:
                configure()
            except RuntimeError as e:
                assert ('退出' if busy else 'bad ABI') in str(e)
            else:
                raise AssertionError('failed open')
            assert not profile.exists()
        assert sum(c[0] == '/bin/bash' for c in calls) == 1
        busy = incompatible = False
        assert '已启用' in configure()[0]
        assert json.loads(profile.read_text()) == {'setting': {'player_hwdec': True}}
        assert profile.stat().st_mode & 0o777 == 0o600
        data = {'setting': {'player_hwdec': False, 'video_codec': 7}, 'other': ['测试', 42]}
        profile.write_text(json.dumps(data))
        assert '已启用' in configure()[0]
        data['setting']['player_hwdec'] = True
        assert json.loads(profile.read_text()) == data
        stamp = profile.stat().st_mtime_ns
        configure()
        assert profile.stat().st_mtime_ns == stamp
        for malformed in ('not JSON', '[]', '{"setting":{"player_hwdec":42}}'):
            profile.write_text(malformed)
            assert '手动' in configure()[0] and profile.read_text() == malformed
        profile.unlink()
        profile.symlink_to('missing')
        assert '手动' in configure()[0] and profile.is_symlink()
print('PASS: ARM64 wiliwili desktop actions: fresh/existing settings, retry, ABI failure, probe exit race, busy and invalid config protection')

# Exercise the actual worker without a display or network. Only an explicit
# confirmation may install a system Flatpak; a failed install must stop here.
worker = m['Assistant'].worker
install = ('/usr/bin/flatpak', 'install', '--system', '--noninteractive', '-y', 'flathub', app)
lookup = ('/usr/bin/flatpak', 'list', '--app', '--columns=application')
with patch.dict(worker.__globals__) as env:
    ui, glib, run, configure_mock = Mock(), Mock(), Mock(), Mock()
    env.update(GLib=glib, run=run, configure=configure_mock)
    configure_mock.return_value = ('硬件解码已启用', 'ok')
    run.return_value = []
    worker(ui, False)
    run.assert_called_once_with(*lookup)
    assert glib.idle_add.call_args.args[1] == '尚未安装 wiliwili' and glib.idle_add.call_args.args[3] is True
    configure_mock.assert_not_called()
    run.reset_mock()
    run.side_effect = RuntimeError('offline')
    worker(ui, True)
    run.assert_called_once_with(*install)
    glib.idle_add.assert_called_with(ui.display, '未能完成硬解配置', 'offline')
    configure_mock.assert_not_called()
    run.reset_mock()
    run.side_effect = None
    worker(ui, True)
    run.assert_called_once_with(*install)
    configure_mock.assert_called_once_with()
    glib.idle_add.assert_called_with(ui.display, *configure_mock.return_value)
    run.reset_mock()
    configure_mock.reset_mock()
    run.return_value = [app]
    worker(ui, False)
    run.assert_called_once_with(*lookup)
    configure_mock.assert_called_once_with()
    glib.idle_add.assert_called_with(ui.display, *configure_mock.return_value)
print('PASS: wiliwili install prompt, offline failure, confirmed install and already-installed paths (mock Flatpak)')
