# frozen_string_literal: true

# Own only direct children of this validation run. Defer interruption until a
# spawn/boot has returned so cleanup knows exactly what the run acquired.
module Verification
  POLL = 0.1
  STOP_GRACE = 5
  module_function

  def handle_signals
    %w[INT TERM HUP].each do |signal|
      Signal.trap(signal) { |number| @signal ||= number }
    end
  end

  def check_interrupt
    exit(128 + @signal) if @signal
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def stop(pid)
    return if Process.waitpid(pid, Process::WNOHANG)

    Process.kill("TERM", pid)
    deadline = now + STOP_GRACE
    until Process.waitpid(pid, Process::WNOHANG)
      if now >= deadline
        Process.kill("KILL", pid)
        Process.waitpid(pid)
        break
      end
      sleep POLL
    end
  rescue Errno::ESRCH, Errno::ECHILD
    # The child finished during cleanup.
  end

  def run(*args)
    check_interrupt
    pid = Process.spawn(*args)
    loop do
      check_interrupt
      _, status = Process.waitpid2(pid, Process::WNOHANG)
      if status
        pid = nil
        return status.exitstatus || 128 + status.termsig
      end
      sleep POLL
    end
  ensure
    stop(pid) if pid
  end
end
