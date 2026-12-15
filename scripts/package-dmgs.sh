#!/bin/sh
set -eu

app=$1
output_dir=$2
version=$3
identity=$4
workspace=$(mktemp -d "${TMPDIR:-/tmp}/finderjump-dmg.XXXXXX")
trap 'rm -rf "$workspace"' EXIT
mkdir -p "$output_dir"

package() {
    architecture=$1
    chip_name=$2
    staging="$workspace/$chip_name"
    copy="$staging/FinderJump.app"
    executable="$copy/Contents/MacOS/FinderJump"
    dmg="$output_dir/FinderJump-$version-$chip_name.dmg"

    mkdir -p "$staging"
    ditto "$app" "$copy"
    lipo "$executable" -thin "$architecture" -output "$workspace/FinderJump"
    cp "$workspace/FinderJump" "$executable"
    test "$(lipo -archs "$executable")" = "$architecture"
    codesign --force --sign "$identity" --identifier com.trakw.finderjump "$copy"
    codesign --verify --strict "$copy"

    ln -s /Applications "$staging/Applications"
    hdiutil create -volname "FinderJump $version ($chip_name)" -srcfolder "$staging" \
        -ov -format UDZO -quiet "$dmg"
    hdiutil verify -quiet "$dmg"
}

package arm64 Apple-Silicon
package x86_64 Intel

(
    cd "$output_dir"
    shasum -a 256 "FinderJump-$version-Apple-Silicon.dmg" "FinderJump-$version-Intel.dmg" \
        > "FinderJump-$version-SHA256SUMS.txt"
)
