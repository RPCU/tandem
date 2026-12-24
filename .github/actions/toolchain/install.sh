#!/usr/bin/env bash
# install.sh FOLDER: PACKAGES from the .deb files in FOLDER, else downloaded
# into it (TRY_SECONDS for each try). See action.yml.
set -uo pipefail

debs=$1
read -ra packages <<<"${PACKAGES:?}"
mirrors=/etc/apt/apt-mirrors.txt # the runner's list, its nearest first
others=("https://archive.ubuntu.com/ubuntu/" "https://mirrors.edge.kernel.org/ubuntu/")
# Ubuntu's own list alone: nothing here comes from the image's other ones.
sources=()
[ -f /etc/apt/sources.list.d/ubuntu.sources ] &&
  sources=(-o Dir::Etc::sourcelist=sources.list.d/ubuntu.sources -o Dir::Etc::sourceparts=-)

# (dpkg: apt asks a mirror even for a file at hand.)
from_folder() {
  compgen -G "$debs/*.deb" >/dev/null &&
    sudo DEBIAN_FRONTEND=noninteractive timeout -k 10 300 dpkg -i "$debs"/*.deb
}

download() { # SECONDS, for the lists and the packages together
  local until=$((SECONDS + $1))
  mkdir -p "$debs/partial"
  apt "$1" update -q &&
    apt $((until - SECONDS)) -o Dir::Cache::archives="$debs" install -y -q --no-install-recommends \
      --download-only "${packages[@]}"
}

apt() { # SECONDS ARGS...
  local limit=$1
  shift
  [ "$limit" -gt 0 ] && sudo timeout -k 5 "$limit" apt-get "${sources[@]}" -o Acquire::http::Timeout=15 \
    -o Acquire::https::Timeout=15 -o Acquire::Retries=0 "$@"
}

# On the image already: no package is asked for, nothing is kept.
installed() {
  local package
  for package in "${packages[@]}"; do
    [ "$(dpkg-query -W -f '${Status}' "$package" 2>/dev/null)" = "install ok installed" ] || return 1
  done
}

if installed; then
  echo "toolchain: ${packages[*]}, on the runner already"
  exit 0
fi
if from_folder; then
  echo "toolchain: ${packages[*]}, from the cache"
  exit 0
fi

for try in 0 1 2; do
  if [ "$try" != 0 ]; then
    mirror=${others[try - 1]}
    echo "::warning::toolchain: download $try did not end in time or failed; the next from $mirror"
    [ -f "$mirrors" ] && echo "$mirror" | sudo tee "$mirrors" >/dev/null
  fi
  if download "$TRY_SECONDS"; then
    sudo rm -rf "$debs/partial" "$debs/lock"
    sudo chown -R "$(id -u)" "$debs"
    if from_folder; then
      echo "downloaded=true" >>"$GITHUB_OUTPUT"
      echo "toolchain: ${packages[*]}, downloaded"
      exit 0
    fi
    break
  fi
done
echo "::error title=DOWNLOAD FAILED, no fault of the code::Ubuntu's packages (${packages[*]}) could not be fetched or installed from any mirror. Nothing was built: run the job again."
exit 1
