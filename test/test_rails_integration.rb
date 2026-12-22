# frozen_string_literal: true

require "test_helper"

class TestRailsIntegration < ActiveSupport::TestCase
  def setup
    User.delete_all
  end

  def test_creates_table_with_snowflake_primary_key
    column = User.columns_hash["id"]

    assert_equal :integer, column.type
  end

  def test_creates_snowflake_column
    column = User.columns_hash["external_id"]

    assert_equal :integer, column.type
  end

  def test_generates_snowflake_id_on_create
    user = User.create!(name: "Test")

    assert_in_delta Time.current, Snowflaked.timestamp(user.id), 5
  end

  def test_generates_external_id_on_create
    user = User.create!(name: "Test")

    assert_predicate user.external_id, :present?
    assert_predicate user.external_id, :positive?
  end

  def test_generates_id_when_saving_without_validations
    user = User.new(name: "Test")
    user.save(validate: false)

    assert_predicate user.id, :present?
    assert_predicate user.external_id, :present?
  end

  def test_does_not_overwrite_existing_id
    existing_id = 12_345
    user = User.create!(name: "Test", external_id: existing_id)

    assert_equal existing_id, user.external_id
  end

  def test_subclass_follows_a_later_change_to_its_parent
    parent = Class.new(ApplicationRecord) { self.table_name = "users" }
    child = Class.new(parent)
    parent.snowflake_id :name

    assert_predicate child.create!.name, :present?
  end

  def test_subclass_keeps_its_own_snowflake_id
    parent = Class.new(ApplicationRecord) { self.table_name = "users" }
    child = Class.new(parent) { snowflake_id }
    parent.snowflake_id :name

    assert_nil child.create!.name
  end

  def test_generator_recognizes_snowflake_type
    require "rails/generators/generated_attribute"

    assert ActiveRecord::Base.connection.valid_type?(:snowflake), "snowflake should be a valid generator type"
  end

  def test_adapter_class_recognizes_snowflake_type
    assert ActiveRecord::Base.connection.valid_type?(:snowflake), "adapter class should recognize snowflake type"
  end

  def test_snowflake_columns_have_comment
    external_id_column = User.columns_hash["external_id"]

    assert_equal Snowflaked::SchemaDefinitions::COMMENT, external_id_column.comment
  end
end
