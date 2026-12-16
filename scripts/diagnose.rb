# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "time"
require "tmpdir"

BUNDLE = "com.satter0827.TinyHikers"
OUTPUT = "local/diagnostics"
File.umask(0o077)

def capture(*args)
  output, status = Open3.capture2(*args)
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
  abort "診断履歴がありません。対象のアプリを起動し、検査用の履歴は UITEST=1 を指定してください。"
end

def timeline(entries)
  entries.map do |e|
    stamp = Time.at(e.fetch("time") / 1000.0).utc.iso8601(3)
    info = e.fetch("details").map { |key, value| "#{key}=#{value}" }
    [stamp, e["session"][0, 8], e["sequence"], e["operation"][0, 8], "+#{e['elapsedMs']}ms",
     e["level"], e["event"], e["reason"], e["domain"], e["code"], *info].compact.join(" ")
  end
end

def test_summary
  report = {}
  log = "build/unit.log"
  if File.file?(log)
    report[:mac] = File.readlines(log, chomp: true).grep(/✘|error:|failed|[Ss]eed[=:]|Test run with/).map do |line|
      line.gsub(Dir.pwd + "/", "").gsub(Dir.home, "~")
    end
  end
  # xcresulttool changes the bundle directory timestamp when reading it.
  manifest = Dir["build/ios/Logs/Test/*.xcresult/Info.plist"].max_by { |item| File.mtime(item) }
  if manifest
    result = File.dirname(manifest)
    raw = capture("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", result)
    summary = JSON.parse(raw)
    report[:simulator] = { bundle: result, result: summary["result"], failures: summary["testFailures"] }
    trace = "build/ui-events.jsonl"
    if File.file?(trace) && File.mtime(trace) >= File.mtime(manifest) && (!File.file?("build/ui-start") || File.mtime(trace) >= File.mtime("build/ui-start"))
      report[:events] = parse_lines(File.read(trace)).last(50)
    end
  end
  abort "先に make test または make simulator を実行してください。" if report.empty?
  report
end

def parse_lines(text)
  # Ignore a partial last append if the process was interrupted.
  text.lines.select { |line| line.end_with?("\n") }.map { |line| JSON.parse(line) }
end

def diagnose(source)
  FileUtils.mkdir_p(OUTPUT)
  if source == "test"
    data = test_summary
    summary = JSON.pretty_generate(data.reject { |key, _| key == :events })
    summary += "\n" + timeline(data.fetch(:events, [])).join("\n")
  else
    data = parse_lines(history(source))
    abort "履歴が空です。" if data.empty?
    summary = timeline(data).join("\n")
  end
  target = "#{OUTPUT}/#{source}"
  File.write("#{target}.json", JSON.pretty_generate(data) + "\n")
  File.write("#{target}.txt", summary + "\n")
  puts "#{target}.json / #{target}.txt"
  puts summary.lines.last(20)
end

diagnose(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
