# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "securerandom"
require_relative "verification"

BUNDLE = "com.satter0827.TinyHikers"
DEFAULT_LOCK_TIMEOUT = 600
RESULTS = "build/ios/Logs/Test"
SIMCTL = %w[xcrun simctl].freeze

def read_json(*command)
  output, status = Open3.capture2(*command)
  abort "#{command.first} から検証情報を取得できませんでした。" unless status.success?
  JSON.parse(output)
end

def selected_tests
  return [] if %w[1 true].include?(ENV["CI"]) || ENV["GITHUB_ACTIONS"] == "true" || !ENV.key?("UI_TESTS")

  tests = ENV.fetch("UI_TESTS").split.uniq
  unless tests.any? && tests.all? { |id| id.match?(%r{\ATinyHikersUITests/\w+/test\w+\z}) }
    abort "UI_TESTS には TinyHikersUITests/クラス名/テスト名 を空白で区切って指定してください。"
  end
  tests
end

def devices
  runtimes = read_json(*SIMCTL, "list", "devices", "available", "-j").fetch("devices")
  runtimes.keys.grep(/\.iOS-/).sort_by { |key| key.scan(/\d+/).map(&:to_i) }.reverse.flat_map do |key|
    runtimes.fetch(key).map { |device| device.merge("runtime" => key.split(".").last) }
  end
end

def with_simulator
  timeout = ENV.fetch("SIMULATOR_LOCK_TIMEOUT", DEFAULT_LOCK_TIMEOUT.to_s)
  abort "SIMULATOR_LOCK_TIMEOUT は0以上の整数で指定してください。" unless timeout.match?(/\A\d+\z/)
  requested = ENV.fetch("SIMULATOR_ID", "")
  phone = devices.find { |d| requested.empty? ? d["name"].start_with?("iPhone") : d["udid"] == requested }
  abort "利用できるiOSシミュレータが見つかりません。" unless phone

  id = phone.fetch("udid")
  directory = File.join(Dir.home, "Library", "Caches", BUNDLE, "simulator-locks")
  FileUtils.mkdir_p(directory, mode: 0o700)
  # Keep the inode stable for waiters, even after the lock is released.
  File.open(File.join(directory, id), File::RDWR | File::CREAT, 0o600) do |lock|
    waiting = false
    deadline = Verification.now + timeout.to_i
    until lock.flock(File::LOCK_EX | File::LOCK_NB)
      Verification.check_interrupt
      remaining = deadline - Verification.now
      abort "#{phone['name']} は別の検証で使用中です。待機時間の上限（#{timeout}秒）に達しました。" if remaining <= 0
      warn "#{phone['name']} の検証が終わるまで待機します。" unless waiting
      waiting = true
      sleep [remaining, Verification::POLL].min
    end

    # The previous owner may have shut down the device while we waited.
    state = devices.find { |d| d["udid"] == id }&.fetch("state")
    puts "Simulator: #{phone['name']} (#{phone['runtime']})"
    Verification.check_interrupt
    begin
      if state == "Shutdown"
        owned = system(*SIMCTL, "boot", id)
        abort "#{phone['name']} を起動できませんでした。" unless owned
      elsif state != "Booted"
        abort "#{phone['name']} は起動または終了の途中か、利用できない状態です。"
      end
      Verification.check_interrupt
      status = Verification.run(*SIMCTL, "bootstatus", id)
      exit status unless status.zero?
      yield id
    ensure
      if owned && !system(*SIMCTL, "shutdown", id)
        warn "#{phone['name']} を終了できませんでした。"
      end
    end
  end
end

def check_results(path, tests)
  nodes = read_json("xcrun", "xcresulttool", "get", "test-results", "tests", "--path", path).fetch("testNodes")
  passed = []
  until nodes.empty?
    node = nodes.pop
    if node["nodeType"] == "Test Case"
      abort "テスト未完了 #{node['name']} (#{node['result']})" unless node["result"] == "Passed"
      passed << node.fetch("nodeIdentifierURL").split("/").last(3).join("/")
    else
      nodes.concat(node.fetch("children", []))
    end
  end
  abort "UIテストが1件も実行されませんでした。" if passed.empty?
  missing = tests - passed
  abort "未実行のUIテスト #{missing.join(', ')}" unless missing.empty?
end

def save_history(id, started, result)
  root, status = Open3.capture2(*SIMCTL, "get_app_container", id, BUNDLE, "data", err: File::NULL)
  return unless status.success?

  history = File.join(root.strip, "Library/Application Support", BUNDLE, "UITestDiagnostics/events.jsonl")
  return unless File.file?(history) && File.mtime(history) >= started

  # Use the per-run copy for concurrent runs. The diagnostics command reads the latest copy.
  copy = result.sub(/\.xcresult\z/, ".jsonl")
  File.open(copy, "wx", 0o600) { |out| IO.copy_stream(history, out) }
  File.link(copy, "#{copy}.tmp")
  File.rename("#{copy}.tmp", "build/ui-events.jsonl")
rescue SystemCallError => error
  warn "UIテストの診断履歴を保存できませんでした (#{error.class})。"
end

def simulator(args)
  tests = selected_tests
  required = tests.empty? ? File.read("App/UITests/required.txt").split : tests
  abort "必須のUIテストを1件以上指定してください。" if required.empty?
  FileUtils.mkdir_p(RESULTS)
  with_simulator do |id|
    result = File.join(RESULTS, "Test-#{Time.now.strftime('%Y%m%d-%H%M%S')}-#{SecureRandom.hex(4)}.xcresult")
    started = Time.now
    begin
      status = Verification.run("xcodebuild", *args, "-derivedDataPath", "build/simulators/#{id}",
                                "-destination", "platform=iOS Simulator,id=#{id}", "-parallel-testing-enabled", "NO",
                                "-resultBundlePath", result, *tests.map { |test| "-only-testing:#{test}" }, "test")
    ensure
      save_history(id, started, result)
    end
    exit status unless status.zero?
    check_results(result, required)
  end
  Verification.check_interrupt
end

if $PROGRAM_NAME == __FILE__
  Verification.handle_signals
  simulator(ARGV)
end
