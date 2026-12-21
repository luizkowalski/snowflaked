# frozen_string_literal: true

require_relative "test_helper"

class TestClockRollback < ActiveSupport::TestCase
  include FakeClockHelpers

  def test_raises_when_the_clock_steps_back_after_a_full_millisecond
    output = run_with_fake_clock(<<~RUBY)
      Snowflaked.configure { |config| config.epoch = Time.utc(2024, 1, 1) }

      ENV["FAKE_CLOCK_MS"] = "1800000001000"
      4096.times { Snowflaked.id }

      ENV["FAKE_CLOCK_NEXT_MS"] = "1800000000000"
      Snowflaked.id
    RUBY

    assert_match(/system clock moved backwards.*RuntimeError/, output)
  end
end
