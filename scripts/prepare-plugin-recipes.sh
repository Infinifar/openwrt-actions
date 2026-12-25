#!/usr/bin/env bash
set -euo pipefail

tree=${1:?Usage: prepare-plugin-recipes.sh OPENWRT_TREE}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Use the OpenWrt 5.9.4-r3 recipe before the snmpd package was split into
# SSL/non-SSL variants. LEDE LuCI depends on the existing snmpd package name.
snmp_revision=aa2079e6b6fb296da8424437fe360325cc73f156
git init -q "$work/openwrt-packages"
git -C "$work/openwrt-packages" fetch -q --depth=1 \
    https://github.com/openwrt/packages.git "$snmp_revision"
test "$(git -C "$work/openwrt-packages" rev-parse FETCH_HEAD)" = "$snmp_revision"
git -C "$work/openwrt-packages" archive FETCH_HEAD net/net-snmp | tar -x -C "$work"
grep -Fxq 'PKG_VERSION:=5.9.4' "$work/net/net-snmp/Makefile"
grep -Fxq 'PKG_RELEASE:=3' "$work/net/net-snmp/Makefile"
grep -Fxq 'define Package/snmpd' "$work/net/net-snmp/Makefile"

# Keep LEDE's init/UCI integration and move its source tarball to 1.0-25.2.
# Work on a copy so a cached feed checkout stays clean for the next refresh.
cp -a "$tree/feeds/packages/net/udpxy" "$work/udpxy"
recipe="$work/udpxy/Makefile"
old_version='1.0-25.1'
new_version='1.0-25.2'
old_hash='a1a16e60895c6b2fd151321db47f5d5373843116f1b98ed9749e6c25a6c44497'
new_hash='78abbd1fd7d447814e631cc7722c984db737768505dd009337401275294af536'
grep -Fxq 'PKG_SOURCE_URL:=https://codeload.github.com/pcherenkov/udpxy/tar.gz/$(PKG_VERSION)?' "$recipe"
if grep -Fxq "PKG_VERSION:=$old_version" "$recipe"; then
    grep -Fxq "PKG_HASH:=$old_hash" "$recipe"
    sed -i -e "s/^PKG_VERSION:=.*$/PKG_VERSION:=$new_version/" \
        -e "s/^PKG_HASH:=.*$/PKG_HASH:=$new_hash/" "$recipe"
fi
grep -Fxq "PKG_VERSION:=$new_version" "$recipe"
grep -Fxq "PKG_HASH:=$new_hash" "$recipe"

for package in net-snmp udpxy; do
    feed_link="$tree/package/feeds/packages/$package"
    if [[ -L $feed_link ]]; then
        rm -- "$feed_link"
    fi
done
rm -rf -- "$tree/package/net-snmp" "$tree/package/udpxy"
mv "$work/net/net-snmp" "$tree/package/net-snmp"
mv "$work/udpxy" "$tree/package/udpxy"
echo "Prepared Net-SNMP 5.9.4-r3 and udpxy $new_version recipes."
