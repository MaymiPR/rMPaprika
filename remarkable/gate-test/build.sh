#!/bin/sh
# Packs the app into the folder AppLoad expects. Needs Qt 6 rcc (RCC=/path/to/rcc to choose one).
# --no-compress: the reMarkable's Qt may lack the zstd support a newer rcc would use by default.
set -e
cd "$(dirname "$0")"
RCC="${RCC:-rcc}"
rm -rf output
mkdir -p output/rmpaprika-gate-test
cp icon.png manifest.json output/rmpaprika-gate-test/
"$RCC" --binary --no-compress -o output/rmpaprika-gate-test/resources.rcc application.qrc
echo "built output/rmpaprika-gate-test"
