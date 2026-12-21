# frozen_string_literal: true

require "snowflaked/machine_id_lease"

Puma::Plugin.create do
  def config(_dsl)
    Snowflaked::MachineIdLease.enable
  end
end
