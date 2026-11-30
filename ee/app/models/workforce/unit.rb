# frozen_string_literal: true

module Workforce
  class Unit < ApplicationRecord
    # Gives `within(traversal_ids)`, the half-open range scan served by
    # index_workforce_units_on_hierarchy_id_and_traversal_ids.
    include Namespaces::Traversal::Traversable
    include Workforce::HierarchyScoped

    self.table_name = 'workforce_units'

    belongs_to :hierarchy, class_name: 'Workforce::Hierarchy', foreign_key: :workforce_hierarchy_id,
      inverse_of: :units, optional: false

    has_many :memberships, class_name: 'Workforce::UnitMembership', foreign_key: :workforce_unit_id,
      inverse_of: :unit

    # Memberships hold a copy of the type, which a change here would leave stale.
    attr_readonly :unit_type

    validates :external_xid, :unit_type, :name, presence: true
    validates :external_xid, :parent_external_xid, :manager_external_xid, :unit_type, :name,
      length: { maximum: 255 }

    scope :ordered_by_id, -> { order(:id) }
    scope :with_unit_type, ->(unit_type) { where(unit_type: unit_type) }
    scope :including_hierarchy_group, -> { includes(hierarchy: :group) }
    scope :of_type, ->(hierarchy, unit_type) { in_hierarchy(hierarchy).with_unit_type(unit_type) }
    scope :roots, ->(hierarchy, unit_type) { of_type(hierarchy, unit_type).where(parent_external_xid: nil) }
    # Filtered by type as well as by path: nothing in the database stops a path
    # from running through a unit of another type.
    scope :subtree_of, ->(unit) do
      # A row is inserted before its own id is appended to its path, so the path can briefly be empty.
      next none if unit.traversal_ids.empty?

      of_type(unit.workforce_hierarchy_id, unit.unit_type).within(unit.traversal_ids)
    end

    scope :for_person, ->(person) do
      in_hierarchy(person.workforce_hierarchy_id)
        .where(id: Workforce::UnitMembership.in_hierarchy(person.workforce_hierarchy_id)
          .where(workforce_person_id: person).select(:workforce_unit_id))
    end
  end
end
