#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
xcrun clang -c Sources/Read.c -o .build/TestRead.o
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Read.h Sources/{Card,Dashboard,Summary,Connections,Details,Model}.swift Widget/Activity.swift  Tests/Interaction.swift .build/TestRead.o -lcurl -o .build/interaction
.build/interaction
