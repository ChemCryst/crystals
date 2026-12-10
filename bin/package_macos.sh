#!/usr/bin/env bash
set -euo pipefail

variant=${1:?Usage: package_macos.sh headless|gui BUILD_DIR VERSION OUTPUT_DIR}
build_dir=$(cd "${2:?Build directory required}" && pwd)
version=${3:?Version required}
output_dir=${4:?Output directory required}
repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
    printf 'Invalid package version: %s\n' "$version" >&2
    exit 2
fi
if [[ -z "${CONDA_PREFIX:-}" ]]; then
    echo "CONDA_PREFIX must point to the macOS build environment." >&2
    exit 2
fi

mkdir -p "$output_dir"
output_dir=$(cd "$output_dir" && pwd)
stage=$(mktemp -d "${TMPDIR:-/tmp}/crystals-package.XXXXXX")
trap 'rm -rf "$stage"' EXIT

tools=(cif2cry convplat crystals csd2cry ctwin delred diffin hklf52cry parst-98 pcf2cry platanom reindex shelx2cry shelxs)
if [[ "$variant" == gui ]]; then
    tools+=(crystalscl)
elif [[ "$variant" != headless ]]; then
    printf 'Unknown build variant: %s\n' "$variant" >&2
    exit 2
fi

copy_runtime_files() {
    local source_dir=$1
    local destination=$2
    local name
    mkdir -p "$destination"
    for name in MCE demo datafiles manual precomp script; do
        if [[ ! -d "$source_dir/$name" ]]; then
            printf 'Missing runtime resource: %s\n' "$source_dir/$name" >&2
            exit 1
        fi
        ditto "$source_dir/$name" "$destination/$name"
    done
    for name in "$source_dir"/*.srt; do
        [[ -f "$name" ]] && cp -p "$name" "$destination/"
    done
    for name in commands.dsc Tables.txt form.dat; do
        if [[ ! -f "$source_dir/$name" ]]; then
            printf 'Missing runtime file: %s\n' "$source_dir/$name" >&2
            exit 1
        fi
        cp -p "$source_dir/$name" "$destination/"
    done
    for name in "${tools[@]}"; do
        if [[ ! -x "$source_dir/$name" ]]; then
            printf 'Missing executable: %s\n' "$source_dir/$name" >&2
            exit 1
        fi
        cp -p "$source_dir/$name" "$destination/$name"
    done
}

add_conda_rpath() {
    local binary=$1
    if ! otool -l "$binary" | grep -Fq "$CONDA_PREFIX/lib"; then
        install_name_tool -add_rpath "$CONDA_PREFIX/lib" "$binary"
    fi
}

if [[ "$variant" == headless ]]; then
    dist_name="CRYSTALS-${version}-macos-x86_64"
    dist="$stage/$dist_name"
    copy_runtime_files "$build_dir" "$dist"
    cp -p "$repo_root/bin/macos/run-headless.command" "$dist/Run CRYSTALS.command"
    chmod 755 "$dist/Run CRYSTALS.command"
    for name in "${tools[@]}"; do
        add_conda_rpath "$dist/$name"
    done
    delocate-path -v -L "$dist/lib" --executable-path "$dist/crystals" "$dist"
    tar -C "$stage" -czf "$output_dir/${dist_name}.tar.gz" "$dist_name"
    exit 0
fi

pkg_root="$stage/pkgroot"
app="$pkg_root/Applications/Crystals.app"
contents="$app/Contents"
resources="$contents/Resources/Crystals_Resources"
frameworks="$contents/Frameworks"
mkdir -p "$contents/MacOS" "$contents/Resources" "$frameworks"
cp -p "$build_dir/crystals" "$contents/MacOS/crystals-bin"
clang -Wall -Wextra -Werror \
    "$repo_root/bin/macos/gui-launcher.c" \
    -o "$contents/MacOS/crystals"
cp -p "$repo_root/gui/mac/Crystals.icns" "$contents/Resources/Crystals.icns"
cp -p "$repo_root/gui/mac/DSCFile.icns" "$contents/Resources/DSCFile.icns"
copy_runtime_files "$build_dir" "$resources"

python3 - "$contents/Info.plist" "$version" <<'PY'
import plistlib
import sys

plist_path, version = sys.argv[1:]
plist = {
    "CFBundleDevelopmentRegion": "English",
    "CFBundleDocumentTypes": [{
        "CFBundleTypeExtensions": ["dsc"],
        "CFBundleTypeIconFile": "DSCFile.icns",
        "CFBundleTypeName": "CRYSTALS data file",
        "CFBundleTypeRole": "Editor",
    }],
    "CFBundleExecutable": "crystals-bin",
    "CFBundleIconFile": "Crystals.icns",
    "CFBundleIdentifier": "uk.ac.ox.chem.crystals",
    "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "CRYSTALS",
    "CFBundlePackageType": "APPL",
    "CFBundleShortVersionString": version,
    "CFBundleVersion": version,
    "LSMinimumSystemVersion": "12.0",
    "NSHighResolutionCapable": True,
}
with open(plist_path, "wb") as stream:
    plistlib.dump(plist, stream, fmt=plistlib.FMT_XML, sort_keys=True)
PY

for name in "${tools[@]}"; do
    add_conda_rpath "$resources/$name"
done
add_conda_rpath "$contents/MacOS/crystals-bin"

# delocate re-signs binaries as it changes install names. 
# Move Info.plist out of the temporary tree so codesign 
# treats the executable as standalone rather
# than validating framework libraries that 
# are not signed yet.
delocate_root="$stage/delocate-root"
delocate_contents="$delocate_root/Contents"
mkdir -p "$delocate_root"
ditto "$contents" "$delocate_contents"
mv "$delocate_contents/Info.plist" "$stage/Info.plist"
delocate-path -v -L "$delocate_contents/Frameworks" \
    --executable-path "$delocate_contents/MacOS/crystals-bin" "$delocate_root"
rm -rf "$contents"
ditto "$delocate_contents" "$contents"
mv "$stage/Info.plist" "$contents/Info.plist"

bundled_libcxx="$frameworks/libc++.1.0.dylib"
if [[ -f "$bundled_libcxx" ]]; then
    for library in "$frameworks"/*.dylib; do
        if otool -L "$library" | grep -Fq '@loader_path/libc++.1.0.dylib'; then
            install_name_tool -change '@loader_path/libc++.1.0.dylib' '/usr/lib/libc++.1.dylib' "$library"
        fi
    done
    rm "$bundled_libcxx"
fi

/usr/bin/codesign --force --deep --sign - "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/plutil -lint "$contents/Info.plist"

scripts="$stage/package-scripts"
mkdir -p "$scripts"
cp -p "$repo_root/bin/macos/postinstall" "$scripts/postinstall"
chmod 755 "$scripts/postinstall"
pkgbuild \
    --root "$pkg_root" \
    --component-plist "$repo_root/bin/macos/component.plist" \
    --scripts "$scripts" \
    --install-location / \
    --identifier uk.ac.ox.chem.crystals \
    --version "$version" \
    "$output_dir/CRYSTALS-${version}-macos-x86_64.pkg"

dmg_root="$stage/dmg-root"
mkdir -p "$dmg_root"
ditto "$app" "$dmg_root/Crystals.app"
cp -p "$repo_root/bin/macos/install-current-user.command" "$dmg_root/Install for Current User.command"
chmod 755 "$dmg_root/Install for Current User.command"
hdiutil create \
    -volname CRYSTALS \
    -srcfolder "$dmg_root" \
    -ov \
    -format UDZO \
    "$output_dir/CRYSTALS-${version}-macos-x86_64.dmg"