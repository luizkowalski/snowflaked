# frozen_string_literal: true

require_relative "test_helper"

class TestRactorSafety < ActiveSupport::TestCase
  include ForkHelpers

  def test_generates_unique_ids_across_ractors_after_main_initialization
    Snowflaked.id

    ractors = Array.new(4) { Ractor.new { Array.new(250) { Snowflaked.id } } }
    all_ids = ractors.flat_map { |ractor| Ractor.select(ractor).last }

    assert_equal 1000, all_ids.size
    assert_equal 1000, all_ids.uniq.size, "Generated duplicate IDs across Ractors"
  end

  def test_reads_id_parts_inside_a_ractor
    id = Snowflaked.id

    ractor = Ractor.new(id) { |value| Snowflaked.parse(value) }
    _, parsed = Ractor.select(ractor)

    assert_equal Snowflaked.parse(id), parsed
  end

  def test_raises_when_the_first_id_after_fork_comes_from_a_non_main_ractor
    Snowflaked.id

    error, = fork_and_collect do
      ractor = Ractor.new do
        Snowflaked.id
      rescue Ractor::IsolationError => e
        e.class.name
      end

      [Ractor.select(ractor).last]
    end

    assert_equal "Ractor::IsolationError", error
  end
end

if RUBY_VERSION >= "4.0" && Rails.gem_version >= Gem::Version.new("8.2.0.alpha")
  require "active_support/testing/ractors_assertions"

  class TestRactorizedApp < ActiveSupport::TestCase
    include ActiveSupport::Testing::Isolation
    include ActiveSupport::Testing::RactorsAssertions

    def test_creates_records_in_a_ractor
      User.define_attribute_methods
      Rails.application.config.eager_load = true
      Rails.application.reload_routes_unless_loaded
      Rails.application.ractorize!

      assert_predicate on_ractor { User.create!(name: "Test").external_id }, :positive?
    end
  end
end
