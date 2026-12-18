# frozen_string_literal: true

require "fileutils"
require "json"
require "minitest/autorun"
require "open3"
require "timeout"
require "tmpdir"

class VerificationTest < Minitest::Test
  SIMULATOR = File.expand_path("ios.sh", __dir__)
  PREVIEW = File.expand_path("preview.rb", __dir__)
  TARGET = "TinyHikersUITests/LaunchTests"

  def setup
    @root = Dir.mktmpdir
    @env = { "HOME" => @root, "PATH" => "#{@root}:#{ENV['PATH']}", "CI" => nil, "GITHUB_ACTIONS" => nil,
             "SIMULATOR_ID" => "one", "SIMULATOR_LOCK_TIMEOUT" => "0", "UI_TESTS" => nil }
    executable("xcrun", <<~'SH')
      case "$1 $2" in
        'simctl list')
          state=Shutdown
          if test -f "$HOME/one"; then state=Booted; fi
          echo '{"devices":{"test.iOS-18":[{"name":"iPhone","udid":"one","state":"'"$state"'"},{"name":"iPhone","udid":"two","state":"Booted"}]}}'
          ;;
        'simctl boot') touch "$HOME/$3";;
        'simctl bootstatus') exit "${BOOT_STATUS:-0}";;
        'simctl shutdown') echo "$3" >> "$HOME/stopped"; rm "$HOME/$3";;
        'simctl get_app_container') echo "$HOME";;
        'xcresulttool get') cat "$HOME/results";;
        *) exit 3;;
      esac
    SH
    executable("xcodebuild", <<~'SH')
      echo "$*" > args
      echo "$*" >> builds
      if test -n "${HOLD:-}"; then
        echo $$ > ready
        exec sleep 30
      fi
      if test -n "${HISTORY:-}"; then
        echo '{}' > "$HISTORY"
        # Place the new history beyond the current filesystem clock tick.
        ruby -rfileutils -e 'FileUtils.touch(ARGV.fetch(0), mtime: Time.now + 1)' "$HISTORY"
      fi
      exit "${RESULT:-0}"
    SH
    required_tests(@root)
    results("testOne", "testTwo")
  end

  def required_tests(dir)
    FileUtils.mkdir_p("#{dir}/App/UITests")
    File.write("#{dir}/App/UITests/required.txt", "#{TARGET}/testOne\n#{TARGET}/testTwo\n")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def executable(path, code)
    target = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(target))
    File.write(target, "#!/bin/sh\nset -eu\n" + code)
    File.chmod(0o700, target)
    target
  end

  def results(*names)
    cases = names.map do |name|
      %({"nodeType":"Test Case","result":"Passed","nodeIdentifierURL":"test://example/#{TARGET}/#{name}"})
    end
    File.write("#{@root}/results", %({"testNodes":[{"children":[#{cases.join(',')}]}]}))
  end

  def run_sim(env = {}, dir = @root)
    output, status = Open3.capture2e(@env.merge(env), "sh", SIMULATOR, "simulator", chdir: dir)
    @output = output
    status.exitstatus
  end

  def test_selection_and_full_ci
    selection = { "UI_TESTS" => "#{TARGET}/testOne #{TARGET}/testTwo" }
    assert_equal 0, run_sim(selection), @output
    assert_equal selection["UI_TESTS"].split, File.read("#{@root}/args").scan(/-only-testing:(\S+)/).flatten
    assert_equal 0, run_sim(selection.merge("CI" => "true")), @output
    refute_includes File.read("#{@root}/args"), "-only-testing"
    assert_equal 0, run_sim(selection.merge("GITHUB_ACTIONS" => "true")), @output
    refute_includes File.read("#{@root}/args"), "-only-testing"
    assert_equal 0, run_sim, @output
    refute_includes File.read("#{@root}/args"), "-only-testing"
    results("testOne")
    refute_equal 0, run_sim(selection)
    assert_includes @output, "testTwo"
    File.write("#{@root}/results", File.read("#{@root}/results").sub("Passed", "Skipped"))
    refute_equal 0, run_sim("UI_TESTS" => "#{TARGET}/testOne")
    assert_includes @output, "Skipped"
    results
    refute_equal 0, run_sim
    refute_equal 0, run_sim("UI_TESTS" => "")
    refute_equal 0, run_sim("SIMULATOR_LOCK_TIMEOUT" => "-1")
  end

  def test_failed_start_only_shuts_down_owned_device
    assert_equal 42, run_sim("BOOT_STATUS" => "42")
    assert_equal ["one"], File.readlines("#{@root}/stopped", chomp: true)
    refute File.exist?("#{@root}/args")
    assert_equal 42, run_sim("SIMULATOR_ID" => "two", "BOOT_STATUS" => "42")
    assert_equal ["one"], File.readlines("#{@root}/stopped", chomp: true)
  end

  def test_a_partial_run_cannot_pass_as_the_full_suite
    results("testOne")
    selection = { "UI_TESTS" => "#{TARGET}/testOne" }
    assert_equal 0, run_sim(selection), @output
    [{}, selection.merge("CI" => "true"), selection.merge("GITHUB_ACTIONS" => "true")].each do |env|
      refute_equal 0, run_sim(env)
      assert_includes @output, "testTwo"
    end
    File.write("#{@root}/App/UITests/required.txt", "")
    refute_equal 0, run_sim
  end

  def run_device(action, env = {})
    executable("codesign", <<~'SH')
      test "$1" = --verify
      case "$*" in *--deep*--strict*) ;; *) exit 1 ;; esac
      case "${SIGNATURE:-valid}" in
        invalid) exit 1 ;;
        stale) grep -q ' clean build$' args ;;
      esac
    SH
    executable("xcrun", 'if test "$1" = devicectl; then echo "$*" >> "$HOME/device-commands"; fi')
    @output, status = Open3.capture2e(@env.merge("DEVICE_ID" => "test-phone").merge(env),
                                     "sh", SIMULATOR, action, chdir: @root)
    status.success?
  end

  def test_device_keeps_debug_build
    assert run_device("device"), @output
    assert_includes File.read("#{@root}/args"), "-configuration Debug"
    assert_includes File.read("#{@root}/device-commands"), ".build/derived/device/Build/Products/Debug-iphoneos/"
  end

  def published_candidate
    executable("git", <<~'SH')
      case "$1" in
        symbolic-ref)
          if test -f switched; then echo release/other; else echo "${BRANCH:-release/test}"; fi ;;
        status) test ! -e dirty || echo " M App/Application.xcconfig" ;;
        rev-parse) echo abc123 ;;
        ls-remote)
          printf '%s\t%s\n' "${REMOTE:-abc123}" "$4" ;;
        *) exit 2 ;;
      esac
    SH
  end

  def test_invalid_signature_prevents_installation
    published_candidate
    refute run_device("device-release", "SIGNATURE" => "invalid")
    assert_equal 2, File.readlines("#{@root}/builds").length
    refute run_device("device", "SIGNATURE" => "invalid")
    assert_equal 3, File.readlines("#{@root}/builds").length
    refute File.exist?("#{@root}/device-commands")
  end

  def test_stale_release_is_rebuilt_once_before_installation
    published_candidate
    assert run_device("device-release", "SIGNATURE" => "stale"), @output
    builds = File.readlines("#{@root}/builds")
    assert_equal 2, builds.length
    assert_includes builds.last, "-derivedDataPath .build/derived/device-release"
    assert_includes builds.last, " clean build"
    assert_equal 2, File.readlines("#{@root}/device-commands").length
  end

  def test_candidate_branch_cannot_change_during_the_build
    published_candidate
    refute run_device("device-release", "HISTORY" => "#{@root}/switched")
    refute File.exist?("#{@root}/device-commands")
  end

  def test_device_release_checks_the_published_candidate_before_installing
    published_candidate
    action = "device-release"
    refute run_device(action, "BRANCH" => "develop")
    refute run_device(action, "BRANCH" => "release/one/two")
    refute run_device(action, "REMOTE" => "outdated")
    refute File.exist?("#{@root}/args")
    refute run_device(action, "RESULT" => "1")
    refute run_device(action, "HISTORY" => "#{@root}/dirty")
    assert_includes @output, "未コミット"
    refute File.exist?("#{@root}/device-commands")

    File.delete("#{@root}/dirty")
    assert run_device(action), @output
    assert_includes @output, "release/test (abc123)"
    args = File.read("#{@root}/args")
    assert_includes args, "-configuration Release"
    assert_includes args, "-allowProvisioningUpdates"
    refute_includes args, "CODE_SIGNING_ALLOWED=NO"
    commands = File.readlines("#{@root}/device-commands", chomp: true)
    assert_equal ["devicectl device install app --device test-phone .build/derived/device-release/Build/Products/Release-iphoneos/TinyHikers.app",
                  "devicectl device process launch --device test-phone com.satter0827.TinyHikers"], commands
  end

  def diagnostic_event
    { time: Time.now.to_i * 1000, version: "1.0", build: "5", platform: "mac", os: "15.2.1",
      session: "11111111-1111-1111-1111-111111111111", operation: "22222222-2222-2222-2222-222222222222",
      sequence: 1, elapsedMs: 0, level: "notice", event: "sample", details: { sample: "Dogs", seed: 2**64 - 1 } }
  end

  def diagnose_mac(text)
    history = "#{@root}/Library/Application Support/com.satter0827.TinyHikers/Diagnostics/events.jsonl"
    FileUtils.mkdir_p(File.dirname(history))
    File.write(history, text)
    @output, status = Open3.capture2e(@env, RbConfig.ruby, File.expand_path("diagnose.rb", __dir__), "mac", chdir: @root)
    status.success?
  end

  def test_diagnostics_exclude_expired_and_unexpected_data
    event = diagnostic_event
    expired = event.merge(time: (Time.now.to_i - 8 * 86_400) * 1000, sequence: 0)
    extra = event.merge(path: "secret.jpg", details: event[:details].merge(original: "secret.png"))
    assert diagnose_mac([expired, extra].map { |item| JSON.generate(item) + "\n" }.join), @output
    report = Dir["#{@root}/.build/runs/*/diagnostics/mac.json"].fetch(0).delete_suffix(".json")
    rows = JSON.parse(File.read("#{report}.json"))
    assert_equal [1], rows.map { |e| e.fetch("sequence") }
    assert_equal 2**64 - 1, rows.first.fetch("details").fetch("seed")
    refute_includes JSON.generate(rows), "secret"
    refute_includes @output, "secret"
    timeline = File.read("#{report}.txt")
    %w[version=1.0 build=5 platform=mac os=15.2.1].each { |field| assert_includes timeline, field }
  end

  def test_diagnostics_reject_free_text_in_categorical_fields
    valid = diagnostic_event
    invalid = %i[event level platform reason domain].map { |key| valid.merge(key => "PrivateText") }
    invalid += %i[kind action sample trigger returnStyle].map do |key|
      valid.merge(details: { key => "PrivateText" })
    end
    invalid << valid.merge(event: true)
    lines = [valid, *invalid].map { |row| JSON.generate(row) }
    assert diagnose_mac(lines.join("\n")), @output
    report = Dir["#{@root}/.build/runs/*/diagnostics/mac.json"].fetch(0)
    assert_equal [JSON.parse(JSON.generate(valid))], JSON.parse(File.read(report))
    refute_includes @output, "PrivateText"
  end

  def test_diagnostics_preserve_valid_records_and_do_not_reuse_old_reports
    valid = JSON.generate(diagnostic_event)
    assert diagnose_mac("secret.jpg\n" + valid), @output
    refute_includes @output, "secret"
    assert_includes @output, "sample"
    previous = Dir["#{@root}/.build/runs/*/diagnostics/mac.*"]
    refute diagnose_mac("")
    assert_equal previous, Dir["#{@root}/.build/runs/*/diagnostics/mac.*"]
    refute_includes @output, "sample"
  end

  def test_diagnostics_only_use_the_specified_run
    @env["RUN_ID"] = "20260101-120000-aabbccddee"
    base = "#{@root}/.build/runs/#{@env["RUN_ID"]}/ui"
    FileUtils.mkdir_p("#{base}.xcresult")
    FileUtils.touch("#{base}.xcresult/Info.plist")
    event = diagnostic_event
    start = event.fetch(:time) / 1000.0
    summary = { result: "Passed", testFailures: [], startTime: start, finishTime: start + 30 }
    File.write("#{@root}/results", JSON.generate(summary))
    FileUtils.mkdir_p("#{@root}/.build/runs/other")
    File.write("#{@root}/.build/runs/other/unit.log", "unrelated failure\n")
    diagnose = File.expand_path("diagnose.rb", __dir__)
    report = lambda do
      output, status = Open3.capture2e(@env, RbConfig.ruby, diagnose, "test", chdir: @root)
      assert status.success?, output
      JSON.parse(File.read("#{File.dirname(base)}/diagnostics/test.json"))
    end
    refute report.call.key?("events")
    # An app launch also restores the previous session, possibly from a different test run.
    earlier = event.merge(time: event[:time] - 1)
    later = event.merge(time: event[:time] + 30_001)
    rows = [earlier, event, later].map { |item| JSON.generate(item) }
    File.write("#{base}.jsonl", rows.join("\n") + "\npartial")
    assert_equal [event[:time]], report.call.fetch("events").map { |e| e.fetch("time") }
    File.write("#{base}.jsonl", rows.first + "\n")
    refute report.call.key?("events")
  end

  def test_history_and_failure
    history = "#{@root}/Library/Application Support/com.satter0827.TinyHikers/UITestDiagnostics/events.jsonl"
    FileUtils.mkdir_p(File.dirname(history))
    assert_equal 65, run_sim("RESULT" => "65", "HISTORY" => history), @output
    assert_equal ["one"], File.readlines("#{@root}/stopped", chomp: true)
    trace = Dir["#{@root}/.build/runs/*/ui.jsonl"].fetch(0)
    assert_equal "{}\n", File.read(trace)
    assert_equal 0o600, File.stat(trace).mode & 0o777
    FileUtils.touch(history, mtime: Time.at(0))
    FileUtils.touch("#{@root}/one")
    assert_equal 0, run_sim, @output
    assert File.exist?("#{@root}/one")
    assert_equal 1, Dir["#{@root}/.build/runs/*/ui.jsonl"].length
  end

  def interrupt_after_start(command, env, signal)
    pid = Process.spawn(@env.merge(env), *command, chdir: @root)
    Timeout.timeout(10) { sleep 0.02 until File.size?("#{@root}/ready") }
    yield if block_given?
    Process.kill(signal, pid)
    status = Timeout.timeout(10) { Process.wait2(pid).last }
    pid = nil
    assert_equal 128 + Signal.list.fetch(signal), status.exitstatus
    File.read("#{@root}/ready").split.each do |id|
      assert_raises(Errno::ESRCH) { Process.kill(0, Integer(id)) }
    end
  ensure
    if pid
      begin
        Process.kill("TERM", pid)
      rescue Errno::ESRCH
        # The child has already exited.
      end
      Process.wait(pid)
    end
  end

  def test_cross_checkout_lock_and_interruption
    other = "#{@root}/other"
    Dir.mkdir(other)
    required_tests(other)
    interrupt_after_start(["sh", SIMULATOR, "simulator"], { "HOLD" => "1" }, "TERM") do
      refute_equal 0, run_sim({}, other)
      assert_includes @output, "使用中"
      refute File.exist?("#{other}/args")
      assert_equal 0, run_sim({ "SIMULATOR_ID" => "two" }, other), @output
    end
    assert_equal ["one"], File.readlines("#{@root}/stopped", chomp: true)
    assert_equal 0, run_sim, @output
  end

  def test_preview_interrupt
    executable(".build/products/debug/フォトコトコ.app/Contents/MacOS/TinyHikersPreview", 'exec sleep 30')
    check = executable("check", 'echo "$PREVIEW_PID $$" > ready; exec sleep 30')
    interrupt_after_start([RbConfig.ruby, PREVIEW], { "PREVIEW_CHECK" => check }, "INT")
  end

  def test_preview_lifetime
    executable(".build/products/debug/フォトコトコ.app/Contents/MacOS/TinyHikersPreview", 'exec sleep 30')
    check = executable("check", 'echo "$PREVIEW_PID" > child; kill -0 "$PREVIEW_PID"; exit "$RESULT"')
    %w[0 7].each do |expected|
      env = @env.merge("PREVIEW_CHECK" => check, "RESULT" => expected)
      log, status = Open3.capture2e(env, RbConfig.ruby, PREVIEW, chdir: @root)
      assert_equal expected.to_i, status.exitstatus, log
      assert_raises(Errno::ESRCH) { Process.kill(0, Integer(File.read("#{@root}/child"))) }
    end
  end
end
