#!/bin/sh
set -eu

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
WORK="$PWD"

echo "=== Installing build dependencies ==="
brew install make libarchive ldid gnu-sed findutils coreutils || true
export PATH="$(brew --prefix make)/libexec/gnubin:$(brew --prefix gnu-sed)/libexec/gnubin:$PATH"

if ! command -v trustcache >/dev/null 2>&1; then
  echo "=== Building trustcache ==="
  rm -rf "$WORK/trustcache-src"
  git clone https://github.com/CRKatri/trustcache "$WORK/trustcache-src"
  cd "$WORK/trustcache-src"
  export CFLAGS="${CFLAGS:-} -I$(brew --prefix openssl)/include -arch arm64"
  export LDFLAGS="${LDFLAGS:-} -L$(brew --prefix openssl)/lib -arch arm64"
  gmake -j"$(sysctl -n hw.logicalcpu)" OPENSSL=1
  sudo cp trustcache /usr/local/bin/trustcache
  cd "$WORK"
fi

echo "=== Cloning Dopamine and applying patch ==="
rm -rf "$WORK/Dopamine-src"
git clone https://github.com/opa334/Dopamine.git "$WORK/Dopamine-src"
cd "$WORK/Dopamine-src"
git checkout 85bbf5362027148520763b7e405b79a1bc48183a
git submodule update --init --recursive
git apply --binary "$WORK/dopamine-ios27.patch"

echo "=== Installing Theos ==="
export BASEDIR="$(pwd)"
export THEOS="${BASEDIR}/theos"
mkdir -p "$THEOS"
curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos -o install-theos.sh
gsed -E "/^\s*get_theos\s*$/,+1 s/^(\s*)(get_sdks)\s*$/\1mkdir -p \${THEOS}\/sdks\n\1touch \${THEOS}\/sdks\/sdk\n\1\2/g" -i install-theos.sh
bash install-theos.sh
curl -L https://github.com/theos/sdks/releases/latest/download/iPhoneOS16.5.sdk.tar.xz --output "$THEOS/sdks/iPhoneOS16.5.sdk.tar.xz"
gunzip "$THEOS/sdks/iPhoneOS16.5.sdk.tar.xz"
tar -xf "$THEOS/sdks/iPhoneOS16.5.sdk.tar" -C "$THEOS/sdks"
rm "$THEOS/sdks/iPhoneOS16.5.sdk.tar"

echo "=== Downloading bootstraps ==="
(
  cd Application/Dopamine/Resources
  sh ./download_bootstraps.sh
)

echo "=== Building Dopamine ==="
gmake -j"$(sysctl -n hw.logicalcpu)" NIGHTLY=1

echo "=== Publishing artifacts ==="
ls -lh Application/Dopamine.ipa
cp Application/Dopamine.ipa "$WORK/LiveContainer.ipa"
cp Application/Dopamine.ipa "$WORK/LiveContainer+SideStore.ipa"
