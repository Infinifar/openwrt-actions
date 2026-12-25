#!/usr/bin/env ruby
require 'yaml'

module SubscriptionPolicy
  CURL = '/usr/bin/curl'.freeze
  GROUP = 'Subscription'.freeze
  CHOICES = {
    'name' => GROUP, 'type' => 'select', 'proxies' => %w[DIRECT Proxy],
    'default-selected' => 'DIRECT', 'include-all' => true
  }.freeze
  LISTENER = {
    'name' => 'subscription-download', 'type' => 'socks', 'listen' => '127.0.0.1',
    'port' => 17_914, 'udp' => false, 'users' => [], 'proxy' => GROUP
  }.freeze
  PROVIDER_PATH = './config/Subscribe.yaml'.freeze

  def self.apply(path)
    config = YAML.safe_load_file(path, aliases: true)
    provider = config.dig('proxy-providers', 'Subscribe')
    return unless provider&.values_at('type', 'path') == ['file', PROVIDER_PATH]

    groups = config.fetch('proxy-groups')
    raise 'missing Proxy group' unless groups.any? { |group| group['name'] == 'Proxy' }

    listeners = config['listeners'] ||= []
    changed = add_owned(groups, CHOICES)
    changed = add_owned(listeners, LISTENER) || changed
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

  def self.add_owned(entries, desired)
    existing = entries.select { |entry| entry['name'] == desired['name'] }
    return false if existing == [desired]
    raise 'conflicting subscription policy' unless existing.empty?

    entries << desired
    true
  end

  def self.controller(path, endpoint, *flags)
    config = YAML.safe_load_file(path, aliases: true)
    raise 'subscription listener missing' unless Array(config['listeners']).include?(LISTENER)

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
    selection = YAML.safe_load(controller(path, '/proxies/Subscription'))
    name = selection.fetch('now')
    raise 'missing subscription selection' unless name.is_a?(String) && !name.empty?

    puts(name == 'DIRECT' ? 'direct' : 'node')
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
      SubscriptionPolicy.controller(ARGV.fetch(0), '/providers/proxies/Subscribe', '-X', 'PUT')
    when 'direct'
      SubscriptionPolicy.direct(ARGV)
    else
      abort 'Unknown subscription policy command.'
    end
  rescue StandardError
    abort 'OpenClash subscription policy failed. Check the profile, controller or download transport.'
  end
end
