#!/bin/bash
set -e -o pipefail

if [ "$#" -ne 3 ]; then
	printf 'Usage: %s CHROMIUM.deb CHROMIUM-COMMON.deb OUTPUT-DIRECTORY\n' "${0##*/}" >&2
	exit 2
fi

browser=$(realpath -e -- "$1")
common=$(realpath -e -- "$2")
output=$(realpath -ms -- "$3")
version=$(dpkg-deb -f "$browser" Version)
arch=$(dpkg-deb -f "$browser" Architecture)

if [[ $(dpkg-deb -f "$browser" Package) != chromium ||
	$(dpkg-deb -f "$common" Package) != chromium-common ||
	-z $version || -z $arch ||
	$(dpkg-deb -f "$common" Version) != "$version" ||
	$(dpkg-deb -f "$common" Architecture) != "$arch" ]]; then
	printf 'Expected chromium and chromium-common packages with the same version and architecture.\n' >&2
	exit 1
fi

if [[ -e $output || -L $output ]]; then
	printf 'Output directory already exists: %s\n' "$output" >&2
	exit 1
fi

export LC_ALL=C
part_bytes=48000000
mkdir -p -- "$(dirname -- "$output")"
stage=$(mktemp -d -- "$output.tmp.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT

for deb in "$common" "$browser"; do
	package=$(dpkg-deb -f "$deb" Package)
	name="${package}_${version#*:}_${arch}.deb"
	hash=$(sha256sum < "$deb")
	digest=${hash%% *}
	printf '%s  %s\n' "$digest" "$name" >> "$stage/SHA256SUMS.split"

	# Fenix uses the numbered browser parts to detect packages to assemble.
	if [[ $package == chromium || $(stat -c %s -- "$deb") -gt $part_bytes ]]; then
		split -b "$part_bytes" -d -a 2 -- "$deb" "$stage/$name.part"
		cat -- "$stage/$name".part[0-9][0-9] | sha256sum --status --check <(printf '%s  -\n' "$digest")
	else
		install -m 644 -- "$deb" "$stage/$name"
		printf '%s  %s\n' "$digest" "$stage/$name" | sha256sum --status --check
	fi
done

chmod 755 -- "$stage"
mv -Tn -- "$stage" "$output"
if [ -d "$stage" ]; then
	printf 'Output directory already exists: %s\n' "$output" >&2
	exit 1
fi
printf 'Prepared %s %s packages in %s\n' "$version" "$arch" "$output"
