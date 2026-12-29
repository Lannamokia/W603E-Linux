#!/usr/bin/env python3
"""W603E Wayland: measure Chrome without opening or closing the user's tabs.

Run as the desktop user. --sample 20 only observes process/system counters.
With no arguments compare the installed wrapper and zero-copy in ABBA order.
Results are animation callback times, not display presentation timestamps.
"""
import argparse
from collections import Counter
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import secrets
import subprocess
import tempfile
import time


VARIANTS = {
    'stock': [],
    'zero-copy': ['--enable-zero-copy'],
    'no-zero-copy': ['--disable-zero-copy'],
    'raster-2': ['--num-raster-threads=2'],
    'cpu-raster': ['--disable-gpu-rasterization'],  # takes priority over wrapper's enable flag
    'small': [],  # pixel-load control, not a proposed launcher change
}
PHASES = ['transform', 'scroll', 'heavy']
PAGE = '''<!doctype html><html lang="zh"><meta charset="utf-8"><title>W603E 本地滚动测试</title>
<style>
html{background:#e7edf2;color:#143451;font:20px sans-serif}body{margin:0}
header{position:fixed;inset:0 0 auto;background:#142e48;color:white;padding:20px 5%;z-index:5}
main{width:89%;margin:100px auto 0;display:grid;grid-template-columns:repeat(3,1fr);gap:16px}
section{height:205px;background:white;border-radius:8px;overflow:hidden}p{padding:0 20px;font-size:18px;line-height:1.6}
i{display:block;height:98px;background:linear-gradient(125deg,#009587,#69aba1 55%,#f5b941)}
.heavy section{box-shadow:0 5px 13px #10283a27}
.heavy i{background:repeating-radial-gradient(ellipse at 33% 27%,#007775,#008877 9px,#58c1a9 12px,#f3dc8e 25px)}
.transform{will-change:transform}</style>
<header>W603E · __VARIANT__ · <b id="phase">预热</b> · 测试结束后自动关闭</header><main></main>
<script>
const list=document.querySelector('main'), phase=document.getElementById('phase');
list.innerHTML=Array.from({length:390},(_,i)=>`<section><i style="background-position:${i*7}px 0"></i>
<p>测试区块 № ${i+1} · W603E<br>RK3568 / KDE Plasma / Wayland</p></section>`).join('');
const result={w:innerWidth,h:innerHeight,dpr:devicePixelRatio,invalid:document.hidden,series:[]};
document.onvisibilitychange=()=>{if(document.hidden) result.invalid=true};
window.onresize=()=>{if(result.w!==innerWidth || result.h!==innerHeight) result.invalid=true};
const wait=ms=>new Promise(r=>setTimeout(r,ms));
async function run(type,warmup=false){
  phase.textContent=warmup?'预热':type; scrollTo(0,0);list.className=type;list.style.transform='';
  await wait(450);
  if(!warmup) await fetch(location.pathname,{method:'POST',body:JSON.stringify({phase:type})});
  const delta=[]; let start, last;
  await new Promise(resolve=>{
    function tick(t){
      if(start===undefined) start=t;
      const elapsed=t-start, y=Math.round(1.4*elapsed);
      if(type==='transform') list.style.transform=`translate3d(0,${-y}px,0)`;
      else scrollTo(0,y);
      if(last!==undefined && last-start>=1000) delta.push(t-last);
      last=t;
      if(elapsed<(warmup?3000:5600)) requestAnimationFrame(tick); else resolve();
    }
    requestAnimationFrame(tick);
  });
  if(warmup) return;
  delta.sort((a,b)=>a-b);
  if(!delta.length){result.invalid=true;return;}
  result.series.push({type,frames:delta.length,raf_fps:+(1000*delta.length/delta.reduce((a,b)=>a+b)).toFixed(1),
    p95_ms:+delta[Math.ceil(delta.length*.95)-1].toFixed(1),over_25ms_pct:+(100*delta.filter(x=>x>25).length/delta.length).toFixed(1)});
}
(async()=>{
  await document.fonts.ready; await wait(1200); await run('scroll',true);
  for(const type of __ORDER__) await run(type);
  const gl=document.createElement('canvas').getContext('webgl');
  const ext=gl && gl.getExtension('WEBGL_debug_renderer_info');
  if(ext) result.gpu=gl.getParameter(ext.UNMASKED_RENDERER_WEBGL);
  phase.textContent='完成';await fetch(location.pathname,{method:'POST',body:JSON.stringify(result)});
})();</script></html>'''


def counters(group=None):
    # Keep only process roles and tick counters. Chrome may replace argv NULs with spaces.
    usage = {}
    for proc in Path('/proc').glob('[0-9]*'):
        try:
            stat = (proc / 'stat').read_bytes()
            comm, _, tail = stat.rpartition(b') ')
            name = comm.partition(b'(')[2]
            fields = tail.split()  # starts at field 3 (state)
            if name == b'kwin_wayland':
                role = 'kwin'
            elif name.lower().startswith((b'chrome', b'chromium', b'crrenderer', b'crgpu')):
                if group is not None and int(fields[2]) != group:
                    continue
                args = (proc / 'cmdline').read_bytes().replace(b'\0', b' ').split()
                kind = next((a[7:] for a in args if a.startswith(b'--type=')), b'browser')
                role = {b'renderer': 'renderer', b'gpu-process': 'gpu_process',
                        b'browser': 'browser'}.get(kind, 'other')
            else:
                continue
            usage[proc.name, fields[19], role] = int(fields[11]) + int(fields[12])
        except (OSError, IndexError, ValueError):
            continue
    vm = {k: int(v) for k, v in map(str.split, Path('/proc/vmstat').read_text().splitlines())
          if k in ('pswpin', 'pswpout', 'pgmajfault')}
    return time.monotonic(), usage, vm


def sample(prev, group=None):
    now = counters(group)
    dt = now[0] - prev[0]
    cpu = Counter()
    for key, ticks in now[1].items():
        cpu[key[2]] += ticks - prev[1].get(key, ticks)
    mem = next(x.split()[1] for x in Path('/proc/meminfo').read_text().splitlines() if x.startswith('MemAvailable:'))
    data = {'cpu_pct': {k: round(v * 100 / dt / os.sysconf('SC_CLK_TCK')) for k, v in cpu.items()},
            'avail_MiB': int(mem) // 1024, **{k: v - prev[2][k] for k, v in now[2].items()}}
    for name in ('fde60000.gpu', 'dmc'):
        try:
            data[name] = (Path('/sys/class/devfreq') / name / 'load').read_text().strip()
        except OSError:
            pass
    return now, data


def run(variant, order, verbose):
    token = '/' + secrets.token_hex(16)
    results = []
    phases = {}
    page = PAGE.replace('__ORDER__', json.dumps(order)).replace('__VARIANT__', variant).encode()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if self.path != token:
                return self.send_error(404)
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.send_header('Content-Length', str(len(page)))
            self.end_headers()
            self.wfile.write(page)

        def do_POST(self):
            if self.path != token:
                return self.send_error(404)
            size = int(self.headers.get('Content-Length', 0))
            if not 0 < size <= 2048:
                return self.send_error(400)
            data = json.loads(self.rfile.read(size))
            if data.get('phase') in PHASES:
                phases[data['phase']] = time.monotonic()
            else:
                results.append(data)
            self.send_response(204)
            self.end_headers()

    with tempfile.TemporaryDirectory(prefix='w603e-bench-', dir=os.environ['XDG_RUNTIME_DIR']) as tmp, \
            HTTPServer(('127.0.0.1', 0), Handler) as server:
        server.timeout = .2
        size = '1100,674' if variant == 'small' else '1650,1010'
        cmd = ['/usr/local/bin/chrome-hw', '--user-data-dir=' + tmp, '--no-first-run',
               '--no-default-browser-check', '--disable-background-networking', '--disable-sync',
               '--disable-component-update', '--window-size=' + size, *VARIANTS[variant],
               f'--app=http://127.0.0.1:{server.server_port}{token}']
        proc = subprocess.Popen(cmd, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            start = time.monotonic()
            samples = []
            prev = counters(proc.pid)
            while not results and proc.poll() is None and time.monotonic() - start < 45:
                server.handle_request()
                if time.monotonic() - prev[0] >= 1:
                    prev, data = sample(prev, proc.pid)
                    samples.append((prev[0], data))
                    if verbose:
                        print(json.dumps({'variant': variant, 'seconds': round(prev[0]-start, 1), **data}), flush=True)
            if not results or results[0]['invalid'] or [x['type'] for x in results[0]['series']] != order:
                raise SystemExit('Missing, hidden or resized sample; comparison aborted')
            for item in results[0]['series']:
                begin = phases[item['type']]
                steady = [s for t, s in samples if 2 <= t - begin <= 5.6]
                if steady:
                    item['cpu_pct'] = {k: round(sum(s['cpu_pct'].get(k, 0) for s in steady)/len(steady))
                                       for k in ('kwin', 'gpu_process', 'renderer', 'browser')}
            print(json.dumps({'variant': variant, 'result': results[0]}), flush=True)
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
            # Chrome helpers may finish writing the temporary profile after the browser exits.
            for _ in range(30):
                try:
                    os.killpg(proc.pid, 0)
                except ProcessLookupError:
                    break
                time.sleep(.1)
            time.sleep(.5)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verbose', action='store_true', help='also print per-second benchmark samples')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--sample', type=int, metavar='SECONDS')
    mode.add_argument('--compare', choices=sorted(set(VARIANTS)-{'stock'}), default='zero-copy')
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error('run as the desktop user, not root')
    if args.sample is not None:
        if args.sample < 1:
            parser.error('sample duration must be positive')
        prev = counters()
        for _ in range(args.sample):
            time.sleep(1)
            prev, data = sample(prev)
            print(json.dumps(data), flush=True)
        return
    for variant in ('stock', args.compare):
        run(variant, PHASES, args.verbose)
    for variant in (args.compare, 'stock'):
        run(variant, PHASES[::-1], args.verbose)


if __name__ == '__main__':
    main()
