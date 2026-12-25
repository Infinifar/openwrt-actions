#!/usr/bin/env ruby
require 'open3'
require 'tmpdir'
require 'yaml'

root = File.expand_path('..', __dir__)
custom = File.join(root, 'app_config/etc/openclash/custom')
require File.join(custom, 'openclash_subscription_policy')

profiles = Dir[File.join(root, 'app_config/etc/openclash/config/*Rule*.yaml')]
raise 'expected three managed profiles' unless profiles.size == 3

Dir.mktmpdir('subscription-policy-') do |dir|
  profile = File.join(dir, 'profile.yaml')
  profiles.each do |source|
    contents = File.binread(source)
    File.binwrite(profile, contents)
    SubscriptionPolicy.apply(profile)
    raise 'shipped policy not idempotent' unless File.binread(profile) == contents

    original = YAML.safe_load_file(profile, aliases: true)
    original.fetch('listeners').delete(SubscriptionPolicy::LISTENER)
    original.fetch('proxy-groups').delete(SubscriptionPolicy::CHOICES)
    File.write(profile, YAML.dump(original))
    File.chmod(0o600, profile)
    SubscriptionPolicy.apply(profile)
    migrated = YAML.safe_load_file(profile, aliases: true)
    raise 'upgrade missing listener' unless migrated.fetch('listeners').delete(SubscriptionPolicy::LISTENER)
    raise 'upgrade missing selector' unless migrated.fetch('proxy-groups').delete(SubscriptionPolicy::CHOICES)
    raise 'upgrade changed existing config' unless migrated == original
    raise 'profile permissions changed' unless File.stat(profile).mode & 0o777 == 0o600
  end

  conflict = YAML.safe_load_file(profile, aliases: true)
  conflict['listeners'].last['listen'] = '0.0.0.0'
  before = YAML.dump(conflict)
  File.write(profile, before)
  begin
    SubscriptionPolicy.apply(profile)
    raise 'listener collision accepted'
  rescue RuntimeError => e
    raise unless e.message == 'conflicting subscription policy'
  end
  raise 'listener collision changed the profile' unless File.read(profile) == before

  unrelated = "proxy-groups: []\nrules: ['MATCH,DIRECT']\n"
  File.write(profile, unrelated)
  SubscriptionPolicy.apply(profile)
  raise 'unrelated profile modified' unless File.read(profile) == unrelated

  File.write(File.join(dir, 'curl'), "#!/bin/sh\nprintf 'curl %s\\n' \"\$*\"\n")
  File.chmod(0o700, File.join(dir, 'curl'))
  harness = <<~'SH'
    . "$1"
    pidof() { [ "$MODE" != cold ]; }
    LOG_INFO() { :; }
    ruby() {
      case "$4" in
        route)
          [ "$MODE" != error ] || return 1
          printf '%s\n' "$MODE"
          ;;
        direct)
          shift 4
          printf 'bootstrap %s\n' "$*"
          ;;
        *) return 1 ;;
      esac
    }
    DOWNLOAD_FILE_CURL() { curl "$1"; }
    subscription_download https://example.invalid/subscription
  SH
  expected = {
    'cold' => 'bootstrap https://example.invalid/subscription',
    'direct' => 'bootstrap https://example.invalid/subscription',
    'node' => "curl -q --noproxy  --proxy socks5h://127.0.0.1:17914 https://example.invalid/subscription",
    'error' => ''
  }
  expected.each do |mode, result|
    env = { 'MODE' => mode, 'PATH' => "#{dir}:#{ENV.fetch('PATH')}" }
    output, status = Open3.capture2(env, 'bash', '-c', harness, 'test',
                                   File.join(custom, 'openclash_subscription_download.sh'))
    raise "incorrect transport for #{mode}" unless output.chomp == result && status.success? == (mode != 'error')
  end
end

puts 'Subscription regression passed: profiles, upgrade, collision, and direct/node updater selection'
