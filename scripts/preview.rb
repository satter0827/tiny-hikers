# frozen_string_literal: true

require_relative "verification"

Verification.handle_signals
check = ENV.fetch("PREVIEW_CHECK", "")
abort "PREVIEW_CHECK に検証用の実行ファイルを指定してください。" unless File.file?(check) && File.executable?(check)

preview = ".build/products/debug/フォトコトコ.app/Contents/MacOS/TinyHikersPreview"
begin
  pid = Process.spawn(preview, "-volatile-world")
  status = Verification.run({ "PREVIEW_PID" => pid.to_s }, [check, check])
  exit status unless status.zero?
  abort "検証中にプレビューが終了しました。" if Process.waitpid(pid, Process::WNOHANG)
ensure
  Verification.stop(pid) if pid
end
Verification.check_interrupt
