#!/usr/bin/env ruby
require 'yaml'

module OpenClashServicePolicy
  YOUTUBE = %w[youtube.com youtube-nocookie.com youtu.be ytimg.com googlevideo.com]
            .map { |domain| "DOMAIN-SUFFIX,#{domain},YouTube" }
            .concat(%w[youtubei.googleapis.com youtube.googleapis.com].map { |host| "DOMAIN,#{host},YouTube" }).freeze
  GAME_PROVIDERS = %w[Steam Epic UBI Ubisoft Nintendo Xbox].freeze
  VIDEO_PROVIDERS = %w[TikTok Disney Netflix AmazonPrimeVideo HBO GlobalMedia GlobalMedia_Domain].freeze
  GAME_GROUPS = %w[Steam Epic UBI Ubisoft Nintendo Xbox].freeze
  VIDEO_GROUPS = %w[TikTok DisneyPlus Netflix AmazonPrimeVideo HBO GlobalMedia].freeze
  SPECIAL = '🇺🇳 Special'.freeze
  LEGACY_AIRPORT = '🛫 Airport'.freeze
  OTHERS = 'Others'.freeze
  AIRPORT_ICON = 'https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons@main/png/air-trail.png'.freeze
  RULE_ACTION = /,(?<action>(?!(?:no-resolve|src)(?:,|\z))[^,]+)(?<flags>(?:,(?:no-resolve|src))*)\z/
  RETIRED = ((VIDEO_GROUPS + %w[PayPal Speedtest]).to_h { |name| [name, 'Proxy'] }
             .merge(GAME_GROUPS.to_h { |name| [name, 'Games'] })).freeze
  PROVIDERS = ((VIDEO_PROVIDERS + %w[PayPal Speedtest]).to_h { |name| [name, 'Proxy'] }
               .merge(GAME_PROVIDERS.to_h { |name| [name, 'Games'] })).freeze
  PROVIDER_ROOT = 'https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash'.freeze
  YOUTUBE_ICON = 'https://cdn.jsdelivr.net/gh/selfhst/icons/png/youtube.png'.freeze

  def self.selector(name, default, options)
    { 'name' => name, 'type' => 'select', 'proxies' => [default, 'Proxy', *options].uniq,
      'default-selected' => default }
  end

  def self.with_target(rule, provider_targets, action_targets)
    # A SUB-RULE target is a rule-list name, not an outbound. Keep all
    # qualifiers on normal rules, including logical rules with nested commas.
    return rule if rule.start_with?('SUB-RULE,')

    rule.sub(RULE_ACTION) do
      action = Regexp.last_match(:action)
      flags = Regexp.last_match(:flags)
      prefix = Regexp.last_match.pre_match
      provider = prefix[/\ARULE-SET,([^,]+)\z/, 1]
      ",#{provider_targets[provider] || action_targets.fetch(action, action)}#{flags}"
    end
  end

  def self.retired_group?(name)
    name == SPECIAL || RETIRED.key?(name)
  end

  def self.managed_provider_selector?(group)
    group.values_at('type', 'include-all-providers', 'icon') == ['select', true, AIRPORT_ICON]
  end

  def self.rename_airport(groups, listeners)
    legacy = groups.select { |group| group['name'] == LEGACY_AIRPORT }
    return false if legacy.empty?

    unless legacy.length == 1 && managed_provider_selector?(legacy.first) &&
           groups.none? { |group| group['name'] == OTHERS }
      raise 'conflicting Others selector'
    end

    legacy.first['name'] = OTHERS
    groups.each do |group|
      group['proxies']&.map! { |name| name == LEGACY_AIRPORT ? OTHERS : name }
      group['default-selected'] = OTHERS if group['default-selected'] == LEGACY_AIRPORT
    end
    listeners.each { |listener| listener['proxy'] = OTHERS if listener['proxy'] == LEGACY_AIRPORT }
    true
  end

  def self.exclude_country_nodes(groups, countries)
    others = groups.find { |group| group['name'] == OTHERS }
    return unless others && managed_provider_selector?(others)

    # Mihomo separates expressions with backticks. Keep each region's flags and
    # boundaries intact, including profiles with fewer country groups.
    filters = groups.filter_map do |group|
      next unless countries.include?(group['name']) && group['include-all-providers']

      group['filter'] unless group['filter'].to_s.empty?
    end
    return if filters.empty?

    others['exclude-filter'] = filters.uniq.join('`')
    others['empty-fallback'] = 'REJECT'
  end

  def self.install(config)
    groups = config['proxy-groups']
    providers = config['rule-providers']
    return unless groups.is_a?(Array) && providers.is_a?(Hash)
    names = groups.map { |group| group.fetch('name') }
    return unless %w[Proxy Google].all? { |name| names.include?(name) } &&
                  %w[CustomDirect GameDownloadCN Google].all? { |name| providers.key?(name) }

    countries = names.grep(/\A[\u{1F1E6}-\u{1F1FF}]{2} [A-Z]{2}\z/u)
    japan = countries.find { |name| name.end_with?(' JP') } || 'Proxy'
    listeners = Array(config['listeners'])
    action_targets = rename_airport(groups, listeners) ? RETIRED.merge(LEGACY_AIRPORT => OTHERS) : RETIRED
    exclude_country_nodes(groups, countries)
    groups.reject! { |group| retired_group?(group['name']) }
    groups.each do |group|
      choices = Array(group['proxies'])
      if choices.include?(SPECIAL)
        choices = choices.reject { |name| name == SPECIAL }
        raise 'a selector has no candidates after removing Special' if choices.empty?

        group['proxies'] = choices
      end
      if ([group['default-selected']] + choices).any? { |name| retired_group?(name) }
        raise 'a retained selector references a retired group'
      end
    end
    if listeners.any? { |listener| retired_group?(listener['proxy']) }
      raise 'a listener references a retired group'
    end
    all_rules = config.fetch('rules') + config.fetch('sub-rules', {}).values.flatten(1)
    if all_rules.any? { |rule| !rule.start_with?('SUB-RULE,') && rule[RULE_ACTION, :action] == SPECIAL }
      raise 'a rule references Special'
    end
    youtube = selector('YouTube', japan, countries).merge('icon' => YOUTUBE_ICON)
    [youtube, selector('Games', 'DIRECT', countries)].each do |desired|
      existing = groups.select { |group| group['name'] == desired['name'] }
      next if existing == [desired]
      if desired == youtube && existing == [desired.reject { |key, _| key == 'icon' }]
        existing.first['icon'] = YOUTUBE_ICON
        next
      end
      raise 'a dedicated selector conflicts with the managed group' unless existing.empty?

      groups.insert(groups.index { |group| group['name'] == 'Google' }, desired)
    end

    rules = config.fetch('rules').reject { |rule| YOUTUBE.include?(rule) }
    custom_direct = rules.index('RULE-SET,CustomDirect,Domestic')
    google = rules.index('RULE-SET,Google,Google')
    raise 'routing priority anchors are missing or out of order' unless custom_direct && google && custom_direct < google

    rules.insert(custom_direct, *YOUTUBE)
    rules.map! { |rule| with_target(rule, PROVIDERS, action_targets) }
    new_rules = (['PayPal'] + GAME_PROVIDERS).filter_map do |name|
      providers[name] ||= {
        'type' => 'http', 'behavior' => 'classical', 'url' => "#{PROVIDER_ROOT}/#{name}/#{name}.yaml",
        'path' => "./rule_provider/#{name}.yaml", 'interval' => 43_200
      }
      "RULE-SET,#{name},#{PROVIDERS.fetch(name)}" unless rules.any? { |rule| rule.start_with?("RULE-SET,#{name},") }
    end
    rules.insert(rules.index('RULE-SET,Google,Google') + 1, *new_rules)
    config['rules'] = rules
    config.fetch('sub-rules', {}).transform_values! { |list| list.map { |rule| with_target(rule, PROVIDERS, action_targets) } }
  end

  def self.apply(path)
    config = YAML.safe_load_file(path, aliases: true)
    before = YAML.dump(config)
    install(config)
    after = YAML.dump(config)
    return if before == after

    stat = File.stat(path)
    tmp = "#{path}.service-policy.#{$$}"
    created = false
    begin
      File.open(tmp, File::WRONLY | File::CREAT | File::EXCL, stat.mode & 0o777) do |file|
        created = true
        file.write(after)
        file.flush
        file.fsync
      end
      File.chown(stat.uid, stat.gid, tmp)
      File.chmod(stat.mode & 0o777, tmp)
      File.rename(tmp, path)
    ensure
      File.unlink(tmp) if created && File.exist?(tmp)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    OpenClashServicePolicy.apply(ARGV.fetch(0))
  rescue StandardError
    abort 'OpenClash service policy failed. Check selector conflicts and rule priority anchors.'
  end
end
