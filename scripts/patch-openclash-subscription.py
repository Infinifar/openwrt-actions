#!/usr/bin/env python3
"""Connect the local subscription selector to the fresh OpenClash updater."""

import argparse
from pathlib import Path


DOWNLOAD = """config_download()
{
"""
MANAGED_DOWNLOAD = r'''firmware_subscription_managed()
{
   [ "$name" = "Subscribe" ] || return 1
   case "$CONFIG_PATH" in
      /etc/openclash/config/APP_Rule_Auto.yaml|/etc/openclash/config/APP_Rule_Manual.yaml|/etc/openclash/config/Only_CN_Rule_Auto.yaml) return 0 ;;
      *) return 1 ;;
   esac
}

firmware_subscription_refresh()
{
   if firmware_subscription_managed && pidof clash >/dev/null 2>&1; then
      if ! ruby -E UTF-8 /etc/openclash/custom/openclash_subscription_policy.rb refresh "/etc/openclash/${CONFIG_PATH##*/}"; then
         LOG_ERROR "Subscribe was saved; refreshing the running provider failed."
         exit_code=1
      fi
   fi
}

config_download()
{
if firmware_subscription_managed; then
   LOG_TIP "Config File【$name】Downloading User-Agent【$sub_ua】..."
   if [ -n "$subscribe_url_param" ] && [ -n "$c_address" ]; then
      DOWNLOAD_URL="${c_address}${subscribe_url_param}"
   fi
   DOWNLOAD_URL="${DOWNLOAD_URL:-$subscribe_url}"
   (
      . /etc/openclash/custom/openclash_subscription_download.sh || exit 1
      subscription_download "$DOWNLOAD_URL" "$CFG_FILE" "$CONFIG_FILE" "$sub_ua" "$SECRET_KEY" "$sub_headers"
   )
   DOWNLOAD_RESULT=$?
   return
fi
'''
FALLBACK = """config_download_direct()
{
"""
MANAGED_FALLBACK = FALLBACK + """   if firmware_subscription_managed; then
      config_error
      return
   fi
"""
LEGACY_LOGS = {
    'LOG_ERROR "Config File【$name】Subscribed Failed, Trying to Download Without Agent..."': 2,
    'LOG_OUT "Config File Format Validation Failed, Trying To Download Without Agent..."': 1,
    'LOG_ERROR "Updated Config【$name】Has No Proxy Field, Trying To Download Without Agent..."': 1,
}
REFRESH = '''   if [ -z "$CONFIG_PATH" ]; then
      uci -q set openclash.config.config_path="$CONFIG_FILE"'''
UNCHANGED = '''         LOG_OUT "Config File【$name】No Change, Do Nothing!"
         rm -rf "$CFG_FILE"
         return'''
NOT_MODIFIED = '''   elif [ "$DOWNLOAD_RESULT" -eq 2 ]; then
      LOG_OUT "Config File【$name】No Change, Do Nothing!"
   else'''


def replace(source: str, anchor: str, replacement: str, count: int = 1) -> str:
    if source.count(anchor) != count:
        raise ValueError(f"OpenClash subscription updater contract changed: {anchor.splitlines()[0]}")
    return source.replace(anchor, replacement)


def patch(path: Path) -> None:
    source = path.read_text()
    if "firmware_subscription_managed" in source:
        raise ValueError("OpenClash subscription updater was already patched")
    source = replace(source, DOWNLOAD, MANAGED_DOWNLOAD)
    source = replace(source, FALLBACK, MANAGED_FALLBACK)
    for log, count in LEGACY_LOGS.items():
        source = replace(source, log, f"firmware_subscription_managed || {log}", count)
    source = replace(source, REFRESH, "   firmware_subscription_refresh\n" + REFRESH)
    source = replace(source, UNCHANGED, UNCHANGED.replace("         return", "         firmware_subscription_refresh\n         return"))
    source = replace(source, NOT_MODIFIED, NOT_MODIFIED.replace("   else", "      firmware_subscription_refresh\n   else"))
    path.write_text(source)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("updater", type=Path)
    patch(parser.parse_args().updater)
