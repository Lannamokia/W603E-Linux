from pathlib import Path
import sys,struct,subprocess,json

# Only unencrypted synthetic single-video-track MP4s with 72 frames. Record
# format is LE32 length + bytes, first hvcC/avcC and then the video packets.
if len(sys.argv)!=5:
    sys.exit('pack-tests.py OUTPUT_DIR H264.mp4 HEVC.mp4 MAIN10.mp4')
out = Path(sys.argv[1]).resolve(strict=True)
for codec, path in zip(('avc', 'hevc', 'main10'), sys.argv[2:]):
    src = Path(path).resolve(strict=True)
    if src.stat().st_size > 16 * 1024 * 1024:
        sys.exit('only short test clips are supported')
    data = src.read_bytes()
    tag = b'avcC' if codec == 'avc' else b'hvcC'
    offset = data.index(tag)
    size, = struct.unpack_from('>I', data, offset-4)
    if size < 12 or size > 65536 or offset + size - 4 > len(data):
        sys.exit('bad MP4 codec configuration record')
    ps = data[offset+4:offset+size-4]
    info = json.loads(subprocess.check_output([
        'ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_packets',
        '-show_entries', 'packet=size,pos:stream=codec_name,pix_fmt,width,height', '-of', 'json', str(src)]))
    st = info['streams'][0]
    if (st['codec_name'] != ('h264' if codec == 'avc' else 'hevc') or
            st['pix_fmt'] != ('yuv420p10le' if codec == 'main10' else 'yuv420p') or
            st['width'] > 1920 or st['height'] > 1080 or len(info['packets']) != 72):
        sys.exit('unexpected stream format or packet count')
    with (out / (codec+'.pkt')).open('wb') as f:
        f.write(struct.pack('<I', len(ps)) + ps)
        for packet in info['packets']:
            pos, n = int(packet['pos']), int(packet['size'])
            if not (0 < n <= 2000000 and 0 <= pos <= len(data)-n):
                sys.exit('invalid packet')
            f.write(struct.pack('<I', n) + data[pos:pos+n])
