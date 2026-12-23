#!/bin/zsh
set -eu
cd "${0:a:h}/.."
mkdir -p .build/benchmark
swiftc -O -emit-library -static -emit-module -emit-module-path .build/benchmark/FSRS.swiftmodule -module-name FSRS Vendor/FSRS/**/*.swift -o .build/benchmark/libFSRS.a
swiftc -O -D INDEXED -I .build/benchmark -L .build/benchmark -lFSRS Sources/Folio/{Domain,Storage}/*.swift Tools/Benchmark.swift -o .build/benchmark/run
.build/benchmark/run
