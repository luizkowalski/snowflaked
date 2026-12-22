# frozen_string_literal: true

module Snowflaked
  module ModelExtensions
    extend ActiveSupport::Concern

    included do
      class_attribute :_snowflake_attributes, instance_accessor: false, default: [:id].freeze # audition:disable unsafe-calls
      before_create :_generate_snowflake_ids
    end

    class_methods do
      def snowflake_id(*attributes, id: true)
        attrs = attributes.map(&:to_sym)
        attrs |= [:id] if id
        self._snowflake_attributes = attrs.freeze
      end

      def _snowflake_attributes_with_columns
        _snowflake_attributes | columns.filter_map { |col| col.name.to_sym if col.comment == Snowflaked::SchemaDefinitions::COMMENT }
      end
    end

    private

    def _generate_snowflake_ids
      self.class._snowflake_attributes_with_columns.each do |attribute|
        self[attribute] = Snowflaked.id if self[attribute].blank?
      end
    end
  end
end
