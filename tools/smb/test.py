import runpy
import sys
import tempfile
from pathlib import Path

app = runpy.run_path(sys.argv[1])
parse = app['parse']
uri = app['account_uri']
expected = ('smb://nas.local/temp', 'Alice')
assert parse(r'\\NAS.local\temp', '  Alice ') == expected
assert parse('smb://NAS.local/temp/', 'Alice') == expected
assert parse('nas.local/temp', 'Alice') == expected
assert uri(*expected) == 'smb://Alice@nas.local/temp'
assert uri(*parse('smb://nas.local/共享/a%20b', 'a@b')) == 'smb://a%40b@nas.local/%E5%85%B1%E4%BA%AB/a%20b'
assert parse(r'\\nas\a%20b', 'a')[0] == 'smb://nas/a%2520b'
for address, user in [('nas/temp',''), ('nas','a'), ('smb://nas/','a'), ('nas/temp','a:b'),
                      ('smb://user:test@nas/temp','a'), ('file:///tmp','a'), ('nas/../b','a'),
                      ('smb://nas/%2E%2E','a'), ('smb://nas/x%2Fy','a'), ('smb://nas/x%00','a'),
                      ('smb://nas/x?x=y','a'), ('nas//x','a'), ('smb://nas/x%ff','a')]:
    try:
        parse(address,user)
    except ValueError:
        continue
    raise AssertionError(address)
with tempfile.TemporaryDirectory() as tmp:
    file = Path(tmp) / 'config' / 'shares.json'
    parse.__globals__['HISTORY'] = file
    app['save_history']([expected])
    assert app['load_history']() == [expected] and file.stat().st_mode & 0o777 == 0o600
    file.write_text('[["smb://a:b@nas/test", "c"]]')
    assert app['load_history']() == []
print('PASS: SMB address normalization, mandatory account, unsafe input rejection and private history')
