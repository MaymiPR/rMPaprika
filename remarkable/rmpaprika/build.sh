#!/bin/sh
# Packs the app into the folder AppLoad expects. Needs Qt 6 rcc (RCC=/path/to/rcc to choose one).
# --no-compress: the reMarkable's Qt may lack the zstd support a newer rcc would use by default.
set -e
cd "$(dirname "$0")"
RCC="${RCC:-rcc}"
rm -rf output
mkdir -p output/rmpaprika
cp icon.png manifest.json output/rmpaprika/
"$RCC" --binary --no-compress -o output/rmpaprika/resources.rcc application.qrc
echo "built output/rmpaprika"

# The sidebar build: the same QML as plain files, the patch that adds the sidebar entry, and the brand mark as
# the entry's icon (the sidebar recolours an SVG icon; a PNG with a background would not survive that).
mkdir -p output/sidebar/rmpaprika/icons
cp ui/rmpaprika.qml output/sidebar/rmpaprika/
cp ui/icons/*.png output/sidebar/rmpaprika/icons/
cp icon.png output/sidebar/rmpaprika/icons/logo.png
cp ../../docs/branding/rmpaprika-mark.svg output/sidebar/rmpaprika/icon.svg
cp ../rmpaprika-sidebar-3.29.qmd output/sidebar/
echo "built output/sidebar"
