#!/usr/bin/env python3
"""Keep the owned Subscribe provider on OpenClash's downloaded config path."""
from pathlib import Path


ANCHOR = '''      else
         LOG_OUT "Step 3: Quick Start Mode, Skip Modify The Config File..."
      fi

      LOG_OUT "Step 4: Start Running The Clash Core..."'''
REPLACEMENT = '''      else
         LOG_OUT "Step 3: Quick Start Mode, Skip Modify The Config File..."
      fi

      # firmware: preserve direct Subscribe provider path after OpenClash normalization
      provider_path_file="$CONFIG_FILE"
      if ! $QUICK_START; then
         provider_path_file="$TMP_CONFIG_FILE"
      fi
      ruby -ryaml -rYAML -I "/usr/share/openclash" -E UTF-8 -e "
         begin
            value = YAML.load_file('$provider_path_file')
            providers = value.is_a?(Hash) && value['proxy-providers']
            provider = providers.is_a?(Hash) && providers['Subscribe']
            if provider.is_a?(Hash) && provider['path'].to_s == './proxy_provider/Subscribe.yaml'
               provider['path'] = './config/Subscribe.yaml'
               YAML.dump(value, '$provider_path_file')
            end
         rescue Exception => e
            YAML.LOG_ERROR('Preserve Subscribe provider path failed,【%s】' % [e.message])
         end
      " >> $LOG_FILE 2>&1

      if ! ruby -E UTF-8 /etc/openclash/custom/openclash_subscription_policy.rb apply "$provider_path_file" >> "$LOG_FILE" 2>&1; then
         LOG_OUT "Error: Failed to apply the subscription download policy."
         return 1
      fi

      LOG_OUT "Step 4: Start Running The Clash Core..."'''


def patch(path: Path) -> None:
    source = path.read_text()
    if source.count(ANCHOR) != 1 or "firmware: preserve direct Subscribe provider path" in source:
        raise ValueError("OpenClash provider-path contract changed or was already patched")
    if 'procd_set_param group "nogroup"' not in source or "skgid == 65534 counter return" not in source:
        raise ValueError("OpenClash subscription direct-output exemption changed")
    path.write_text(source.replace(ANCHOR, REPLACEMENT, 1))


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script", type=Path)
    patch(parser.parse_args().script)
