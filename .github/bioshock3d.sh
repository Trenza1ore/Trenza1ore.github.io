#!/usr/bin/env bash
set -euo pipefail

repo=BioShock3D/Bioshock-3D-in-Browser
api="https://api.github.com/repos/$repo/releases"
release=$(curl -fsSL --retry 3 "$api/latest")
latest=$(jq -er '.id' <<< "$release")
version=${VERSION:-}

# Keep a manual selection until GitHub reports a new stable release.
case ${GITHUB_EVENT_NAME:-} in
  schedule|push)
    state=$(curl -sSL --retry 2 -w "\n%{http_code}" https://hugohuang.com/bioshock3d/selection.txt)
    case "${state##*$'\n'}" in
      200) state=${state%%$'\n'*} ;;
      404) state="" ;;
      *) echo "Could not check deployed selection" >&2; exit 1 ;;
    esac
    if [[ "$state" == "$latest "* ]]; then
      version=${state#* }
      if [[ -n "$version" && "$GITHUB_EVENT_NAME" == schedule ]]; then
        echo "Keeping selected release $version"
        exit 0
      fi
    fi
    ;;
esac

if [[ -n "$version" ]]; then
  version="v${version#v}"
  [[ "$version" =~ ^v[0-9]+(\.[0-9]+)*([-+][0-9A-Za-z.-]+)?$ ]] || exit 1
  release=$(curl -fsSL --retry 3 "$api/tags/$version")
else
  jq -e 'any(.assets[]; .state == "uploaded" and .name == "SHA256SUMS")' <<< "$release" >/dev/null
fi
asset=$(jq -ce '
  [.assets[] | select(.state == "uploaded")] |
  map(select(.name | endswith(".html"))) |
  select(length == 1) | .[0]
' <<< "$release") || { echo "Incomplete release or ambiguous HTML asset" >&2; exit 1; }

digest=$(jq -r .digest <<< "$asset")
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]
if [[ ${GITHUB_EVENT_NAME:-} == schedule ]]; then
  current=$(curl -fsSL --retry 2 https://hugohuang.com/bioshock3d/digest.txt || true)
  if [[ "$current" == "$digest" ]]; then
    echo "Already deployed"
    exit 0
  fi
fi

url=$(jq -r .browser_download_url <<< "$asset")
[[ "$url" == "https://github.com/$repo/releases/download/"* ]]
mkdir -p public/bioshock3d
cd public/bioshock3d
curl -fsSL --retry 3 "$url" -o index.html
echo "${digest#sha256:}  index.html" | sha256sum --check
echo "$digest" > digest.txt
echo "$latest $version" > selection.txt
if [[ -n ${GITHUB_OUTPUT:-} ]]; then
  echo "ready=true" >> "$GITHUB_OUTPUT"
fi
