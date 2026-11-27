#!/usr/bin/env ruby
require 'yaml'

# The stock profiles consume this local provider while LuCI downloads the
# subscription to config/Subscribe.yaml. Keep the provider on the same bytes.
profile = ARGV.fetch(0)
requested = ARGV[1].to_s
exit 0 unless requested.empty? || File.basename(requested, '.yaml') == 'Subscribe'
exit 0 unless File.file?(profile)

begin
  config = YAML.safe_load_file(profile, aliases: true)
rescue Psych::Exception
  abort 'Subscription provider sync could not parse the active profile'
end
provider = config.fetch('proxy-providers', {})['Subscribe']
exit 0 unless provider.is_a?(Hash) && provider['type'] == 'file' &&
              provider['path'] == './proxy_provider/Subscribe.yaml'

root = File.dirname(File.dirname(File.expand_path(profile)))
source = File.join(root, 'config/Subscribe.yaml')
destination = File.join(root, 'proxy_provider/Subscribe.yaml')
exit 0 unless File.file?(source)
abort 'Subscription provider sync refuses a symbolic-link destination' if File.symlink?(destination)

bytes = File.binread(source)
begin
  downloaded = YAML.safe_load(bytes, aliases: true)
rescue Psych::Exception
  abort 'Subscription provider sync could not parse the downloaded profile'
end
nodes = downloaded.is_a?(Hash) && downloaded['proxies']
abort 'Subscription provider sync requires a nonempty node list' unless nodes.is_a?(Array) && !nodes.empty?
names = nodes.map { |node| node.is_a?(Hash) && node['name'] }
abort 'Subscription provider sync found invalid or duplicate node names' unless names.all? { |name| name.is_a?(String) && !name.empty? } && names.uniq.size == names.size
exit 0 if File.file?(destination) && File.binread(destination) == bytes

stat = File.stat(destination) if File.exist?(destination)
temporary = "#{destination}.sync.#{$$}"
begin
  File.open(temporary, File::WRONLY | File::CREAT | File::EXCL, stat ? stat.mode & 0o777 : 0o600) do |file|
    file.write(bytes)
    file.flush
    file.fsync
  end
  File.chmod(stat.mode & 0o777, temporary) if stat
  File.chown(stat.uid, stat.gid, temporary) if stat
  File.rename(temporary, destination)
ensure
  File.unlink(temporary) if File.exist?(temporary)
end
puts "[Info] Subscription provider synced: #{nodes.size} nodes"
