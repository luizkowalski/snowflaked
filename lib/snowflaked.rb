# frozen_string_literal: true

require_relative "snowflaked/version"
require_relative "snowflaked/machine_id_lease"

# Load precompiled extension for the current Ruby version
begin
  ruby_version = /(\d+\.\d+)/.match(RUBY_VERSION)
  require "snowflaked/#{ruby_version}/snowflaked"
rescue LoadError
  require "snowflaked/snowflaked"
end

require "socket"

require_relative "snowflaked/railtie" if defined?(Rails::Railtie)

module Snowflaked
  MAX_MACHINE_ID = 1023
  EPOCH_REQUIRED = "Snowflaked: set config.epoch. Use nil if your IDs came from snowflaked <= 0.2.0 " \
                   "or you set epoch = nil before. Use Time.utc(2024, 1, 1) if you started on 0.3.0 " \
                   "without setting it. Changing the epoch of existing IDs breaks their dates and order."
  INITIALIZE_LOCK = Mutex.new # audition:disable mutable-constants
  private_constant :EPOCH_REQUIRED, :INITIALIZE_LOCK

  class Error < StandardError; end
  class ConfigurationError < Error; end

  class Configuration
    attr_reader :machine_id, :epoch

    def initialize
      @machine_id = nil
      @sealed     = false
    end

    def machine_id=(value)
      raise_if_sealed!(:machine_id)

      value = checked_machine_id(value) unless value.nil? || value.is_a?(Proc)

      @machine_id           = value
      @machine_id_value     = nil
      @machine_id_value_pid = nil
    end

    def epoch=(value)
      raise_if_sealed!(:epoch)

      @epoch    = checked_epoch(value)
      @epoch_ms = nil
    end

    def seal!
      @sealed = true
    end

    def machine_id_value
      if @machine_id_value_pid != Process.pid
        @machine_id_value     = resolve_machine_id
        @machine_id_value_pid = Process.pid
      end

      @machine_id_value
    end

    def epoch_ms
      raise ConfigurationError, EPOCH_REQUIRED unless defined?(@epoch)
      return nil unless @epoch

      @epoch_ms ||= (@epoch.to_r * 1000).to_i
    end

    private

    # Resolution order: explicit config, then a lease, then env vars, then an auto fallback.
    # Explicit and env values are range-checked; the fallback is always valid.
    def resolve_machine_id
      return checked_machine_id(@machine_id.call) if @machine_id.is_a?(Proc)
      return @machine_id unless @machine_id.nil?
      return MachineIdLease.acquire if MachineIdLease.enabled?

      env = ENV["SNOWFLAKED_MACHINE_ID"] || ENV.fetch("MACHINE_ID", nil)
      return checked_machine_id(env) if env

      # String#hash is seeded per process, so this is effectively a random
      # value in 0..MAX_MACHINE_ID per process. Forked workers inherit the
      # seed but differ by pid. % keeps it in range.
      (Socket.gethostname.hash ^ Process.pid) % (MAX_MACHINE_ID + 1)
    end

    # Ensure the epoch is nil (Unix epoch) or a Time between the Unix epoch
    # and now, else raise.
    def checked_epoch(value)
      return value if value.nil? || (value.is_a?(Time) && value.to_r.between?(0, Time.now.utc.to_r))

      raise ConfigurationError, "epoch must be a Time between 1970-01-01 and now, got #{value.inspect}"
    end

    # Parse strings as base 10 and ensure the Integer fits in 0..MAX_MACHINE_ID, else raise.
    def checked_machine_id(value)
      id = value.is_a?(String) ? Integer(value, 10, exception: false) : value
      return id if id.is_a?(Integer) && id.between?(0, MAX_MACHINE_ID)

      raise ConfigurationError, "machine_id must be an integer between 0 and #{MAX_MACHINE_ID}, got #{value.inspect}"
    end

    def raise_if_sealed!(attribute)
      return unless @sealed

      raise ConfigurationError, "#{attribute} cannot be changed after Snowflaked has been configured"
    end
  end

  class << self
    # Call .configure, or generate the first ID, on the main Ractor.
    # Do this before you start any other Ractor.
    # The Configuration object must stay mutable. You can set machine_id
    # and epoch. The code also sets a new machine_id after each fork.
    # For this reason, audition cannot show that this object is safe to
    # share between Ractors.
    def configuration
      @configuration ||= Configuration.new # audition:disable class-level-state
    end

    def configure
      yield(configuration) if block_given?

      configuration.epoch_ms
      ensure_initialized! unless MachineIdLease.enabled?
      configuration
    end

    def id
      ensure_initialized!
      Native.generate
    end

    def parse(id)
      ensure_initialized!
      Native.parse(id)
    end

    def timestamp(id)
      ensure_initialized!
      seconds, milliseconds = Native.timestamp_ms(id).divmod(1000)

      if defined?(Time.zone) && Time.zone
        Time.zone.at(seconds, milliseconds * 1000, :usec)
      else
        Time.at(seconds, milliseconds * 1000, :usec).utc
      end
    end

    def machine_id(id) # rubocop:disable Rails/Delegate
      Native.machine_id(id)
    end

    def timestamp_ms(id)
      ensure_initialized!
      Native.timestamp_ms(id)
    end

    def sequence(id) # rubocop:disable Rails/Delegate
      Native.sequence(id)
    end

    private

    def ensure_initialized!
      return if Native.initialized?

      INITIALIZE_LOCK.synchronize do
        next if Native.initialized?

        config = configuration
        Native.init_generator(config.machine_id_value, config.epoch_ms)
        config.seal!
      end
    end
  end
end
