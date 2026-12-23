# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "time"
require "tmpdir"
require_relative "artifacts"

BUNDLE = "com.satter0827.TinyHikers"
File.umask(0o077)

def capture(*args)
  output, status = Open3.capture2(*args, err: File::NULL)
  abort "#{args.first} の実行に失敗しました。" unless status.success?
  output.strip
end

def history(source)
  directory = ENV["UITEST"] == "1" ? "UITestDiagnostics" : "Diagnostics"
  relative = "Library/Application Support/#{BUNDLE}/#{directory}/events.jsonl"
  case source
  when "mac"
    File.read(File.join(Dir.home, relative))
  when "simulator"
    id = ENV.fetch("SIMULATOR_ID", "booted")
    root = capture("xcrun", "simctl", "get_app_container", id, BUNDLE, "data")
    File.read(File.join(root, relative))
  when "device"
    id = ENV.fetch("DEVICE_ID") { abort "接続した開発用iPhoneのDEVICE_IDを指定してください。" }
    Dir.mktmpdir do |dir|
      path = File.join(dir, "events.jsonl")
      capture("xcrun", "devicectl", "device", "copy", "from", "--device", id,
              "--domain-type", "appDataContainer", "--domain-identifier", BUNDLE,
              "--source", relative, "--destination", path, "--quiet")
      File.read(path)
    end
  else
    abort "取得元を指定してください。"
  end
rescue Errno::ENOENT
  abort "診断履歴がありません。Debug版を起動し、検査用の履歴は UITEST=1 を指定してください。"
end

def timeline(entries)
  entries.map do |e|
    stamp = Time.at(e.fetch("time") / 1000.0).utc.iso8601(3)
    info = e.fetch("details").map { |key, value| "#{key}=#{value}" }
    [stamp, e["session"], e["sequence"], e["operation"], "+#{e['elapsedMs']}ms",
     e["level"], e["event"], e["reason"], e["domain"], e["code"], *info,
     "version=#{e['version']}", "build=#{e['build']}", "platform=#{e['platform']}", "os=#{e['os']}"].compact.join(" ")
  end
end

def test_summary(run)
  report = {}
  log = "#{run}/unit.log"
  if File.file?(log)
    report[:mac] = File.readlines(log, chomp: true).grep(/✘|error:|failed|[Ss]eed[=:]|Test run with/).map do |line|
      line.gsub(Dir.pwd + "/", "").gsub(Dir.home, "~")
    end
  end
  result = "#{run}/ui.xcresult"
  if File.file?("#{result}/Info.plist")
    raw = capture("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", result)
    summary = JSON.parse(raw)
    report[:simulator] = { bundle: result, result: summary["result"], failures: summary["testFailures"] }
    trace = result.sub(/\.xcresult\z/, ".jsonl")
    start = summary["startTime"]
    finish = summary["finishTime"]
    if File.file?(trace) && start.is_a?(Numeric) && finish.is_a?(Numeric)
      # The app keeps the previous launch, which can predate this test bundle.
      interval = (start * 1000)..(finish * 1000)
      events = parse_lines(File.read(trace)).select { |entry| interval.cover?(entry["time"]) }
      report[:events] = events.last(50) unless events.empty?
    end
  end
  abort "先に make test または make simulator を実行してください。" if report.empty?
  report
end

# The CLI reads the file directly, before the app can sanitise it on next launch.
FIELDS = %w[time version build platform os session sequence operation elapsedMs level event reason domain code].freeze
DETAILS = %w[tick actor kind related previousFloor floor action count sound share sample seed trigger delayMs returnStyle].freeze
UUID = /\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/i
CATEGORIES = JSON.parse(File.read(File.join(__dir__, "diagnostic-values.json"))).freeze

def parse_event(line)
  raw = JSON.parse(line)
  return unless raw.is_a?(Hash) && raw["details"].is_a?(Hash)
  entry = raw.slice(*FIELDS)
  return unless entry["time"].is_a?(Numeric) && entry["time"].finite? && entry["time"].between?(0, 253_402_300_799_999)
  return unless %w[session operation].all? { |key| UUID.match?(entry[key].to_s) }
  return unless %w[version build os].all? { |key| /\A[0-9.]{1,32}\z/.match?(entry[key].to_s) }
  return unless %w[sequence elapsedMs].all? { |key| entry[key].is_a?(Integer) }
  return unless %w[event level platform].all? { |key| CATEGORIES.fetch(key).include?(entry[key]) }
  return if entry.key?("code") && !entry["code"].is_a?(Integer)
  return unless entry.slice("reason", "domain").all? { |key, value| CATEGORIES.fetch(key).include?(value) }

  entry["details"] = raw["details"].slice(*DETAILS)
  return unless entry["details"].all? do |key, value|
    case key
    when "trigger" then CATEGORIES.fetch("reason").include?(value)
    when "kind", "action", "sample", "returnStyle" then CATEGORIES.fetch(key).include?(value)
    when "sound", "share" then value == true || value == false
    else value.is_a?(Integer)
    end
  end
  entry
rescue JSON::ParserError, ArgumentError
  # Parser errors may contain the original input.
  nil
end

def parse_lines(text)
  entries = text.each_line.map { |line| parse_event(line) }
  warn "読み取れない診断記録を除外しました。" if entries.compact!
  entries
end

def diagnose(source)
  abort "取得元を指定してください。" unless %w[mac simulator device test].include?(source)
  run = source == "test" ? Artifacts.test_run : Artifacts.create
  abort "検査記録がありません。" unless File.directory?(run)
  target = "#{run}/diagnostics/#{source}"
  FileUtils.mkdir_p(File.dirname(target))
  # A failed fetch must not leave a previous snapshot under the current report name.
  %w[json txt].each do |ext|
    path = "#{target}.#{ext}"
    File.rename(path, "#{target}.previous.#{ext}") if File.file?(path)
  end
  if source == "test"
    data = test_summary(run)
    summary = JSON.pretty_generate(data.reject { |key, _| key == :events })
    summary += "\n" + timeline(data.fetch(:events, [])).join("\n")
  else
    cutoff = (Time.now.to_f - 7 * 86_400) * 1000
    data = parse_lines(history(source)).select { |entry| entry["time"].between?(cutoff, Time.now.to_f * 1000) }
    abort "直近7日間の診断履歴がありません。" if data.empty?
    summary = timeline(data).join("\n")
  end
  File.write("#{target}.json", JSON.pretty_generate(data) + "\n")
  File.write("#{target}.txt", summary + "\n")
  %w[json txt].each { |ext| FileUtils.rm_f("#{target}.previous.#{ext}") }
  puts "#{target}.json / #{target}.txt"
  puts summary.lines.last(20)
end

diagnose(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
