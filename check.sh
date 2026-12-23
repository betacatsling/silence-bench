#!/bin/zsh
set -eu
cd "${0:a:h}"
swift test -j 4
