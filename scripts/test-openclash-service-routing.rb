#!/usr/bin/env ruby
require 'rbconfig'
require 'tmpdir'
require 'yaml'

ROOT = File.expand_path('..', __dir__)
HELPER = File.join(ROOT, 'app_config/etc/openclash/custom/openclash_service_policy.rb')
PROFILE_NAMES = %w[APP_Rule_Auto.yaml APP_Rule_Manual.yaml Only_CN_Rule_Auto.yaml].freeze
SPECIAL = '🇺🇳 Special'.freeze
LEGACY_AIRPORT = '🛫 Airport'.freeze
OTHERS = 'Others'.freeze
AIRPORT_ICON = 'https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons@main/png/air-trail.png'.freeze
GAME_PROVIDERS = %w[Steam Epic UBI Ubisoft Nintendo Xbox].freeze
VIDEO_TARGETS = {
  'TikTok' => 'TikTok', 'Disney' => 'DisneyPlus', 'Netflix' => 'Netflix',
  'AmazonPrimeVideo' => 'GlobalMedia', 'HBO' => 'GlobalMedia',
  'GlobalMedia' => 'GlobalMedia', 'GlobalMedia_Domain' => 'GlobalMedia'
}.freeze
YOUTUBE_SUFFIXES = %w[youtube.com youtube-nocookie.com youtu.be ytimg.com googlevideo.com].freeze
YOUTUBE_EXACT = %w[youtubei.googleapis.com youtube.googleapis.com].freeze
YOUTUBE_RULES = (YOUTUBE_SUFFIXES.map { |domain| "DOMAIN-SUFFIX,#{domain},YouTube" } +
                 YOUTUBE_EXACT.map { |domain| "DOMAIN,#{domain},YouTube" }).freeze
FIXTURE_PRIORITY = [
  'AND,((NETWORK,UDP),(DST-PORT,443),(GEOSITE,google)),REJECT-DROP',
  'AND,((NETWORK,UDP),(DST-PORT,443),(GEOSITE,openai)),REJECT-DROP',
  'DOMAIN-SUFFIX,chatgpt.com,AI',
  'DOMAIN-SUFFIX,gemini.google.com,Google',
  'DOMAIN,api.githubcopilot.com,GitHub',
  'DOMAIN-SUFFIX,ghcr.io,Docker'
].freeze
CUSTOM_DIRECT = 'RULE-SET,CustomDirect,Domestic'.freeze
GOOGLE_RULE = 'RULE-SET,Google,Google'.freeze
CONTROL_RULES = [
  'RULE-SET,GameDownloadCN,Domestic',
  'RULE-SET,GameDownload,Domestic',
  'RULE-SET,Spotify,Spotify',
  'RULE-SET,Microsoft,Domestic',
  'MATCH,Proxy'
].freeze

def check(condition, label)
  raise label unless condition
end

def load_profile(path)
  YAML.safe_load_file(path, aliases: true)
rescue Psych::Exception, SystemCallError
  abort "Unable to parse #{File.basename(path)}"
end

def apply_policy(path, success: true)
  before = File.binread(path)
  result = system(RbConfig.ruby, HELPER, path, out: File::NULL, err: File::NULL)
  check(result == success, 'service overwrite returned an unexpected status')
  check(File.binread(path) == before, 'failed service overwrite changed the input') unless success
end

def group(config, name)
  Array(config['proxy-groups']).find { |entry| entry['name'] == name }
end

def selector(name, *choices)
  { 'name' => name, 'type' => 'select', 'proxies' => choices }
end

def fixture_provider(name)
  { 'type' => 'inline', 'behavior' => 'classical', 'payload' => ["DOMAIN,#{name.downcase}.example.invalid"] }
end

def minimal_profile
  names = %w[CustomDirect GameDownloadCN GameDownload Google Spotify Microsoft]
  {
    'proxy-groups' => [
      selector('Proxy', '🇺🇸 US', '🇯🇵 JP'), selector('🇺🇸 US', 'REJECT'), selector('🇯🇵 JP', 'REJECT'),
      selector('Google', 'Proxy', '🇯🇵 JP'), selector('Domestic', 'DIRECT'), selector('Spotify', 'Proxy'),
      selector('AI', '🇺🇸 US'), selector('GitHub', 'Proxy'), selector('Docker', 'Proxy')
    ],
    'rule-providers' => names.to_h { |name| [name, fixture_provider(name)] },
    'rules' => FIXTURE_PRIORITY + [CUSTOM_DIRECT, GOOGLE_RULE] + CONTROL_RULES
  }
end

def check_public_provider(config, name)
  provider = config.fetch('rule-providers')[name]
  check(provider.is_a?(Hash) && provider['type'] == 'http' && provider['behavior'] == 'classical',
        "#{name} public provider is missing")
  url = provider['url'].to_s.delete_prefix('https://ghproxy.wegod.cc/')
  check(url.start_with?('https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/') &&
        url.end_with?("/#{name}.yaml"), "#{name} must use its reviewed public rules")
end

def check_routing(config, label)
  rules = config.fetch('rules')
  groups = config.fetch('proxy-groups')
  check(groups.none? { |entry| entry['name'] == SPECIAL || entry['default-selected'] == SPECIAL ||
                             Array(entry['proxies']).include?(SPECIAL) }, "#{label} retained a Special selector reference")
  youtube = group(config, 'YouTube')
  games = group(config, 'Games')
  check(youtube && youtube['type'] == 'select', "#{label} must provide a manual YouTube selector")
  check(youtube['icon'] == 'https://cdn.jsdelivr.net/gh/selfhst/icons/png/youtube.png',
        "#{label} YouTube icon is missing or unexpected")
  check(games && games['type'] == 'select', "#{label} must provide a manual Games selector")
  check(games.fetch('proxies').first == 'DIRECT', "#{label} Games must default to DIRECT")
  japan = config.fetch('proxy-groups').find { |entry| entry['name'].to_s.split.last == 'JP' }
  if japan
    check(youtube.fetch('proxies').first == japan['name'], "#{label} YouTube must default to the existing Japan group")
  end
  check(YOUTUBE_RULES.all? { |rule| rules.count(rule) == 1 }, "#{label} has missing or duplicate YouTube routes")
  first_youtube = YOUTUBE_RULES.map { |rule| rules.index(rule) }.min
  last_youtube = YOUTUBE_RULES.map { |rule| rules.index(rule) }.max
  check(rules.index(CUSTOM_DIRECT) && last_youtube < rules.index(CUSTOM_DIRECT),
        "#{label} YouTube routes must precede CustomDirect")
  check(rules.index(GOOGLE_RULE) && last_youtube < rules.index(GOOGLE_RULE),
        "#{label} YouTube routes must precede the Google provider")
  priority = rules.each_index.select do |index|
    rule = rules[index]
    rule.start_with?('AND,((NETWORK,UDP),(DST-PORT,443),') ||
      FIXTURE_PRIORITY.drop(2).include?(rule)
  end
  check(priority.all? { |index| index < first_youtube }, "#{label} YouTube must follow the existing priority rules")
  check(rules.count('RULE-SET,PayPal,Proxy') == 1, "#{label} must route PayPal through Proxy")
  check(config.fetch('rule-providers').key?('PayPal'), "#{label} PayPal provider is missing")
  if config.fetch('rule-providers').key?('Speedtest')
    check(rules.count('RULE-SET,Speedtest,Proxy') == 1, "#{label} must route Speedtest through Proxy")
  end
  check(group(config, 'Speedtest').nil?, "#{label} must remove the Speedtest selector")
  GAME_PROVIDERS.each do |name|
    check(rules.count("RULE-SET,#{name},Games") == 1, "#{label} must route #{name} through Games")
    check(config.fetch('rule-providers').key?(name), "#{label} #{name} provider is missing")
  end
  VIDEO_TARGETS.each_key do |name|
    next unless config.fetch('rule-providers').key?(name)

    check(rules.include?("RULE-SET,#{name},Proxy"), "#{label} must route #{name} through Proxy")
  end
end

def check_others(config, name)
  others = group(config, OTHERS)
  countries = config.fetch('proxy-groups').select { |entry| %w[HK SG JP US TW UK KR IN].include?(entry['name'].split.last) }
  filters = countries.map { |entry| entry.fetch('filter') }
  excluded = others.fetch('exclude-filter', '').split('`')
  check(excluded == filters, "#{name} must exclude exactly its own country filters from Others")
  check(others['empty-fallback'] == 'REJECT', "#{name} empty Others must not fall back to DIRECT")
  patterns = excluded.map { |filter| Regexp.new(filter) }
  nodes = %w[香港 hk-01 Singapore 狮城 日本 东京 JP-02 美国圣何塞 US-03 洛杉矶 香港-日本]
  regional = %w[台湾 伦敦 韩国 孟买]
  remaining = %w[法国-巴黎 DE-01 巴西 未分类]
  name.start_with?('Only_CN') ? remaining.concat(regional) : nodes.concat(regional)
  actual = (nodes + remaining).reject { |node| patterns.any? { |pattern| pattern.match?(node) } }
  check(actual == remaining, "#{name} Others dropped ungrouped nodes or retained country nodes")
end

def check_idempotence(path)
  before = File.binread(path)
  apply_policy(path)
  check(File.binread(path) == before, 'second service overwrite changed the input')
end

Dir.mktmpdir('openclash-service-test-') do |directory|
  path = File.join(directory, 'profile.yaml')
  PROFILE_NAMES.each do |name|
    source = File.join(ROOT, 'app_config/etc/openclash/config', name)
    template = load_profile(source)
    check_routing(template, name)
    check(group(template, OTHERS)&.values_at('type', 'include-all-providers', 'icon') == ['select', true, AIRPORT_ICON],
          "#{name} must keep Others as a manual selector across all providers")
    check(group(template, 'Proxy').fetch('proxies').count(OTHERS) == 1 && group(template, LEGACY_AIRPORT).nil?,
          "#{name} must offer Others without a legacy Airport group")
    check_others(template, name)
    File.write(path, YAML.dump(template))
    File.chmod(0o600, path)
    apply_policy(path)
    current = load_profile(path)
    check_routing(current, name)
    check_others(current, name)
    check(current['proxy-groups'] == template['proxy-groups'], "#{name} overwrite changed shipped groups")
    %w[proxy-providers dns sniffer secret authentication listeners profile].each do |key|
      check(current[key] == template[key], "#{name} service overwrite changed an unrelated field")
    end
    check(File.stat(path).mode & 0o777 == 0o600, 'service overwrite changed file permissions')
    check_idempotence(path)

    # Old Others and Airport profiles included every provider without exclusions.
    old = group(current, OTHERS)
    old.delete('exclude-filter')
    old.delete('empty-fallback')
    if name.include?('_Manual')
      old['name'] = LEGACY_AIRPORT
      group(current, 'Proxy')['proxies'].map! { |item| item == OTHERS ? LEGACY_AIRPORT : item }
    end
    File.write(path, YAML.dump(current))
    apply_policy(path)
    upgraded = load_profile(path)
    check(upgraded['proxy-groups'] == template['proxy-groups'], "#{name} did not migrate unfiltered Others")
    check_idempotence(path)

    # The final hook must follow changes to a country pattern without editing other groups.
    group(upgraded, '🇯🇵 JP')['filter'] = '(?i)(Japan|Tokyo|JP)'
    File.write(path, YAML.dump(upgraded))
    apply_policy(path)
    updated = group(load_profile(path), OTHERS).fetch('exclude-filter').split('`')
    check(updated.include?('(?i)(Japan|Tokyo|JP)') && !updated.include?(group(template, '🇯🇵 JP')['filter']),
          "#{name} stale country exclusions")
    check_idempotence(path)

    custom = group(upgraded, OTHERS)
    custom.merge!('icon' => 'custom.png', 'exclude-filter' => 'custom')
    File.write(path, YAML.dump(upgraded))
    apply_policy(path)
    check(group(load_profile(path), OTHERS) == custom, 'unmanaged Others selector was changed')
  end

  minimal = minimal_profile
  File.write(path, YAML.dump(minimal))
  apply_policy(path)
  current = load_profile(path)
  check_routing(current, 'minimal profile')
  check(group(current, OTHERS).nil?, 'service policy invented a missing Others group')
  (GAME_PROVIDERS + ['PayPal']).each { |name| check_public_provider(current, name) }
  check(current.fetch('rules').first(FIXTURE_PRIORITY.size) == FIXTURE_PRIORITY, 'minimal profile priority prefix changed')
  check(current.fetch('rules').select { |rule| CONTROL_RULES.include?(rule) } == CONTROL_RULES,
        'unrelated controls changed or moved in minimal profile')
  check(group(current, 'Spotify') == group(minimal, 'Spotify'), 'Spotify selector changed')
  check(group(current, 'Google') == group(minimal, 'Google'), 'Google selector changed')
  check_idempotence(path)

  airport_profile = Marshal.load(Marshal.dump(current))
  old_airport = { 'name' => LEGACY_AIRPORT, 'type' => 'select', 'include-all-providers' => true, 'icon' => AIRPORT_ICON }
  airport_proxy = group(airport_profile, 'Proxy')
  airport_proxy['proxies'] << LEGACY_AIRPORT
  airport_proxy['default-selected'] = LEGACY_AIRPORT
  airport_profile['proxy-groups'].concat([old_airport, selector('🛫 Airport Backup', 'DIRECT')])
  airport_profile['listeners'] = [{ 'name' => 'fixture', 'proxy' => LEGACY_AIRPORT }]
  airport_profile['rules'].insert(-2, "IP-CIDR,192.0.2.0/24,#{LEGACY_AIRPORT},no-resolve")
  airport_profile['sub-rules'] = { LEGACY_AIRPORT => ["DOMAIN,fixture.example.invalid,#{LEGACY_AIRPORT}"] }
  airport_profile['rules'].insert(-2, "SUB-RULE,(NETWORK,TCP),#{LEGACY_AIRPORT}")
  File.write(path, YAML.dump(airport_profile))
  apply_policy(path)
  renamed = load_profile(path)
  check(group(renamed, OTHERS) == old_airport.merge('name' => OTHERS), 'Others dropped existing provider settings')
  check(group(renamed, LEGACY_AIRPORT).nil? && group(renamed, '🛫 Airport Backup'), 'rename matched unrelated group')
  check(group(renamed, 'Proxy')['proxies'] == ['🇺🇸 US', '🇯🇵 JP', OTHERS] &&
        group(renamed, 'Proxy')['default-selected'] == OTHERS, 'rename changed candidate order or default')
  check(renamed['listeners'] == [{ 'name' => 'fixture', 'proxy' => OTHERS }], 'rename left a stale listener target')
  check(renamed['rules'].include?("IP-CIDR,192.0.2.0/24,#{OTHERS},no-resolve") &&
        renamed['rules'].include?("SUB-RULE,(NETWORK,TCP),#{LEGACY_AIRPORT}") &&
        renamed['sub-rules'] == { LEGACY_AIRPORT => ["DOMAIN,fixture.example.invalid,#{OTHERS}"] },
        'rename must update rule destinations while preserving named rule lists and qualifiers')
  check_idempotence(path)

  airport_profile['proxy-groups'] << selector(OTHERS, 'DIRECT')
  File.write(path, YAML.dump(airport_profile))
  apply_policy(path, success: false)

  special_profile = Marshal.load(Marshal.dump(current))
  lookalike = '🇺🇳 Special Backup'
  special_profile['proxy-groups'] += [
    selector(SPECIAL, 'REJECT'), selector(lookalike, 'Proxy'), selector('US-AI', 'REJECT'),
    selector('Apple', 'Domestic', SPECIAL, lookalike, 'DIRECT'),
    selector('Microsoft', 'Domestic', 'Proxy', SPECIAL, '🇯🇵 JP')
  ]
  proxy = group(special_profile, 'Proxy')
  proxy['proxies'] = ['🇺🇸 US', 'DIRECT', SPECIAL, '🇯🇵 JP', lookalike, 'US-AI']
  proxy['default-selected'] = '🇺🇸 US'
  special_profile['profile'] = { 'store-selected' => true }
  special_profile['rules'].insert(-2, "DOMAIN,lookalike.example.invalid,#{lookalike}")

  expected = Marshal.load(Marshal.dump(special_profile))
  expected.fetch('proxy-groups').reject! { |entry| entry['name'] == SPECIAL }
  group(expected, 'Proxy')['proxies'] = ['🇺🇸 US', 'DIRECT', '🇯🇵 JP', lookalike, 'US-AI']
  group(expected, 'Apple')['proxies'] = ['Domestic', lookalike, 'DIRECT']
  group(expected, 'Microsoft')['proxies'] = ['Domestic', 'Proxy', '🇯🇵 JP']
  File.write(path, YAML.dump(special_profile))
  apply_policy(path)
  migrated = load_profile(path)
  check_routing(migrated, 'Special migration')
  check(migrated == expected, 'Special migration changed an unrelated setting or candidate order')
  check_idempotence(path)

  special_conflicts = [
    ->(config) { group(config, 'Proxy')['default-selected'] = SPECIAL },
    ->(config) { config['listeners'] = [{ 'name' => 'fixture', 'type' => 'socks', 'proxy' => SPECIAL }] },
    ->(config) { config.fetch('rules').insert(-2, "IP-CIDR,192.0.2.0/24,#{SPECIAL},no-resolve") },
    ->(config) { config['sub-rules'] = { 'fixture' => ["DOMAIN,retired.example.invalid,#{SPECIAL}"] } }
  ]
  special_conflicts.each do |introduce_conflict|
    conflict = Marshal.load(Marshal.dump(special_profile))
    introduce_conflict.call(conflict)
    File.write(path, YAML.dump(conflict))
    apply_policy(path, success: false)
  end

  legacy = minimal_profile
  legacy['proxy-groups'] += (GAME_PROVIDERS - ['UBI'] + VIDEO_TARGETS.values.uniq + %w[PayPal Speedtest]).map do |name|
    selector(name, 'Proxy')
  end
  VIDEO_TARGETS.each_key { |name| legacy['rule-providers'][name] = fixture_provider(name) }
  legacy['rule-providers']['Steam'] = fixture_provider('custom-steam')
  legacy['rule-providers']['Speedtest'] = fixture_provider('speedtest')
  previous_youtube = group(current, 'YouTube')
  legacy['proxy-groups'] << previous_youtube.reject { |key, _| key == 'icon' }
  old_rules = VIDEO_TARGETS.map { |name, target| "RULE-SET,#{name},#{target}" }
  old_rules += GAME_PROVIDERS.map { |name| "RULE-SET,#{name},#{name == 'UBI' ? 'Ubisoft' : name}" }
  old_rules << 'RULE-SET,PayPal,PayPal'
  old_rules << 'RULE-SET,Speedtest,Speedtest'
  microsoft = 'RULE-SET,Microsoft,Domestic'
  legacy['rules'].insert(legacy['rules'].index(microsoft), *old_rules)
  File.write(path, YAML.dump(legacy))
  apply_policy(path)
  current = load_profile(path)
  check_routing(current, 'legacy profile')
  check(current.fetch('rule-providers')['Steam'] == legacy.fetch('rule-providers')['Steam'],
        'existing custom game provider changed')
  check((old_rules & current.fetch('rules')).empty?, 'legacy outbound rules survived migration')
  check((GAME_PROVIDERS + VIDEO_TARGETS.values + ['PayPal']).none? { |name| group(current, name) },
        'legacy selectors survived migration')
  check(current.fetch('rules').select { |rule| CONTROL_RULES.include?(rule) } == CONTROL_RULES,
        'unrelated controls changed or moved in legacy profile')
  check(current.fetch('rules').index('RULE-SET,Xbox,Games') < current.fetch('rules').index(microsoft),
        'Xbox game route lost priority over generic Microsoft')
  check_idempotence(path)

  unrelated = "# Unrelated profile\nproxy-groups: []\nrules: ['MATCH,DIRECT']\n"
  File.write(path, unrelated)
  apply_policy(path)
  check(File.binread(path) == unrelated, 'unrelated profile changed')

  conflict = minimal_profile
  conflict['proxy-groups'] << { 'name' => 'Games', 'type' => 'url-test', 'proxies' => ['Proxy'] }
  File.write(path, YAML.dump(conflict))
  apply_policy(path, success: false)
end

puts 'Service routing regression passed for all three templates, Others and Special migrations, legacy routing, collisions, and repeated overwrite'
