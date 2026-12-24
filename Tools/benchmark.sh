#!/bin/zsh
set -eu
cd "${0:a:h}/.."

# Match Package.swift's language modes. Building only the model and persistence
# layers also catches accidental dependencies on the application or its views.
out=.build/benchmark
mkdir -p "$out"
swiftc -swift-version 5 -O -emit-library -static -emit-module \
  -emit-module-path "$out/FSRS.swiftmodule" -module-name FSRS \
  Vendor/FSRS/**/*.swift -o "$out/libFSRS.a"
swiftc -swift-version 6 -O -I "$out" -L "$out" -lFSRS \
  Sources/Folio/{Domain,Storage}/**/*.swift Tools/Benchmark.swift -o "$out/run"
"$out/run"
