#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
mkdir -p .build
xcrun clang -c Sources/Read.c -o .build/Read.o
xcrun swiftc -j 2 -import-objc-header Sources/Read.h Sources/{Summary,Connections,Probe,Watches,Detection,Traffic,Routing,Storage}.swift Widget/{Activity,Ledger}.swift Tests/{Check,WidgetCheck,RoutingCheck}.swift .build/Read.o -lcurl -o .build/check
.build/check "$@"
