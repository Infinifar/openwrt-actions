#!/usr/bin/env bash
set -euo pipefail

mode=${1:?Usage: validate-no-zerotier.sh config CONFIG | manifests TARGETS_DIR}
shift
package='(zerotier([_-][^=[:space:]]+)?|luci-app-zerotier|luci-i18n-zerotier-[^=[:space:]]+)'

case "$mode" in
    config)
        config=${1:?Missing OpenWrt config}
        test -s "$config"
        if grep -Eq "^CONFIG_PACKAGE_${package}=[ym]$" "$config"; then
            echo "ZeroTier package selected in $config" >&2
            exit 1
        fi
        ;;
    manifests)
        targets=${1:?Missing OpenWrt targets directory}
        shopt -s nullglob
        manifests=("$targets"/*/*/*.manifest)
        found=0
        for manifest in "${manifests[@]}"; do
            [[ ${manifest##*/} != Packages.manifest ]] || continue
            test -s "$manifest"
            found=1
            if grep -Eq "^${package} - " "$manifest"; then
                echo "ZeroTier package included in $manifest" >&2
                exit 1
            fi
        done
        if (( found == 0 )); then
            echo "No firmware manifests under $targets" >&2
            exit 1
        fi
        ;;
    *)
        echo "Unknown ZeroTier validation mode: $mode" >&2
        exit 2
        ;;
esac
