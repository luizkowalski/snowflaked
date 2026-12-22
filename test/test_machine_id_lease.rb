# frozen_string_literal: true

require_relative "test_helper"

class TestMachineIdLease < ActiveSupport::TestCase
  include ForkHelpers

  teardown { @occupied&.each { |id| database.release_advisory_lock(Snowflaked::MachineIdLease::LOCK_NAMESPACE + id) } }

  def test_configure_does_not_lease_a_machine_id
    occupy_all_machine_ids_except

    assert(fork_and_collect { configure_database_machine_id.present? })
  end

  def test_lease_does_not_use_the_connection_pool
    pooled = fork_and_collect do
      configure_database_machine_id
      Snowflaked.id
      ActiveRecord::Base.connection_pool.connections.size
    end

    assert_equal 0, pooled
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

  def test_leases_from_the_primary_database_when_the_first_id_is_on_another_shard
    occupy_all_machine_ids_except(7)

    id = fork_and_collect do
      configure_database_machine_id
      connect_replica_shard
      ActiveRecord::Base.connected_to(role: :reading, shard: :other) do
        ActiveRecord::Base.prohibit_shard_swapping { leased_machine_id }
      end
    end

    assert_equal 7, id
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

  def test_killed_process_releases_its_lease
    occupy_all_machine_ids_except(7)

    killed = fork_and_collect do
      configure_database_machine_id
      _, status = Process.wait2(fork { leased_machine_id && Process.kill(:KILL, Process.pid) })
      Timeout.timeout(5) { sleep 0.01 until lock(7) }
      status.signaled?
    end

    assert killed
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

  def configure_database_machine_id
    Snowflaked.instance_variable_set(:@configuration, Snowflaked::Configuration.new)
    Snowflaked.configure do |config|
      config.epoch = Time.utc(2024, 1, 1)
      config.machine_id = :database
    end
  end

  def connect_replica_shard
    other_database = ActiveRecord::Base.connection_db_config.configuration_hash.merge(database: "postgres")
    ActiveRecord::Base.connection_handler.establish_connection(other_database, role: :reading, shard: :other)
  end

  def leased_machine_id
    Snowflaked.machine_id(Snowflaked.id)
  end

  def occupy_all_machine_ids_except(*free)
    @occupied = ((0..Snowflaked::MAX_MACHINE_ID).to_a - free).select { |id| lock(id) }
  end

  def lock(machine_id)
    database.get_advisory_lock(Snowflaked::MachineIdLease::LOCK_NAMESPACE + machine_id)
  end

  def database
    ActiveRecord::Base.lease_connection
  end
end
