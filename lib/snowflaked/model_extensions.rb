# frozen_string_literal: true

module Snowflaked
  module ModelExtensions
    extend ActiveSupport::Concern

    included do
      self._snowflake_attributes = [:id].freeze
      before_create :_generate_snowflake_ids
    end

    class_methods do
      attr_accessor :_snowflake_attributes

      def inherited(subclass)
        super
        subclass._snowflake_attributes = _snowflake_attributes
      end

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
        next if self[attribute].present?

        self[attribute] = Snowflaked.id
      end
    end
  end
end
