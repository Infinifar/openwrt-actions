#!/usr/bin/env python3
"""Sync the local provider after successful OpenClash subscription downloads."""
import argparse
from pathlib import Path

ANCHOR = 'config_foreach sub_info_get "config_subscribe" "$1"\ndec_job_counter_and_restart "$restart"'
HOOK = '''config_foreach sub_info_get "config_subscribe" "$1"
# firmware: sync the downloaded Subscribe profile into its local node provider
if [ "$exit_code" -eq 0 ] && ! ruby -E UTF-8 /etc/openclash/custom/openclash_subscription_sync.rb "$CONFIG_PATH" "$1" >> "$LOG_FILE" 2>&1; then
   LOG_ERROR "Local subscription provider sync failed; inspect the downloaded profile."
   exit_code=1
fi
dec_job_counter_and_restart "$restart"'''


def patch(path):
    source = path.read_text()
    if source.count(ANCHOR) != 1 or 'firmware: sync the downloaded Subscribe profile' in source:
        raise ValueError('OpenClash subscription callback contract changed or was already patched')
    path.write_text(source.replace(ANCHOR, HOOK, 1))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('script', type=Path)
    patch(parser.parse_args().script)
