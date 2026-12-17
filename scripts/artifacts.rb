# frozen_string_literal: true

require "fileutils"
require "securerandom"

module Artifacts
  ROOT = ".build/runs"
  module_function

  def create
    FileUtils.mkdir_p(ROOT, mode: 0o700)
    path = File.join(ROOT, "#{Time.now.utc.strftime('%Y%m%d-%H%M%S')}-#{SecureRandom.hex(5)}")
    Dir.mkdir(path, 0o700)
    path
  end

  def test_run
    if ENV.key?("RUN_ID")
      id = ENV.fetch("RUN_ID")
      abort "検査の実行IDを確認してください。" unless /\A[0-9]{8}-[0-9]{6}-[0-9a-f]{10}\z/.match?(id)
      return File.join(ROOT, id)
    end

    results = Dir["#{ROOT}/*/unit.log", "#{ROOT}/*/ui.xcresult/Info.plist"]
    newest = results.max_by { |file| File.mtime(file) }
    abort "先に make test または make simulator を実行してください。" unless newest
    File.dirname(newest.delete_suffix("/Info.plist"))
  end
end

puts Artifacts.create if $PROGRAM_NAME == __FILE__
