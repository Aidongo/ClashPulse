#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
xcrun clang -c Sources/Read.c -o .build/Read.o
xcrun swiftc -import-objc-header Sources/Read.h Sources/{Summary,Connections}.swift Tests/Check.swift .build/Read.o -lcurl -o .build/check
.build/check "$@"
