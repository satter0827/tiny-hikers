# frozen_string_literal: true

require "json"

# Pure model code and platform integrations have different regression risks.
thresholds = { "HikersCore" => 90, "HikersRendering" => 85, "HikersMedia" => 80, "HikersUI" => 85 }
except = %w[Delivery.swift HikersView.swift Stage.swift Sound.swift].map { |name| "Sources/HikersUI/#{name}" }
files = JSON.parse(File.read(ARGV.fetch(0))).fetch("data").flat_map { |data| data.fetch("files") }
counts = files.to_h do |file|
  [File.expand_path(file.fetch("filename")), file.fetch("summary").fetch("lines")]
end
metrics = {}
Dir["Sources/**/*.swift"].each do |path|
  lines = counts.fetch(File.expand_path(path)) { abort "Missing coverage for #{path}" }
  count = lines.fetch("count")
  covered = lines.fetch("covered")
  abort "Invalid line counts for #{path}" unless count.positive? && covered.between?(0, count)
  metrics[path] = [covered, count]
end

def report(name, metrics, minimum = nil)
  abort "No code for #{name}" if metrics.empty?
  covered, count = metrics.values.transpose.map(&:sum)
  percent = covered * 100.0 / count
  puts format("%-20s %5.1f%%  %d/%d%s", name, percent, covered, count, minimum ? " (min #{minimum}%)" : "")
  !minimum || percent >= minimum
end

report("All Sources", metrics)
tested = metrics.reject { |path, _| except.include?(path) }
abort "Unclassified sources" unless tested.keys.all? { |path| thresholds.key?(path.split("/")[1]) }
results = thresholds.map do |name, minimum|
  report(name == "HikersUI" ? "Studio" : name, tested.select { |path, _| path.start_with?("Sources/#{name}/") }, minimum)
end
results << report("Combined", tested, 85)
abort "Coverage below threshold" unless results.all?
