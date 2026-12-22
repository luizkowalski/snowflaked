# frozen_string_literal: true

require_relative "test_helper"
require "open3"

class TestRactorize < ActiveSupport::TestCase
  SCRIPT = <<~RUBY
    require "rails"
    require "active_record/railtie"
    require "snowflaked"
    ActiveSupport::Ractors.unshareable_proc_action = :warn
    Snowflaked.configuration.machine_id = :database

    class App < Rails::Application
      config.root = "test/dummy"
      config.logger = ActiveSupport::Ractors::Logger.new(File::NULL)
      config.active_support.unshareable_proc_action = :warn
      config.before_initialize { |app| app.config.eager_load = true }
    end

    App.initialize!
    User.define_attribute_methods
    App.ractorize!
    print Ractor.new { User.create!(name: "ractor").then { |user| [user.id, user.external_id].all?(&:positive?) } }.value
  RUBY

  def test_creates_records_in_a_worker_ractor_of_a_ractorized_app
    skip "needs ractorize! (Rails main) and Ruby 4.0" unless RUBY_VERSION >= "4.0" && Rails.application.respond_to?(:ractorize!, true)

    output, errors, = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", SCRIPT)

    assert_equal "true", output, errors
  end
end
