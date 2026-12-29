#!/usr/bin/python3
"""Run a separate, short-lived Xwayland and count its DMA-BUFs in debugfs.
Only the monitor needs root; Xwayland and all clients run as the KDE user.
"""
import os
from pathlib import Path
import pwd
import secrets
import select
import subprocess as sp
import sys
import tempfile
import time

BUF = Path('/sys/kernel/debug/dma_buf/bufinfo')
FIX = 'libw603e-prime-close.so'
DRMFIX = '/usr/local/lib/libw603e-drmfix.so'


def snapshot(pid, title):
    rows = [s.split() for s in BUF.read_text().splitlines() if s[:1].isdigit()]
    mine = [r for r in rows if len(r) > 6 and r[6] == f'{pid}-Xwayland']
    capacity = sum(int(r[0]) for r in mine) // 1024
    pinned = sum(int(r[3]) == 3 for r in mine)
    avail = int(next(s.split()[1] for s in Path('/proc/meminfo').read_text().splitlines()
                     if s.startswith('MemAvailable:')))
    print(f'{title}: n={len(mine)} KiB={capacity} refs3={pinned} availableMiB={avail // 1024}', flush=True)
    if avail < 400 * 1024 or capacity > 12 * 1024:
        raise RuntimeError('memory limit')
    return len(mine), capacity


def test(mode, stress=False):
    if os.geteuid() or not BUF.exists():
        raise RuntimeError('need root with debugfs')
    account = pwd.getpwnam('w603e')
    uid, gid = account.pw_uid, account.pw_gid
    runtime = f'/run/user/{uid}'
    host = 'wayland-0'
    if not (Path(runtime) / host).is_socket():
        raise RuntimeError('no active compositor')
    print('===', mode, '===', flush=True)
    snapshot(-1, 'preflight')
    with tempfile.TemporaryDirectory(prefix='xwl-prime-', dir='/tmp') as tmp:
        display = 100 + secrets.randbelow(800)
        if Path(f'/tmp/.X11-unix/X{display}').exists() or Path(f'/tmp/.X{display}-lock').exists():
            raise RuntimeError('display occupied')
        auth = Path(tmp) / 'auth'
        auth.touch(mode=0o600)
        os.chown(auth, uid, gid)
        os.chown(tmp, uid, gid)
        env = dict(HOME=account.pw_dir, USER=account.pw_name, PATH='/usr/local/bin:/usr/bin:/bin',
                   LC_ALL='C.UTF-8', XDG_RUNTIME_DIR=runtime, WAYLAND_DISPLAY=host,
                   DISPLAY=f':{display}', XAUTHORITY=str(auth))
        opts = dict(user=uid, group=gid, extra_groups=os.getgrouplist(account.pw_name, gid), cwd=tmp)
        sp.run(['/usr/bin/xauth', '-q'], input=f'add :{display} . {secrets.token_hex(16)}\n',
               env=env, text=True, check=True, timeout=3, **opts)
        exe = 'Xwayland' if mode == 'installed' else '/usr/bin/Xwayland'
        preload = DRMFIX if mode != 'trial' else str(Path.cwd() / FIX) + ':' + DRMFIX
        rd, wr = os.pipe()
        try:
            server = sp.Popen([exe, f':{display}', '-nolisten', 'tcp', '-auth', str(auth),
                               '-rootless', '-noreset', '-displayfd', str(wr)],
                              env=dict(env, LD_PRELOAD=preload), pass_fds=(wr,),
                              stdin=sp.DEVNULL, start_new_session=True, **opts)
        finally:
            os.close(wr)
        try:
            if not select.select([rd], [], [], 8)[0] or os.read(rd, 64).strip() != str(display).encode():
                raise RuntimeError('test Xwayland did not become ready')
            pid = server.pid
            maps = Path(f'/proc/{pid}/maps').read_text()
            print('test PID', pid, 'shim', FIX in maps, 'drmfix', DRMFIX in maps, flush=True)
            if (FIX in maps) != (mode != 'stock') or DRMFIX not in maps or 'libgallium-' not in maps:
                raise RuntimeError('unexpected graphics libraries')
            snapshot(pid, 'initial')
            counts = []
            if stress:
                # Watch a single X server over many DRI3 client disconnects. No windows.
                for i in range(100):
                    result = sp.run([str(Path.cwd() / 'test-prime'), 'dri3'], env=env,
                                    stdin=sp.DEVNULL, capture_output=True, text=True, timeout=5, **opts)
                    if result.returncode or '0/6 live' not in result.stdout or server.poll() is not None:
                        raise RuntimeError(f'client {i+1}: {result.stdout} {result.stderr}')
                    if not i or (i+1) % 20 == 0:
                        counts.append(snapshot(pid, f'{i+1} clients closed'))
                print('DRI3: 100 clients / 600 imported buffers, no residual inodes', flush=True)
            else:
                for i in range(5):
                    if server.poll() is not None:
                        raise RuntimeError('test server stopped')
                    sp.run(['/usr/bin/xmessage', '-geometry', '156x72+20+40', '-timeout', '1', 'Buffer test'],
                           env=env, stdin=sp.DEVNULL, stderr=sp.PIPE, timeout=4, check=True, **opts)
                    time.sleep(0.25)
                    counts.append(snapshot(pid, f'window {i+1} closed'))
                result = sp.run([str(Path.cwd() / 'test-prime'), 'dri3'], env=env,
                                stdin=sp.DEVNULL, timeout=5, **opts)
                if result.returncode not in ((0, 1) if mode == 'stock' else (0,)):
                    raise RuntimeError(f'DRI3 test failed: {result.returncode}')
            time.sleep(1)
            final = snapshot(pid, 'settled')
            print('growth after warmup:', final[0] - counts[0][0], 'buffers,', final[1] - counts[0][1], 'KiB')
            out = sp.run(['/usr/bin/glxinfo', '-B'], env=env, capture_output=True, text=True,
                         check=True, timeout=6, **opts)
            print('\n'.join(s for s in out.stdout.splitlines() if 'renderer string' in s or 'direct rendering' in s))
            if 'Panfrost' not in out.stdout or server.poll() is not None:
                raise RuntimeError('Panfrost not active')
            if mode != 'stock' and (final[0] > counts[0][0] or final[1] > counts[0][1]):
                raise RuntimeError('persistent buffer growth')
        finally:
            os.close(rd)
            if server.poll() is None:
                server.terminate()
                server.wait(timeout=5)
            time.sleep(0.4)
            snapshot(server.pid, 'after private server exit')


if __name__ == '__main__':
    for m in sys.argv[1:]:
        if m == 'installed-stress':
            test('installed', stress=True)
            continue
        if m not in ('stock', 'trial', 'installed'):
            raise SystemExit('use stock, trial, installed or installed-stress')
        test(m)
