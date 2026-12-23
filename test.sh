#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
mkdir -p .build
xcrun clang -c Sources/Read.c -o .build/Read.o
xcrun swiftc -import-objc-header Sources/Read.h Sources/{Summary,Connections,Probe,Watches,Detection,Traffic}.swift Widget/{Activity,Ledger}.swift Tests/{Check,WidgetCheck}.swift .build/Read.o -lcurl -o .build/check
.build/check "$@"
