"""Run only on the throwaway copy AFTER the release filesystem has been built."""
import os, pty, secrets, select, signal, subprocess, sys, time
from pathlib import Path

root = Path(sys.argv[1]).resolve(strict=True)
if not __debug__ or not root.parent.name.startswith('w603e-rc.') or root.name != 'root':
    raise RuntimeError('Expected a throwaway RC staging directory')
marker = root / 'etc/w603e-setup-pending'
script = '/usr/local/sbin/w603e-first-login'
assert marker.is_file()
def status():
    return subprocess.check_output(['chroot', root, '/usr/bin/passwd', '-S', 'w603e']).split()[1]
assert status() == b'L'
child, fd = pty.fork()
if child == 0:
    os.execlp('chroot', 'chroot', str(root), script)
# No test password in the image, build logs, environment or command line.
pw = secrets.token_hex(14).encode()
pending = b''
try:
    for prompt, answer in [(b'New password:', pw), (b'Retype new password:', pw+b'x'),
                           (b'New password:', pw), (b'Retype new password:', pw),
                           (b'Password saved.', None)]:
        end = time.monotonic() + 25
        while prompt not in pending:
            if not select.select([fd], [], [], max(0, end-time.monotonic()))[0]:
                raise TimeoutError(prompt)
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                chunk = b''
            if not chunk:
                raise RuntimeError(pending.replace(pw, b'[redacted]'))
            pending += chunk
            assert pw not in pending, 'unexpected tty echo'
        pending = pending.split(prompt, 1)[1]
        if answer:
            assert marker.is_file()
            os.write(fd, answer+b'\n')
    result = os.waitpid(child, 0)[1]
    child = None
    assert result == 0
finally:
    os.close(fd)
    if child is not None:
        try:
            os.kill(child, signal.SIGKILL)
        except ProcessLookupError:
            pass
        os.waitpid(child, 0)
assert not marker.exists() and status() == b'P'
subprocess.run(['chroot', root, script], check=True, timeout=10, stdin=subprocess.DEVNULL)
print('PASS arm64 PAM: locked -> mismatch/retry -> password set, hidden input, no second prompt')
