#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
mkdir -p .build/acceptance
mode=dashboard
for argument in "$@"; do
    if [[ "$argument" == "--background" ]]; then mode=background; fi
done
for argument in "$@"; do
    if [[ "$argument" == "--visible-status" ]]; then mode="$mode-visible"; fi
done
for argument in "$@"; do
    if [[ "$argument" == "--quick" ]]; then mode="$mode-quick"; fi
    if [[ "$argument" == "--ten-minutes" ]]; then mode="$mode-10m"; fi
done
binary=".build/performance-$mode"
# Compile against a private fixture socket. No controller paths remain in this binary.
fixture=$(mktemp -d .build/perf.XXXXXX)
export PULSE_TEST_SOCKET="$fixture/fixture.sock"
sed "s|/tmp/verge/verge-mihomo.sock|$PULSE_TEST_SOCKET|g" Sources/Read.c > "$fixture/Read.c"
if grep -q /tmp/verge "$fixture/Read.c"; then exit 1; fi
xcrun clang -O2 -ISources -c "$fixture/Read.c" -o "$fixture/Read.o"
xcrun swiftc -j 2 -O -D PERFORMANCE -D LOG_FIXTURE -parse-as-library -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Read.h Sources/{App,Connections,Summary,Style,Identity,Traffic,Probe,Watches,Detection,Model,Chart,Dashboard,Details,Routing,Storage,System,Groups,WatchNavigation,Rejections,Status}.swift Widget/{Activity,Ledger}.swift "$fixture/Read.o" -lcurl -o "$binary"
python3 - "$binary" "$@" <<'PY'
import subprocess, time, sys, json, os
sys.dont_write_bytecode=True
from Tests.LogFixture import Fixture
fixture = Fixture(os.environ["PULSE_TEST_SOCKET"])
from pathlib import Path
background = '--background' in sys.argv
visible = '--visible-status' in sys.argv
quick = '--quick' in sys.argv
ten = '--ten-minutes' in sys.argv
mode = ('background' if background else 'dashboard')+('-visible' if visible else '')+('-quick' if quick else '-10m' if ten else '')
file = Path('.build/acceptance/3.3-performance-'+mode+'.txt')
args = [sys.argv[1]] + (['--background-performance'] if background else []) + (['--quick-performance'] if quick else []) + (['--ten-minute-performance'] if ten else []) + (['--visible-status-performance'] if visible else [])
with file.open('w') as log:
    child = subprocess.Popen(args, stdout=log, stderr=log)
    started = time.monotonic()
    points = []
    deadline = 95 if quick else 650 if ten else 1850 if background else 650
    while child.poll() is None and time.monotonic()-started < deadline:
        sample = subprocess.run(['ps','-p',str(child.pid),'-o','time=,rss='],capture_output=True,text=True).stdout.split()
        if len(sample) == 2:
            minutes, seconds = sample[0].split(':')
            points.append({'seconds':round(time.monotonic()-started,2),'cpu_seconds':int(minutes)*60+float(seconds),'rss_kib':int(sample[1])})
            log.write(json.dumps(points[-1])+'\n'); log.flush()
        time.sleep(10)
    if child.poll() is None:
        child.terminate(); child.wait(timeout=10)
        raise SystemExit('FAIL performance timeout')
    summary = {'mode':mode,'exit':child.returncode,'samples':len(points),'status_visible':visible,'synthetic':True}
    if len(points)>1:
        summary['average_cpu_percent'] = (points[-1]['cpu_seconds']-points[0]['cpu_seconds'])/(points[-1]['seconds']-points[0]['seconds'])*100
        summary['duration_seconds'] = points[-1]['seconds']-points[0]['seconds']
        summary['rss_first_kib'] = points[min(3,len(points)-1)]['rss_kib']
        summary['rss_last_kib'] = points[-1]['rss_kib']
    log.flush()
    for line in file.read_text().splitlines():
        if line.startswith('PERFORMANCE '):
            measured = json.loads(line.removeprefix('PERFORMANCE '))
            summary.update(measured)
            summary['average_cpu_percent'] = measured['cpu_seconds']/measured['duration_seconds']*100
    Path('.build/acceptance/3.3-performance-'+mode+'.json').write_text(json.dumps(summary,indent=2)+'\n')
    print(json.dumps(summary))
    if child.returncode: raise SystemExit(child.returncode)
    if 'cpu_seconds' not in summary: raise SystemExit('FAIL missing process CPU measurement')
    if visible and not summary.get('status_visible'): raise SystemExit('FAIL visible status not measured')
    if quick and not 70 <= summary['duration_seconds'] <= 90: raise SystemExit('FAIL quick duration')
    if background:
        if fixture.requests or summary['stream_rejections']: raise SystemExit("FAIL background stream")
    elif len(fixture.requests) != 1 or summary['stream_rejections'] < summary['duration_seconds']*4:
        raise SystemExit("FAIL missing synthetic log traffic")
    if summary['stable_draws']: raise SystemExit('FAIL unstable icon')
    if summary['stable_reloads']: raise SystemExit('FAIL unstable widget')
    if visible and not quick and summary['duration_seconds'] < (1800 if background and not ten else 600): raise SystemExit('FAIL short measurement')
    if summary['average_cpu_percent'] >= (0.5 if background else 5.0): raise SystemExit('FAIL CPU budget')
PY
