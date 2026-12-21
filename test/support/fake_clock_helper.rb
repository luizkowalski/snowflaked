# frozen_string_literal: true

require "open3"
require "tmpdir"

module FakeClockHelpers
  PRELOAD = RUBY_PLATFORM.include?("darwin") ? "DYLD_INSERT_LIBRARIES" : "LD_PRELOAD"
  CPU_LIMIT_SECONDS = 5

  def run_with_fake_clock(script)
    skip "the fake clock is not available on Windows" if Gem.win_platform?

    Dir.mktmpdir do |dir|
      library = File.join(dir, "fake_clock.so")
      system("cc", "-shared", "-fPIC", "-o", library, File.join(__dir__, "fake_clock.c"), exception: true)

      Open3.capture2e({ PRELOAD => library }, RbConfig.ruby, "-Ilib", "-rsnowflaked", "-e", script, rlimit_cpu: CPU_LIMIT_SECONDS).first
    end
  end
end
