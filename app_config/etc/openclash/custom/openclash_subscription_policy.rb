#!/usr/bin/env ruby
require 'yaml'

module SubscriptionPolicy
  CURL = '/usr/bin/curl'.freeze
  GROUP = 'Sub'.freeze
  LEGACY_GROUP = 'Subscription'.freeze
  CHOICES = {
    'name' => GROUP, 'type' => 'select', 'proxies' => %w[DIRECT Proxy],
    'default-selected' => 'DIRECT', 'include-all' => true
  }.freeze
  LISTENER = {
    'name' => 'subscription-download', 'type' => 'socks', 'listen' => '127.0.0.1',
    'port' => 17_914, 'udp' => false, 'users' => [], 'proxy' => GROUP
  }.freeze
  LEGACY_CHOICES = CHOICES.merge('name' => LEGACY_GROUP).freeze
  LEGACY_LISTENER = LISTENER.merge('proxy' => LEGACY_GROUP).freeze
  PROVIDER_PATH = './config/Subscribe.yaml'.freeze

  def self.apply(path)
    config = YAML.safe_load_file(path, aliases: true)
    provider = config.dig('proxy-providers', 'Subscribe')
    return unless provider.is_a?(Hash) && provider.values_at('type', 'path') == ['file', PROVIDER_PATH]

    groups = config.fetch('proxy-groups')
    raise 'missing Proxy group' unless groups.any? { |group| group['name'] == 'Proxy' }

    listeners = config['listeners'] ||= []
    changed = install(config, groups, listeners)
    return unless changed

    stat = File.stat(path)
    tmp = "#{path}.subscription-policy.#{$$}"
    created = false
    begin
      File.open(tmp, File::WRONLY | File::CREAT | File::EXCL, stat.mode & 0o777) do |file|
        created = true
        file.write(YAML.dump(config))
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

  def self.install(config, groups, listeners)
    if Array(config['proxies']).any? { |proxy| proxy['name'] == GROUP }
      raise 'conflicting subscription policy'
    end

    managed_groups = groups.select { |group| [GROUP, LEGACY_GROUP].include?(group['name']) }
    managed_listeners = listeners.select { |listener| listener['name'] == LISTENER['name'] }
    legacy_present = managed_groups.any? { |group| group['name'] == LEGACY_GROUP } ||
                     managed_listeners.any? { |listener| listener['proxy'] == LEGACY_GROUP }
    if legacy_present
      unless managed_groups == [LEGACY_CHOICES] && managed_listeners == [LEGACY_LISTENER]
        raise 'conflicting subscription policy'
      end
      raise 'legacy subscription policy is referenced elsewhere' if references_legacy_group?(config)

      groups[groups.index(LEGACY_CHOICES)] = CHOICES
      listeners[listeners.index(LEGACY_LISTENER)] = LISTENER
      return true
    end

    changed = add_owned(groups, CHOICES)
    add_owned(listeners, LISTENER) || changed
  end

  def self.references_legacy_group?(config)
    selector_reference = config.fetch('proxy-groups').any? do |group|
      group['default-selected'] == LEGACY_GROUP || Array(group['proxies']).include?(LEGACY_GROUP)
    end
    listener_reference = config.fetch('listeners').any? do |listener|
      listener['name'] != LISTENER['name'] && listener['proxy'] == LEGACY_GROUP
    end
    return true if selector_reference || listener_reference
    return true if Array(config['proxies']).any? { |proxy| proxy['dialer-proxy'] == LEGACY_GROUP }

    providers = (config['proxy-providers'] || {}).values + (config['rule-providers'] || {}).values
    return true if providers.any? { |provider| provider['proxy'] == LEGACY_GROUP }

    rules = Array(config['rules']) + (config['sub-rules'] || {}).values.flatten(1)
    rules.any? { |rule| !rule.start_with?('SUB-RULE,') && rule.match?(/,#{LEGACY_GROUP}(?:,(?:no-resolve|src))*\z/) }
  end

  def self.add_owned(entries, desired)
    existing = entries.select { |entry| entry['name'] == desired['name'] }
    return false if existing == [desired]
    raise 'conflicting subscription policy' unless existing.empty?

    entries << desired
    true
  end

  def self.runtime_config(path)
    config = YAML.safe_load_file(path, aliases: true)
    groups = Array(config['proxy-groups']).select { |group| [GROUP, LEGACY_GROUP].include?(group['name']) }
    listeners = Array(config['listeners']).select { |listener| listener['name'] == LISTENER['name'] }
    return [config, GROUP] if groups == [CHOICES] && listeners == [LISTENER]
    return [config, LEGACY_GROUP] if groups == [LEGACY_CHOICES] && listeners == [LEGACY_LISTENER]

    raise 'subscription listener or selector missing or conflicting'
  end

  def self.controller(config, endpoint, *flags)
    port = Integer(config.fetch('external-controller').split(':').last, 10)
    raise 'invalid controller port' unless (1..65_535).cover?(port)

    args = [CURL, '-q', '-fsS', '--noproxy', '*', '--max-time', '8', '--config', '-',
            *flags, "http://127.0.0.1:#{port}#{endpoint}"]
    output = IO.popen(args, 'r+', err: File::NULL) do |curl|
      secret = config['secret'].to_s
      curl.puts("header = #{("Authorization: Bearer " + secret).dump}") unless secret.empty?
      curl.close_write
      curl.read
    end
    raise 'subscription controller request failed' unless $?.success?

    output
  end

  def self.route(path)
    config, group = runtime_config(path)
    selection = YAML.safe_load(controller(config, "/proxies/#{group}"))
    name = selection.fetch('now')
    raise 'missing subscription selection' unless name.is_a?(String) && !name.empty?

    puts(name == 'DIRECT' ? 'direct' : 'node')
  end

  def self.refresh(path)
    config, = runtime_config(path)
    controller(config, '/providers/proxies/Subscribe', '-X', 'PUT')
  end

  def self.direct(args)
    # Match OpenClash's core group, which its router-output firewall exempts.
    Process::GID.change_privilege(65_534)
    exec(CURL, '-q', '--proxy', '', '--noproxy', '*',
         '--doh-url', 'https://doh.pub/dns-query', '--resolve', 'doh.pub:443:1.12.12.12',
         *args)
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    case ARGV.shift
    when 'apply'
      SubscriptionPolicy.apply(ARGV.fetch(0))
    when 'route'
      SubscriptionPolicy.route(ARGV.fetch(0))
    when 'refresh'
      SubscriptionPolicy.refresh(ARGV.fetch(0))
    when 'direct'
      SubscriptionPolicy.direct(ARGV)
    else
      abort 'Unknown subscription policy command.'
    end
  rescue StandardError
    abort 'OpenClash subscription policy failed. Check the profile, controller or download transport.'
  end
end
