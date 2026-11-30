# frozen_string_literal: true

module Workforce
  class Person < ApplicationRecord
    include Workforce::HierarchyScoped

    self.table_name = 'workforce_people'

    ignore_columns %i[manager_external_xid traversal_ids], remove_with: '19.9', remove_after: '2027-01-21'

    belongs_to :hierarchy, class_name: 'Workforce::Hierarchy', foreign_key: :workforce_hierarchy_id,
      inverse_of: :people, optional: false
    # A person outlives the user they were matched to: the foreign key nullifies on delete,
    # and being unmatched is an expected state, not an error. The row is the tenant's HR
    # record, not account data: the sync removes people who leave
    # (https://gitlab.com/gitlab-org/gitlab/-/work_items/629839), and deleting the integration
    # removes all of the tenant's people (https://gitlab.com/gitlab-org/gitlab/-/work_items/629842).
    belongs_to :user, optional: true

    has_many :unit_memberships, class_name: 'Workforce::UnitMembership', foreign_key: :workforce_person_id,
      inverse_of: :person

    validates :external_xid, presence: true
    validates :external_xid, :full_name, length: { maximum: 255 }

    scope :matched, ->(hierarchy) { in_hierarchy(hierarchy).where.not(user_id: nil) }
    scope :unmatched, ->(hierarchy) { in_hierarchy(hierarchy).where(user_id: nil) }
    scope :for_user, ->(hierarchy, user) { in_hierarchy(hierarchy).where(user_id: user) }
    scope :in_unit_subtree, ->(unit) do
      in_hierarchy(unit.workforce_hierarchy_id)
        .where(id: Workforce::UnitMembership.in_unit_subtree(unit).select(:workforce_person_id))
    end

    # The statements of a sync run. Each takes one batch and is one statement, so no transaction grows with
    # the size of the workforce.
    SYNC_BATCH_SIZE = 1_000

    # @note Batches by external_xid, so every batch uses the unique (workforce_hierarchy_id, external_xid)
    #   index and skips other tenants' rows.
    # @param hierarchy [Workforce::Hierarchy]
    # @return [Hash{String => Array(Integer, Integer)}] `external_xid => [id, user_id]`
    def self.sync_state(hierarchy)
      state = {}

      in_hierarchy(hierarchy).each_batch(of: SYNC_BATCH_SIZE, column: :external_xid) do |batch|
        batch.limit(SYNC_BATCH_SIZE).pluck(:id, :external_xid, :user_id).each do |id, xid, user_id|
          state[xid] = [id, user_id]
        end
      end

      state
    end

    # @param hierarchy [Workforce::Hierarchy]
    # @param ids [Array<Integer>] at most SYNC_BATCH_SIZE
    # @return [void]
    def self.unlink_users(hierarchy, ids)
      in_hierarchy(hierarchy).id_in(ids).update_all(user_id: nil, updated_at: Time.current)

      nil
    end

    # @note Writes only rows whose user differs, so unchanged rows send no replication event.
    #   upsert_all skips populate_sharding_key, so the tenant columns are set here.
    # @param hierarchy [Workforce::Hierarchy]
    # @param rows [Array<Hash>] at most SYNC_BATCH_SIZE, each with external_xid and user_id
    # @return [void]
    def self.upsert_changed(hierarchy, rows)
      now = Time.current
      tenant = {
        workforce_hierarchy_id: hierarchy.id, group_id: hierarchy.group_id,
        organization_id: hierarchy.organization_id, created_at: now, updated_at: now
      }

      upsert_all(
        rows.map { |row| row.merge(tenant) },
        unique_by: :index_workforce_people_on_hierarchy_id_and_external_xid,
        on_duplicate: Arel.sql(<<~SQL),
          user_id = EXCLUDED.user_id, updated_at = EXCLUDED.updated_at
          WHERE workforce_people.user_id IS DISTINCT FROM EXCLUDED.user_id
        SQL
        record_timestamps: false
      )

      nil
    end

    # @param hierarchy [Workforce::Hierarchy]
    # @param ids [Array<Integer>] at most SYNC_BATCH_SIZE
    # @return [void]
    def self.delete_ids(hierarchy, ids)
      in_hierarchy(hierarchy).id_in(ids).delete_all

      nil
    end

    def self.matched_user_ids_in_unit_subtrees(units, limit:)
      hierarchy_ids = units.map(&:workforce_hierarchy_id).uniq
      unit_ids = units.map { |unit| Workforce::Unit.subtree_of(unit) }.reduce(:or).select(:id)
      person_ids = Workforce::UnitMembership.in_hierarchy(hierarchy_ids)
        .where(workforce_unit_id: unit_ids).select(:workforce_person_id)

      in_hierarchy(hierarchy_ids).where(id: person_ids).where.not(user_id: nil)
        .distinct.limit(limit).pluck(:user_id)
    end
  end
end
