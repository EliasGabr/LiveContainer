#!/bin/sh
set -eu

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
WORK="$PWD"

echo "=== Installing build dependencies ==="
brew install make libarchive dpkg gnu-sed findutils coreutils

# Homebrew's macOS dpkg bottle has no zstd support, while Dopamine's package
# Makefiles ask dpkg-deb for -Zzstd. xz is supported by both dpkg and the
# on-device extractors, so translate the flag in a tiny PATH wrapper.
CI_BIN="$WORK/ci-bin"
mkdir -p "$CI_BIN"
REAL_DPKG_DEB="$(brew --prefix dpkg)/bin/dpkg-deb"
cat > "$CI_BIN/dpkg-deb" <<EOF
#!/bin/bash
args=()
for arg in "\$@"; do
  if [ "\$arg" = "-Zzstd" ]; then arg="-Zxz"; fi
  args+=("\$arg")
done
exec "$REAL_DPKG_DEB" "\${args[@]}"
EOF
chmod +x "$CI_BIN/dpkg-deb"

export PATH="$CI_BIN:$(brew --prefix make)/libexec/gnubin:$(brew --prefix gnu-sed)/libexec/gnubin:$(brew --prefix coreutils)/libexec/gnubin:$(brew --prefix findutils)/libexec/gnubin:$PATH"

if ! command -v trustcache >/dev/null 2>&1; then
  echo "=== Building trustcache ==="
  rm -rf "$WORK/trustcache-src"
  git clone https://github.com/CRKatri/trustcache "$WORK/trustcache-src"
  cd "$WORK/trustcache-src"
  CFLAGS="${CFLAGS:-} -I$(brew --prefix openssl)/include" \
  LDFLAGS="${LDFLAGS:-} -L$(brew --prefix openssl)/lib" \
  gmake -j"$(sysctl -n hw.logicalcpu)" OPENSSL=1
  sudo cp trustcache /usr/local/bin/trustcache
  sudo cp trustcache /opt/homebrew/bin/trustcache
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

echo "=== Installing Procursus ldid ==="
brew uninstall --ignore-dependencies ldid >/dev/null 2>&1 || true
brew install ldid-procursus
hash -r 2>/dev/null || true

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
