#!/bin/zsh
set -eu
cd "${0:a:h}/.."
mkdir -p .build
swiftc -target arm64-apple-macosx15.0 -O -parse-as-library Tools/MotionCheck.swift -o .build/check-motion
exec .build/check-motion "${1:-Preview/SidebarMotion.mp4}"
