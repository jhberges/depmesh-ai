#!/usr/bin/env bash
# Render the winget manifest for one release of depmesh-ai.
#
#   scripts/winget-manifest.sh <tag> <checksums.txt> <out-dir>
#
#   curl -fsSLO https://github.com/jhberges/depmesh-ai/releases/download/v0.2.3/checksums.txt
#   scripts/winget-manifest.sh v0.2.3 checksums.txt build/winget
#
# Writes the three files microsoft/winget-pkgs expects for
# manifests/j/jhberges/depmesh-ai/<version>/. The hashes come from the
# release's own checksums.txt rather than from re-downloading the zips, so the
# manifest pins exactly what the release job published. An architecture whose
# zip is absent from checksums.txt is left out (releases before v0.2.3 have no
# windows/arm64 build).
#
# Validate on Windows before submitting a hand-made one:
#   winget validate <out-dir>
#   winget settings --enable LocalManifestFiles
#   winget install --manifest <out-dir>
#
# This is bash + sed and nothing else: no komac, no wingetcreate, no
# marketplace action. Same reasoning as the rest of the release path.
set -euo pipefail

[ $# -eq 3 ] || { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

tag="$1"
sums="$2"
out="$3"

[[ "$tag" == v* ]] || tag="v$tag"
version="${tag#v}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]] ||
	{ echo "not a release version: $tag" >&2; exit 2; }
[ -f "$sums" ] || { echo "no such file: $sums" >&2; exit 2; }

id="jhberges.depmesh-ai"
repo="https://github.com/jhberges/depmesh-ai"
# winget-pkgs refuses manifests below its current floor; match what new
# packages there use.
schema="1.28.0"
# Required by winget policy 1.5.1 because the tool can send telemetry. The page
# lives in depmesh-front; keep this URL stable.
privacy="https://depmesh.com/privacy.html"
date="${RELEASE_DATE:-$(date -u +%Y-%m-%d)}"

# checksums.txt comes from `sha256sum ./*`, so names carry a ./ prefix.
sha_of() {
	awk -v f="$1" '{ n = $2; sub(/^\.\//, "", n) } n == f { print toupper($1); exit }' "$sums"
}

installers=""
for pair in x64:amd64 arm64:arm64; do
	winarch="${pair%%:*}"
	goarch="${pair#*:}"
	zip="depmesh_${tag}_windows_${goarch}.zip"
	sha="$(sha_of "$zip")"
	[ -n "$sha" ] || { echo "note: $zip not in $sums — no $winarch installer" >&2; continue; }
	installers="${installers}- Architecture: ${winarch}
  InstallerUrl: ${repo}/releases/download/${tag}/${zip}
  InstallerSha256: ${sha}
"
done
[ -n "$installers" ] || { echo "no windows zips in $sums" >&2; exit 1; }

mkdir -p "$out"

cat >"$out/${id}.yaml" <<EOF
# yaml-language-server: \$schema=https://aka.ms/winget-manifest.version.${schema}.schema.json
PackageIdentifier: ${id}
PackageVersion: ${version}
DefaultLocale: en-US
ManifestType: version
ManifestVersion: ${schema}
EOF

cat >"$out/${id}.installer.yaml" <<EOF
# yaml-language-server: \$schema=https://aka.ms/winget-manifest.installer.${schema}.schema.json
PackageIdentifier: ${id}
PackageVersion: ${version}
InstallerType: zip
NestedInstallerType: portable
NestedInstallerFiles:
- RelativeFilePath: depmesh-ai.exe
  PortableCommandAlias: depmesh-ai
Commands:
- depmesh-ai
ReleaseDate: ${date}
Installers:
${installers}ManifestType: installer
ManifestVersion: ${schema}
EOF

cat >"$out/${id}.locale.en-US.yaml" <<EOF
# yaml-language-server: \$schema=https://aka.ms/winget-manifest.defaultLocale.${schema}.schema.json
PackageIdentifier: ${id}
PackageVersion: ${version}
PackageLocale: en-US
Publisher: jhberges
PublisherUrl: https://github.com/jhberges
PublisherSupportUrl: ${repo}/issues
PrivacyUrl: ${privacy}
PackageName: depmesh-ai
PackageUrl: ${repo}
License: Apache-2.0
LicenseUrl: ${repo}/blob/main/LICENSE
ShortDescription: Vet an open-source dependency before you (or your coding agent) adopt it.
Description: |-
  depmesh-ai checks that a package really exists on its registry (the guard against
  AI-hallucinated, slopsquattable names) and scores its health: release cadence,
  staleness, deprecation, maintainer bus-factor, license and known advisories. It
  returns an ADOPT / CAUTION / REJECT verdict with reasons, from the command line,
  as an MCP server for coding agents, or as a self-hosted HTTP API.

  The winget package installs the binary only. To register the MCP server with
  your coding CLIs and IDEs, see the README.
Moniker: depmesh-ai
Tags:
- dependencies
- mcp
- security
- slopsquatting
- supply-chain
ReleaseNotesUrl: ${repo}/releases/tag/${tag}
Documentations:
- DocumentLabel: README
  DocumentUrl: ${repo}#readme
ManifestType: defaultLocale
ManifestVersion: ${schema}
EOF

echo "wrote $out/ for ${id} ${version}"
