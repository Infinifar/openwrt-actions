#!/usr/bin/env ruby
require 'open3'
require 'stringio'
require 'tmpdir'
require 'yaml'

root = File.expand_path('..', __dir__)
custom = File.join(root, 'app_config/etc/openclash/custom')
require File.join(custom, 'openclash_subscription_policy')

profiles = %w[APP_Rule_Auto.yaml APP_Rule_Manual.yaml Only_CN_Rule_Auto.yaml].map do |name|
  File.join(root, 'app_config/etc/openclash/config', name)
end

def expect_conflict(profile, config, label, message = 'conflicting subscription policy')
  before = YAML.dump(config)
  File.binwrite(profile, before)
  begin
    SubscriptionPolicy.apply(profile)
    raise "#{label} accepted"
  rescue RuntimeError => e
    raise unless e.message == message
  end
  raise "#{label} changed the profile" unless File.binread(profile) == before
end

Dir.mktmpdir('subscription-policy-') do |dir|
  profile = File.join(dir, 'profile.yaml')
  profiles.each do |source|
    contents = File.binread(source)
    File.binwrite(profile, contents)
    SubscriptionPolicy.apply(profile)
    raise 'shipped policy not idempotent' unless File.binread(profile) == contents

    original = YAML.safe_load_file(profile, aliases: true)
    raise 'shipped listener missing' unless original.fetch('listeners').delete(SubscriptionPolicy::LISTENER)
    raise 'shipped selector missing' unless original.fetch('proxy-groups').delete(SubscriptionPolicy::CHOICES)
    raise 'shipped legacy selector' if original.fetch('proxy-groups').any? { |group| group['name'] == 'Subscription' }
    File.write(profile, YAML.dump(original))
    File.chmod(0o600, profile)
    SubscriptionPolicy.apply(profile)
    migrated = YAML.safe_load_file(profile, aliases: true)
    raise 'upgrade missing listener' unless migrated.fetch('listeners').delete(SubscriptionPolicy::LISTENER)
    raise 'upgrade missing selector' unless migrated.fetch('proxy-groups').delete(SubscriptionPolicy::CHOICES)
    raise 'upgrade changed existing config' unless migrated == original
    raise 'profile permissions changed' unless File.stat(profile).mode & 0o777 == 0o600
  end

  group = { 'name' => 'Sub', 'type' => 'select', 'proxies' => %w[DIRECT Proxy],
            'default-selected' => 'DIRECT', 'include-all' => true }
  listener = { 'name' => 'subscription-download', 'type' => 'socks', 'listen' => '127.0.0.1',
               'port' => 17_914, 'udp' => false, 'users' => [], 'proxy' => 'Sub' }
  old_group = group.merge('name' => 'Subscription')
  old_listener = listener.merge('proxy' => 'Subscription')
  proxy = { 'name' => 'Proxy', 'type' => 'select', 'proxies' => ['DIRECT'] }
  other_group = proxy.merge('name' => 'Subscription Backup')
  other_listener = listener.merge('name' => 'other-test-listener', 'port' => 17_915, 'proxy' => 'Subscription Backup')
  legacy = {
    'proxy-groups' => [proxy, old_group, other_group],
    'listeners' => [other_listener, old_listener],
    'proxy-providers' => { 'Subscribe' => { 'type' => 'file', 'path' => './config/Subscribe.yaml' } },
    'rules' => ['DOMAIN,example.invalid,Subscription Backup', 'MATCH,Proxy']
  }
  current = legacy.merge('proxy-groups' => [proxy, group, other_group], 'listeners' => [other_listener, listener])

  File.binwrite(profile, YAML.dump(legacy))
  SubscriptionPolicy.apply(profile)
  migrated = File.binread(profile)
  raise 'legacy migration changed group order or unrelated settings' unless YAML.safe_load(migrated, aliases: true) == current
  SubscriptionPolicy.apply(profile)
  raise 'legacy migration is not byte-idempotent' unless File.binread(profile) == migrated

  expect_conflict(profile, current.merge('listeners' => [listener.merge('listen' => '0.0.0.0')]), 'listener collision')
  expect_conflict(profile, legacy.merge('proxy-groups' => [proxy, old_group, group]), 'both selector names present')
  expect_conflict(profile, legacy.merge('listeners' => [other_listener]), 'incomplete legacy pair')
  expect_conflict(profile, legacy.merge('proxy-groups' => [proxy, old_group.merge('default-selected' => 'Proxy')]),
                  'custom legacy selector')
  expect_conflict(profile, current.merge('proxies' => [{ 'name' => 'Sub', 'type' => 'direct' }]), 'inline proxy collision')
  expect_conflict(profile, legacy.merge('rules' => ['IP-CIDR,192.0.2.0/24,Subscription,no-resolve']),
                  'legacy rule reference', 'legacy subscription policy is referenced elsewhere')

  other_provider = { 'Subscribe' => { 'type' => 'file', 'path' => './config/Custom.yaml' } }
  unchanged_profiles = ["proxy-groups: []\nrules: ['MATCH,DIRECT']\n", YAML.dump(legacy.merge('proxy-providers' => other_provider))]
  unchanged_profiles.each do |unmanaged|
    File.binwrite(profile, unmanaged)
    SubscriptionPolicy.apply(profile)
    raise 'unmanaged profile modified' unless File.binread(profile) == unmanaged
  end

  calls = []
  selected = 'DIRECT'
  SubscriptionPolicy.define_singleton_method(:controller) do |_config, endpoint, *flags|
    calls << [endpoint, *flags]
    YAML.dump('now' => selected)
  end
  stdout = $stdout
  begin
    [[current, 'Sub', 'direct'], [legacy, 'Subscription', 'node']].each do |config, name, route|
      File.binwrite(profile, YAML.dump(config))
      $stdout = StringIO.new
      SubscriptionPolicy.route(profile)
      raise 'controller queried the wrong selector' unless calls.pop == ["/proxies/#{name}"]
      raise 'invalid controller selection routing' unless $stdout.string == "#{route}\n"

      SubscriptionPolicy.refresh(profile)
      raise 'provider refresh endpoint changed' unless calls.pop == ['/providers/proxies/Subscribe', '-X', 'PUT']
      selected = 'Proxy'
    end
    File.binwrite(profile, YAML.dump(legacy.merge('listeners' => [other_listener])))
    begin
      SubscriptionPolicy.route(profile)
      raise 'incomplete legacy runtime pair accepted'
    rescue RuntimeError => e
      raise unless e.message == 'subscription listener or selector missing or conflicting'
    end
    raise 'invalid runtime profile contacted the controller' unless calls.empty?
  ensure
    $stdout = stdout
  end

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

puts 'Subscription regression passed: profiles, legacy migration, conflicts, controller routes, and updater transports'
