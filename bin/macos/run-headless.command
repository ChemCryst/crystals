#!/bin/sh
set -eu

crystals_dir=$(CDPATH= cd "$(/usr/bin/dirname "$0")" && /bin/pwd)
export CRYSDIR="$crystals_dir/"
exec "$crystals_dir/crystals" "$@"