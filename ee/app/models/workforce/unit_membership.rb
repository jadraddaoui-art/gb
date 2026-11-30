# frozen_string_literal: true

module Workforce
  class UnitMembership < ApplicationRecord
    include Workforce::HierarchyScoped

    self.table_name = 'workforce_unit_memberships'

    belongs_to :hierarchy, class_name: 'Workforce::Hierarchy', foreign_key: :workforce_hierarchy_id,
      inverse_of: :unit_memberships, optional: false
    belongs_to :person, class_name: 'Workforce::Person', foreign_key: :workforce_person_id,
      inverse_of: :unit_memberships, optional: false
    belongs_to :unit, class_name: 'Workforce::Unit', foreign_key: :workforce_unit_id,
      inverse_of: :memberships, optional: false

    # Always taken from the unit, so index_workforce_unit_memberships_on_person_id_and_unit_type
    # enforces one unit per type for each person. For writes that skip this callback, the
    # foreign key on (workforce_unit_id, unit_type) rejects a type that differs from the unit's.
    before_validation -> { self.unit_type = unit&.unit_type }

    validates :unit_type, presence: true, length: { maximum: 255 }
    validates :unit_type, uniqueness: { scope: :workforce_person_id }
    validate :person_and_unit_in_hierarchy

    scope :in_unit_subtree, ->(unit) do
      in_hierarchy(unit.workforce_hierarchy_id)
        .where(workforce_unit_id: Workforce::Unit.subtree_of(unit).select(:id))
    end

    private

    # @note The foreign keys do not stop a membership from linking two tenants.
    def person_and_unit_in_hierarchy
      return if [person, unit].compact.all? { |record| record.workforce_hierarchy_id == workforce_hierarchy_id }

      errors.add(:base, _('Person and unit must belong to the hierarchy of the membership'))
    end
  end
end
