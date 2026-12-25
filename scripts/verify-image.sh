#!/usr/bin/env bash
# usage: verify-image.sh <bin-dir> <board-name> <packages.txt> <max-image-mib>
set -euo pipefail

out="$1"
board="$2"
packages="$3"
max_mib="$4"
failed=0
list_name="$(basename "$packages")"

fail() {
  echo "::error::$1"
  failed=1
}

shopt -s nullglob
images=("$out"/*-squashfs-sysupgrade.itb)
manifests=("$out"/*.manifest)
[ "${#images[@]}" = 1 ] || { echo "::error::expected one sysupgrade.itb in $out, found ${#images[@]}"; exit 1; }
[ "${#manifests[@]}" = 1 ] || { echo "::error::expected one .manifest in $out, found ${#manifests[@]}"; exit 1; }
image="${images[0]}"
manifest="${manifests[0]}"

# sysupgrade -T on the router checks supported_devices from the metadata appended to the image.
metadata="$(tail -c 65536 "$image" | grep -aoE '\{ *"metadata_version".*' | head -n 1 || true)"
if [ -z "$metadata" ]; then
  fail "no sysupgrade metadata found at the end of $(basename "$image")"
elif ! jq -e --arg b "$board" '.supported_devices | index($b)' <<<"$metadata" >/dev/null; then
  fail "image supports $(jq -c .supported_devices <<<"$metadata"), not $board; sysupgrade would need -F"
else
  echo "board: $board is in supported_devices"
fi

installed="$(awk '{print $1}' "$manifest" | sort -u)"
has() { grep -qxF "$1" <<<"$installed"; }

while read -r line; do
  pkg="${line%%#*}"
  pkg="${pkg//[[:space:]]/}"
  [ -n "$pkg" ] || continue
  if [ "${pkg:0:1}" = "-" ]; then
    has "${pkg:1}" && fail "${pkg:1} should have been removed but is in the image"
  else
    has "$pkg" || fail "$pkg from $list_name is missing from the image"
  fi
done <"$packages"

for dep in sonikki travelmate kmod-tun; do
  has "$dep" || fail "$dep (pulled in by the packages above) is missing from the image"
done

for replaced in nikki luci-app-nikki mihomo-alpha mihomo-meta; do
  has "$replaced" && fail "$replaced is in the image although sonikki replaces it"
done

size=$(stat -c %s "$image")
size_mib=$(( (size + 1048575) / 1048576 ))
echo "image: $(basename "$image"), ${size_mib} MiB (limit ${max_mib} MiB)"
[ "$size_mib" -le "$max_mib" ] || fail "image is ${size_mib} MiB, over the ${max_mib} MiB that leaves room for the overlay"

[ "$failed" = 0 ] && echo "all image checks passed"
exit "$failed"
