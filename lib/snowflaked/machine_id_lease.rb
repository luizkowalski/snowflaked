# frozen_string_literal: true

module Snowflaked
  module MachineIdLease
    LOCK_NAMESPACE = 0x536E6F77 << 32
    CONNECTION_NAME = "snowflaked"

    class << self
      def acquire
        @connection = connect # audition:disable class-level-state

        (0..MAX_MACHINE_ID).to_a.shuffle.find { |id| @connection.get_advisory_lock(LOCK_NAMESPACE + id) } ||
          raise(ConfigurationError, "all #{MAX_MACHINE_ID + 1} machine IDs are in use")
      end

      private

      def connect
        db_config = primary_db_config
        config    = db_config.configuration_hash.merge(application_name: CONNECTION_NAME, connect_attrs: { program_name: CONNECTION_NAME })

        db_config.adapter_class.new(config).tap do |connection|
          raise ConfigurationError, "machine ID leases need a database with advisory locks" unless connection.advisory_locks_enabled?

          ActiveSupport::ForkTracker.after_fork { connection.discard! }
        end
      end

      def primary_db_config
        ActiveRecord::Base.connection_handler.retrieve_connection_pool(
          ActiveRecord::Base.name, role: ActiveRecord.writing_role, shard: ActiveRecord::Base.default_shard, strict: true
        ).db_config
      end
    end
  end
end
