#!/usr/bin/env ruby
require 'yaml'
require 'tmpdir'
require 'rbconfig'

root = File.expand_path('..', __dir__)
openclash = File.join(root, 'app_config/etc/openclash')
helper = File.join(openclash, 'custom/openclash_claude_policy.rb')
profiles = %w[APP_Rule_Auto.yaml APP_Rule_Manual.yaml Only_CN_Rule_Auto.yaml]
           .map { |name| File.join(openclash, 'config', name) }

route = 'RULE-SET,Claude,AI'
standalone_route = 'RULE-SET,Claude,Claude'
owned = ['AND,((RULE-SET,Claude),(NETWORK,UDP)),REJECT-DROP',
         'AND,((RULE-SET,Claude),(IP-CIDR6,::/0,no-resolve)),REJECT-DROP',
         route]
fathom = 'DOMAIN,cdn.usefathom.com,AI'
standalone_selector = {
  'name' => 'Claude', 'icon' => 'https://cdn.jsdelivr.net/gh/selfhst/icons/png/claude.png',
  'type' => 'select', 'include-all-providers' => true, 'include-all-proxies' => true,
  'empty-fallback' => 'REJECT'
}
legacy_provider = {
  'type' => 'http', 'behavior' => 'classical',
  'url' => 'https://ghproxy.wegod.cc/https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Claude/Claude.yaml'
}
dns = YAML.safe_load_file(File.join(root, 'app_config/etc/mosdns/config_custom.yaml'), aliases: true)
dns_rule = dns.fetch('plugins').find { |plugin| plugin['tag'] == 'reject_sequence' }.fetch('args').find do |rule|
  Array(rule['matches']).include?('qtype 28 64 65')
end
raise 'Claude DNS guard must return NODATA' unless dns_rule && dns_rule['exec'] == 'reject 0'
dns_domains = dns_rule.fetch('matches').find { |match| match.start_with?('qname ') }.split.drop(1)

Dir.mktmpdir('openclash-claude-test-') do |dir|
  path = File.join(dir, 'profile.yaml')
  run = -> { system(RbConfig.ruby, helper, path, out: File::NULL, err: File::NULL) }

  profiles.each do |profile|
    original = YAML.safe_load_file(profile, aliases: true)
    groups = original.fetch('proxy-groups')
    raise 'standalone Claude selector survived' if groups.any? { |group| group['name'] == 'Claude' }
    raise 'selection persistence disabled' unless original.dig('profile', 'store-selected')
    provider = original.fetch('rule-providers').fetch('Claude')
    payload = provider.fetch('payload')
    raise 'Claude rule provider must be local and domain-only' unless provider.values_at('type', 'behavior') == %w[inline domain]
    raise 'Claude DNS and proxy scopes differ' unless payload.map { |domain| domain.sub(/\A\+\./, 'domain:') }.sort == dns_domains.sort
    raise 'unexpected shared host or missing service domain' unless payload.all? { |domain| domain.match?(/\A\+\.[a-z0-9.-]+\z/) } &&
      (%w[+.claude.ai +.claude.com +.anthropic.com +.claudeusercontent.com] - payload).empty? &&
      payload.none? { |domain| domain.match?(/usefathom|datadog|sentry/) }

    rules = original.fetch('rules')
    raise 'source Claude block order invalid' unless rules[rules.index(owned.first), owned.size] == owned &&
      rules.index(route) < rules.index('RULE-SET,CustomDirect,Domestic') && !rules.include?(standalone_route)

    # The legacy classical provider also covered shared analytics.
    legacy = Marshal.load(Marshal.dump(original))
    legacy['rule-providers']['Claude'] = legacy_provider
    legacy['rules'] = rules.reject { |rule| owned.include?(rule) }.map { |rule| rule == fathom ? route : rule }
    legacy['rules'] << route
    File.write(path, YAML.dump(legacy))
    File.chmod(0o600, path)
    raise 'legacy HTTP provider migration failed' unless run.call
    migrated = YAML.safe_load_file(path, aliases: true)
    migrated_rules = migrated.fetch('rules')
    raise 'legacy HTTP rules were not replaced once' unless owned.all? { |rule| migrated_rules.count(rule) == 1 } &&
      !migrated_rules.include?(standalone_route) && migrated_rules.count(fathom) == 1
    raise 'unrelated rules or their order changed' unless migrated_rules.reject { |rule| owned.include?(rule) } == rules.reject { |rule| owned.include?(rule) }
    raise 'unrelated settings changed' unless migrated.reject { |key, _| key == 'rules' } == original.reject { |key, _| key == 'rules' }
    raise 'file mode changed' unless File.stat(path).mode & 0o777 == 0o600

    before = File.binread(path)
    raise 'legacy HTTP migration is not byte-idempotent' unless run.call && File.binread(path) == before

    # Migrate the subsequent inline provider with its exact former selector.
    standalone = Marshal.load(Marshal.dump(original))
    standalone['proxy-groups'] << standalone_selector
    standalone['rules'] = rules.map { |rule| rule == route ? standalone_route : rule }
    File.write(path, YAML.dump(standalone))
    raise 'standalone selector migration failed' unless run.call
    migrated = YAML.safe_load_file(path, aliases: true)
    migrated_rules = migrated.fetch('rules')
    raise 'standalone rules were not replaced once' unless owned.all? { |rule| migrated_rules.count(rule) == 1 } &&
      !migrated_rules.include?(standalone_route)
    raise 'standalone migration changed unrelated rules' unless migrated_rules.reject { |rule| owned.include?(rule) } == rules.reject { |rule| owned.include?(rule) }
    raise 'standalone migration changed unrelated settings' unless migrated.reject { |key, _| key == 'rules' } == original.reject { |key, _| key == 'rules' }
    before = File.binread(path)
    raise 'standalone migration is not byte-idempotent' unless run.call && File.binread(path) == before

    # Use the actual helper ordering, including the existing AI and GitHub priority blocks.
    2.times do
      %w[ai docker claude github].each do |name|
        script = File.join(openclash, "custom/openclash_#{name}_policy.rb")
        raise "combined overwrite failed at #{name}" unless system(RbConfig.ruby, script, path, out: File::NULL, err: File::NULL)
      end
      config = YAML.safe_load_file(path, aliases: true)
      final = config.fetch('rules')
      raise 'combined overwrite restored the standalone selector' if config.fetch('proxy-groups').any? { |group| group['name'] == 'Claude' }
      raise 'Claude is shadowed or disrupts the existing safety prefix' unless final.first(5) == rules.first(5) &&
        final[final.index(owned.first), owned.size] == owned &&
        final.index('RULE-SET,GitHub,GitHub') < final.index(owned.first) &&
        final.index(route) < final.index('RULE-SET,CustomDirect,Domestic')
    end
  end

  original = YAML.safe_load_file(profiles.first, aliases: true)
  original['rule-providers']['Claude'] = {'type' => 'file', 'path' => './my-rules.yaml'}
  File.write(path, YAML.dump(original))
  before = File.binread(path)
  raise 'custom provider was overwritten' unless !run.call && File.binread(path) == before

  original = YAML.safe_load_file(profiles.first, aliases: true)
  original['proxy-groups'] << {'name' => 'Claude', 'type' => 'select', 'proxies' => ['DIRECT']}
  File.write(path, YAML.dump(original))
  before = File.binread(path)
  raise 'custom Claude selector was overwritten' unless !run.call && File.binread(path) == before

  unrelated = "# Another profile\nproxy-groups: []\nrules: ['MATCH,DIRECT']\n"
  File.write(path, unrelated)
  raise 'unrelated profile was changed' unless run.call && File.binread(path) == unrelated
end

puts 'Claude policy passed for three profiles, both migrations to AI, overwrite order, custom policy protection, and matching DNS scope'
