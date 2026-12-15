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

# The sidebar build: the patch that adds the sidebar entry (it holds the entry's icon itself) and the app as one
# text file, its pictures held in it as data addresses (tablet/setup.sh of rmfakecloud-rs carries both as text).
mkdir -p output/sidebar/rmpaprika
icons=""
for f in ui/icons/*.png icon.png; do
    name=$(basename "$f" .png)
    [ "$f" = icon.png ] && name=logo
    icons="$icons\"$name\": \"data:image/png;base64,$(base64 < "$f" | tr -d '\n')\", "
done
awk -v map="{ ${icons%, } }" '/^    property var inlineIcons: \(\{\}\)$/ { print "    property var inlineIcons: (" map ")"; done = 1; next } { print } END { if (!done) exit 1 }' \
    ui/rmpaprika.qml > output/sidebar/rmpaprika/rmpaprika.qml
cp ../rmpaprika-sidebar-3.29.qmd output/sidebar/
echo "built output/sidebar"
