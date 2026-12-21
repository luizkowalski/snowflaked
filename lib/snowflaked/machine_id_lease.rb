# frozen_string_literal: true

module Snowflaked
  module MachineIdLease
    LOCK_NAMESPACE = 0x536E6F77 << 32

    class << self
      def enable
        @enabled = true # audition:disable class-level-state
      end

      def enabled?
        @enabled
      end

      def acquire
        @connection = connect # audition:disable class-level-state

        (0..MAX_MACHINE_ID).to_a.shuffle.find { |id| @connection.get_advisory_lock(LOCK_NAMESPACE + id) } ||
          raise(ConfigurationError, "all #{MAX_MACHINE_ID + 1} machine IDs are in use")
      end

      private

      def connect
        ActiveRecord::Base.connection_db_config.new_connection.tap do |connection|
          raise ConfigurationError, "machine ID leases need a database with advisory locks" unless connection.advisory_locks_enabled?

          ActiveSupport::ForkTracker.after_fork { connection.discard! }
        end
      end
    end
  end
end
