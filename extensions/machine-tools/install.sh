#!/usr/bin/env bash
set -euo pipefail

dir="$(cd "$(dirname "$0")" && pwd)"
version="$(jq -er '.version' "$dir/package.json")"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/machine-tools-vsix.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT

mkdir -p "$scratch/extension"
cp "$dir/package.json" "$dir/extension.js" "$dir/buffer-status.js" "$dir/README.md" "$scratch/extension/"
cat > "$scratch/[Content_Types].xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="vsixmanifest" ContentType="text/xml"/>
  <Default Extension="json" ContentType="application/json"/>
  <Default Extension="js" ContentType="application/javascript"/>
  <Default Extension="md" ContentType="text/markdown"/>
</Types>
XML
cat > "$scratch/extension.vsixmanifest" <<XML
<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
  <Metadata>
    <Identity Id="machine-tools" Publisher="machine-local" Version="$version" Language="en-US"/>
    <DisplayName>Machine Tools</DisplayName>
    <Description>Local machine editor commands.</Description>
  </Metadata>
  <Installation><InstallationTarget Id="Microsoft.VisualStudio.Code"/></Installation>
  <Dependencies/>
  <Assets><Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/></Assets>
</PackageManifest>
XML
archive="$scratch/machine-tools.vsix"
(cd "$scratch" && /usr/bin/zip -qr "$archive" '[Content_Types].xml' extension.vsixmanifest extension)

if [[ "${1:-}" == "--package-only" ]]; then
  cp "$archive" "${2:?Specify an output VSIX path}"
  exit 0
fi

install_for() {
  local cli="$1" argv="$2"
  "$cli" --install-extension "$archive"
  bun "$dir/runtime-args.js" "$argv"
}
install_for "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" "$HOME/.vscode/argv.json"
install_for "/Applications/Cursor.app/Contents/Resources/app/bin/cursor" "$HOME/.cursor/argv.json"
