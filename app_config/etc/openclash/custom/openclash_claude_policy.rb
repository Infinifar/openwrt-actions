#!/usr/bin/env ruby
require 'yaml'

path = ARGV.fetch(0)
config = YAML.safe_load_file(path, aliases: true)
groups = Array(config['proxy-groups'])
ai = groups.find { |group| group['name'] == 'AI' }
exit 0 unless ai

# Service-owned suffixes from MetaCubeX's anthropic list. Shared telemetry
# hosts are outside the UDP and IPv6 policy.
domains = %w[ant.dev anthropic.com anthropic.team antspace.dev chatbotclaude.com
             clau.de claude.ai claude.app claude.com claude.dev claude.new
             claude.site claudeacademy.com claudemcpclient.com claudemcpcontent.com
             claudepages.dev claudestudio.com claudeusercontent.com]
provider = {
  'type' => 'inline', 'behavior' => 'domain',
  'payload' => domains.map { |domain| "+.#{domain}" }
}
selector = {
  'name' => 'Claude', 'icon' => 'https://cdn.jsdelivr.net/gh/selfhst/icons/png/claude.png',
  'type' => 'select', 'include-all-providers' => true, 'include-all-proxies' => true,
  'empty-fallback' => 'REJECT'
}
providers = config['rule-providers'] ||= {}
previous = providers['Claude']
legacy_url = 'https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/Clash/Claude/Claude.yaml'
legacy = previous.is_a?(Hash) && previous['type'] == 'http' && previous['behavior'] == 'classical' &&
         [legacy_url, "https://ghproxy.wegod.cc/#{legacy_url}"].include?(previous['url'])
abort 'Claude policy: custom Claude rule provider' if providers.key?('Claude') && !legacy && previous != provider

selectors = groups.select { |group| group['name'] == 'Claude' }
if selectors.size > 1 || (selectors.first && selectors.first != selector) ||
   Array(config['proxies']).any? { |node| node['name'] == 'Claude' }
  abort 'Claude policy: custom Claude proxy or selector'
end

rules = Array(config['rules'])
route = 'RULE-SET,Claude,Claude'
old_route = 'RULE-SET,Claude,AI'
owned = ['AND,((RULE-SET,Claude),(NETWORK,UDP)),REJECT-DROP',
         'AND,((RULE-SET,Claude),(IP-CIDR6,::/0,no-resolve)),REJECT-DROP', route]
if rules.any? { |rule| rule.start_with?('RULE-SET,Claude,') && ![route, old_route].include?(rule) }
  abort 'Claude policy: custom Claude ruleset target'
end

providers['Claude'] = provider
groups.insert(groups.index(ai) + 1, selector) if selectors.empty?
config['profile'] ||= {}
config['profile']['store-selected'] = true
config['find-process-mode'] = 'off' if config['find-process-mode'] == false

rules = rules.reject { |rule| owned.include?(rule) }
# The stock legacy provider also matched this shared analytics host. Keep
# its old AI routing while excluding it from the new Claude-only controls.
fathom = 'DOMAIN,cdn.usefathom.com,AI'
rules = rules.filter_map do |rule|
  next rule unless rule == old_route
  next unless legacy && !rules.include?(fathom)

  legacy = false
  fathom
end
# Keep the established QUIC and explicit OpenAI/Google prefix. The GitHub
# helper runs next and places its own block before this one.
prefix = rules.take_while do |rule|
  rule.start_with?('AND,((NETWORK,UDP),(DST-PORT,443),') ||
    rule.match?(/\ADOMAIN-SUFFIX,[^,]+,(?:AI|Google)\z/)
end
config['rules'] = prefix + owned + rules.drop(prefix.size)

stat = File.stat(path)
temporary = "#{path}.claude-policy.#{$$}"
begin
  File.open(temporary, File::WRONLY | File::CREAT | File::EXCL, stat.mode & 0o777) do |file|
    file.write(YAML.dump(config))
    file.flush
    file.fsync
  end
  File.chown(stat.uid, stat.gid, temporary)
  File.rename(temporary, path)
ensure
  File.unlink(temporary) if File.exist?(temporary)
end
