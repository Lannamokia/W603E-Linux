"""Run on Linux without a live desktop. Use a fake kscreen-doctor on PATH."""
import json
import os
from pathlib import Path
import subprocess
import tempfile


overlay = Path(__file__).resolve().parents[1] / 'kde-rootfs-overlay'
script = overlay / 'usr/local/bin/w603e-display'
config = json.loads((overlay / 'etc/xdg/kwinoutputconfig.json').read_text())
assert config == [{'name': 'outputs', 'data': [{'connectorName': 'eDP-1', 'scale': 1.25}]},
                  {'name': 'setups', 'data': []}]

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    mock = root / 'kscreen-doctor'
    mock.write_text(r'''#!/bin/sh
case "$1" in
    -j) echo "$OUTPUTS" ;;
    *) printf '%s\n' "$@" >> "$XDG_CONFIG_HOME/calls"; exit "$FAIL" ;;
esac
''')
    mock.chmod(0o755)
    native = root / 'w603e-kscreen-osd'
    native.write_text(mock.read_text())
    native.chmod(0o755)
    launcher = root / 'w603e-display'
    launcher.write_text(script.read_text().replace('/usr/local/libexec/w603e-kscreen-osd', str(native)))
    calls = root / 'calls'
    pref = root / 'w603e/display-pref'
    env = dict(os.environ, XDG_CONFIG_HOME=tmp, XDG_STATE_HOME=tmp, WAYLAND_DISPLAY='fake', PATH=tmp + ':/usr/bin:/bin')

    def run(mode='auto', scale=1.25, ext='HDMI-A-1', connected=True, enabled=True, fail=False):
        outputs = [dict(name='eDP-1', scale=scale, connected=True, enabled=enabled, rotation=1)]
        if ext:
            outputs.append(dict(name=ext, connected=connected))
        calls.unlink(missing_ok=True)
        result = subprocess.run(['bash', launcher, mode], env=dict(
            env, OUTPUTS=json.dumps({'outputs': outputs}), FAIL=str(int(fail))))
        assert result.returncode == int(fail), (mode, result.returncode)
        args = calls.read_text().splitlines() if calls.exists() else []
        assert not any('eDP-1.scale' in arg or 'output.-.' in arg for arg in args), args
        return args

    assert not run(ext=None) and not run(connected=False)
    for scale, x in [(1.25, 1536), (1, 1920), (1.5, 1280), (1.75, 1098)]:
        args = run(scale=scale)
        assert f'output.HDMI-A-1.position.{x},0' in args and 'output.HDMI-A-1.scale.1' in args
    assert not pref.exists()
    assert 'output.HDMI-A-1.disable' in run('internal')
    assert 'output.eDP-1.enable' in run('internal', ext=None)
    assert run('mirror') == ['--layout', 'mirror']
    state = root / 'w603e/kscreen-mirror.ini'
    state.touch()
    assert run('extend') == ['--layout', 'right']
    assert run('internal') == ['--layout', 'internal']
    assert run('external') == ['--layout', 'external']
    assert run('extend4k')[:2] == ['--layout', 'right']
    state.unlink()
    assert 'output.DP-1.mode.3840x2160@60' in run('extend4k', ext='DP-1')
    assert 'output.eDP-1.disable' in run('external')
    assert 'output.HDMI-A-1.mode.3840x2160@60' in run('external4k')
    assert 'output.eDP-1.enable' in run(ext=None, enabled=False)
    assert 'output.eDP-1.disable' in run()
    run('extend', fail=True)
    assert pref.read_text().strip() == 'external4k'
    assert 'output.HDMI-A-1.position.1536,0' in run('extend', enabled=False)
    assert 'output.HDMI-A-1.position.1280,0' in run(scale=1.5)
print('PASS: eDP default, personal scales, mirror, dock/undock, 4K, DP and preference recovery')
