"""Check W603E V2 RKFW against the build and the two official unpacker outputs.
Run with: python verify-rkfw.py <work> <directory-containing-delivery-update.img>
"""
from pathlib import Path
from struct import unpack_from
import hashlib, sys

if not __debug__:
    raise RuntimeError('Run without -O')
work, dist = map(Path, sys.argv[1:3])
profile = sys.argv[3] if len(sys.argv) == 4 else 'power1'
assert len(sys.argv) in (3, 4) and profile in ('power1', 'test15', 'test15-smb', 'mesa16')
pack, outer, inner = (work / d for d in ('pack','rkfw-unpacked','rkaf-unpacked'))
image = dist / 'update.img'

def sha(path):
    digest=hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda:f.read(8*1024*1024), b''):
            digest.update(block)
    return digest.hexdigest()

def manifest(path):
    return [line.split() for line in path.read_text('ascii').splitlines() if line.strip() and not line.startswith('#')]

def u32(data, index):
    return unpack_from('<I',data,index)[0]

items=manifest(pack/'package-file')
assert items==manifest(inner/'package-file')
assert [name for name,_ in items]==['package-file','parameter','bootloader','uboot','misc','resource','boot','rootfs']
flash=[0xffffffff,0,0xffffffff,0x4000,0x8000,0xa000,0x12000,0x52000]
assert (pack/'parameter.txt').read_bytes().endswith(b'0x00004000@0x00004000(uboot),0x00002000@0x00008000(misc),0x00008000@0x0000a000(resource),0x00040000@0x00012000(boot:bootable),-@0x00052000(rootfs:grow)\n')
root_hash=(work/'checks/rootfs.sha256').read_text().strip()
with image.open('rb') as f:
    h=f.read(102)
    assert h[:6]==b'RKFW\x66\x00' and h[21:25]==b'8653' and h[55:57]==b'HI'
    start,loader_bytes,offset,low=unpack_from('<IIII',h,25)
    size=low+(u32(h,57)<<32)
    assert start==len(h) and offset==start+loader_bytes and image.stat().st_size==offset+size+32
    assert f.read(loader_bytes)==(pack/'MiniLoaderAll.bin').read_bytes()==(outer/'boot.bin').read_bytes()
    assert size==(outer/'firmware.img').stat().st_size==(pack/'update.raw.img').stat().st_size
    af=f.read(2048)
    assert af[:4]==b'RKAF' and af[37:38]==b'H' and u32(af,4)+(u32(af,38)<<32)+4==size
    assert u32(af,136)==len(items)
    expected_offset=2048
    if profile != 'power1':
        pins = manifest(Path(__file__).with_name('mesa16.sha256' if profile == 'mesa16' else 'test15.sha256'))
        assert sorted(n for _, n in pins) == ['boot.img', 'resource.img']
        for digest, name in pins:
            assert sha(pack / name) == digest, name
        tag, power = 'TEST15_SC8886', '#15 | native V2 SC8886 / SBS | USB0 host'
        if profile == 'mesa16':
            tag, power = 'TEST16_MESA', '#16 | native V2 SC8886 / SBS | USB0 host | Mesa 26.1.6 / Panfrost'
        if profile in ('test15-smb', 'mesa16'):
            rows = (work / 'checks/packages.tsv').read_text().splitlines()
            installed = {r.split('\t')[0].split(':')[0] for r in rows if r.endswith('\tinstalled')}
            assert {'kio-extras', 'cifs-utils', 'smbclient', 'keyutils'} <= installed
            if profile == 'mesa16':
                assert {'libgl1-mesa-dri', 'libegl-mesa0', 'libglx-mesa0', 'mesa-libgallium', 'mesa-vulkan-drivers', 'mesa-utils'} <= installed
            tag += '_SMB'
            power += ' | KIO SMB + CIFS modules'
            if profile == 'mesa16':
                assert {'vlc', 'flatpak', 'plasma-discover', 'plasma-discover-backend-flatpak', 'kde-config-flatpak'} <= installed
                assert {'python3-gi', 'gir1.2-gtk-3.0', 'xdg-user-dirs'} <= installed
                tag += '_R5'
                power += ' | VA-API H.264 scaling lists | authenticated KIO SMB | Xwayland PRIME close | VLC private VA-API | Flatpak + Discover (USTC) | 1536 MiB zram + 2560 MiB swap after growfs | wiliwili desktop helper (ABI62) | Chrome private VA-API HEVC | MT7663S R4 SDIO RX reserve + BT timeout fixes'
    else:
        assert sha(pack / 'boot.img') == 'c4e12cca908e4977388dc4d45b89167c47daab784cd139d96f56ccc370735f10'
        tag, power = 'RC2_POWER1', '#14 | USB0 power + SBS notifier'
    print('W603E V2 / Debian 13 arm64 / KDE Plasma 6.3.6 / 2026-12-29 ' + tag)
    print('Rockchip RK3568 | RKFW > RKAF | GPT | 512-byte sectors | rootfs:grow')
    print(f'6.12.69-g470f9dccbdc4-dirty {power} | audio v3 + PDM1 | deep suspend | AFPTool 2.28 | RKImageMaker 2.23')
    print('\nPartition inputs (SHA256 / bytes / file):')
    for index,(name,filename) in enumerate(items):
        entry=af[140+112*index:252+112*index]
        pos,lba,blocks,n=unpack_from('<IIII',entry,96)
        if entry[87:88]==b'H': n+=u32(entry,88)<<32
        assert entry[:32].split(b'\0')[0].decode()==name
        assert entry[32:87].split(b'\0')[0].decode()==filename
        assert pos==expected_offset and blocks==(n+2047)//2048 and lba==flash[index]
        expected_offset=pos+blocks*2048
        if 3<=index<7:
            assert u32(entry,92)==flash[index+1]-lba and n<=u32(entry,92)*512
        src=pack/filename
        assert src.stat().st_size==n-(12 if name=='parameter' else 0)
        f.seek(offset+pos)
        if name=='parameter':
            assert f.read(8)==b'PARM'+(n-12).to_bytes(4,'little')
        if name!='rootfs':
            assert f.read(src.stat().st_size)==src.read_bytes()
        digest=root_hash if name=='rootfs' else sha(src)
        if name!='package-file': assert digest==sha(inner/filename),filename
        print(f'{digest}  {src.stat().st_size:10}  {filename}',flush=True)
    assert expected_offset+4==size
    f.seek(0)
    total=hashlib.sha256()
    # MD5 is the existing RKFW trailer, not the release integrity mechanism.
    legacy=hashlib.md5()
    left=offset+size
    while left:
        block=f.read(min(left,8*1024*1024)); assert block
        total.update(block); legacy.update(block); left-=len(block)
    trailer=f.read(); assert legacy.hexdigest().encode()==trailer
    total.update(trailer)
assert sha(pack/'update.img')==total.hexdigest()
print('\nVerified image (SHA256 / bytes / file):')
print(total.hexdigest(),image.stat().st_size,'update.img')
print('PASS: RKFW length/trailer, loader, RKAF 64-bit sizes, partition boundaries, official unpack round trip, delivery SHA256.')
