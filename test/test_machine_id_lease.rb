# frozen_string_literal: true

require_relative "test_helper"
require "open3"

class TestMachineIdLease < ActiveSupport::TestCase
  include ForkHelpers

  teardown { database.execute("SELECT pg_advisory_unlock_all()") }

  def test_app_boots_without_a_database_connection
    output = boot_app("print ActiveRecord.autoload?(:Base) ? :not_loaded : :loaded")

    assert_equal "not_loaded", output
  end

  def test_booted_app_leases_a_machine_id_for_the_first_id
    occupy_all_machine_ids_except(7)

    assert_equal "7", boot_app("print Snowflaked.machine_id(Snowflaked.id)")
  end

  def test_configure_without_epoch_raises_before_the_lease
    error = fork_and_collect do
      Snowflaked.instance_variable_set(:@configuration, Snowflaked::Configuration.new)
      Snowflaked.configure { |config| config.machine_id = :database }
    rescue Snowflaked::ConfigurationError => e
      e.message
    end

    assert_match(/set config\.epoch/, error)
  end

  def test_leases_a_free_machine_id_for_each_process
    occupy_all_machine_ids_except(7, 900)

    ids = fork_and_collect do
      configure_database_machine_id
      [leased_machine_id, fork_and_collect { leased_machine_id }]
    end

    assert_equal [7, 900], ids.sort
  end

  def test_exiting_child_does_not_release_the_lease_of_its_parent
    occupy_all_machine_ids_except(7)

    parent_id, still_leased = fork_and_collect do
      configure_database_machine_id
      id = leased_machine_id
      Process.wait(fork { exit })
      [id, !lock(id)]
    end

    assert_equal 7, parent_id
    assert still_leased
  end

  def test_raises_when_every_machine_id_is_leased
    occupy_all_machine_ids_except

    error = fork_and_collect do
      configure_database_machine_id
      leased_machine_id
    rescue Snowflaked::ConfigurationError => e
      e.message
    end

    assert_match(/all 1024 machine IDs are in use/, error)
  end

  private

  def boot_app(script)
    Open3.capture2e(RbConfig.ruby, "-Ilib", "-e", <<~RUBY).first
      require "./test/dummy/config/application"
      Snowflaked.configuration.machine_id = :database
      Rails.application.initialize!
      #{script}
    RUBY
  end

  def configure_database_machine_id
    Snowflaked.instance_variable_set(:@configuration, Snowflaked::Configuration.new)
    Snowflaked.configure do |config|
      config.epoch = Time.utc(2024, 1, 1)
      config.machine_id = :database
    end
  end

  def leased_machine_id
    Snowflaked.machine_id(Snowflaked.id)
  end

  def occupy_all_machine_ids_except(*free)
    ((0..Snowflaked::MAX_MACHINE_ID).to_a - free).each { |id| lock(id) }
  end

  def lock(machine_id)
    database.get_advisory_lock(Snowflaked::MachineIdLease::LOCK_NAMESPACE + machine_id)
  end

  def database
    ActiveRecord::Base.lease_connection
  end
end
