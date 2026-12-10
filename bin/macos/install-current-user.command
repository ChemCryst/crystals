#!/bin/sh
set -eu

script_dir=$(CDPATH= cd "$(/usr/bin/dirname "$0")" && /bin/pwd)
app_source="$script_dir/Crystals.app"
app_destination="$HOME/Applications/Crystals.app"
demo_source="$app_source/Contents/Resources/Crystals_Resources/demo"
demo_destination="$HOME/CRYSTALS Demo"

if [ ! -d "$app_source" ] || [ ! -d "$demo_source" ]; then
    echo "Crystals.app or its bundled demo folder is missing." >&2
    exit 1
fi

/bin/mkdir -p "$HOME/Applications" "$demo_destination"
/usr/bin/ditto "$app_source" "$app_destination"
/usr/bin/ditto "$demo_source" "$demo_destination"

printf 'Installed CRYSTALS to %s\nCopied demos to %s\n' "$app_destination" "$demo_destination"