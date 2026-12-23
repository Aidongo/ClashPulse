#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
mkdir -p .build
xcrun clang -c Sources/Read.c -o .build/PerfRead.o
xcrun swiftc -O -D PERFORMANCE -parse-as-library -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Read.h Sources/{App,Connections,Summary,Style,Identity,Traffic,Probe,Watches,Detection,Model,Chart,Dashboard,Details}.swift .build/PerfRead.o -lcurl -o .build/performance
.build/performance &
pid=$!
for i in {0..60}; do
    ps -p "$pid" -o etime=,%cpu=,rss=,time=
    if (( i < 60 )); then sleep 10; fi
done | tee .build/performance.txt
wait "$pid"
echo "Closed and exited"
