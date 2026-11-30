# frozen_string_literal: true

module MergeRequests
  class SyncCodeOwnerApprovalRules
    include Gitlab::Utils::StrongMemoize

    AlreadyMergedError = Class.new(StandardError)

    def initialize(merge_request, params = {})
      @merge_request = merge_request
      @previous_diff = params[:previous_diff]
      @expire_unapproved_key = params[:expire_unapproved_key].presence
    end

    def execute
      return already_merged if merge_request.merged?

      rules_by_pattern_and_section = existing_rules.index_by { |rule| [rule.name, rule.section] }

      matched_rule_ids =
        code_owner_entries.filter_map do |entry|
          rule = rules_by_pattern_and_section.fetch([entry.pattern, entry.section]) do
            create_rule(entry)
          end

          if skip_duplicate_approvers?
            replace_users(rule, entry.users)
            replace_groups(rule, entry.groups)
          else
            rule.users = entry.users
            rule.groups = entry.groups
          end

          rule.role_approvers = entry.roles
          rule.approvals_required = entry.approvals_required

          # Users and groups are written when assigned, so an unchanged rule has nothing to save.
          rule.save if !skip_unchanged_saves? || rule.changed?

          rule.id
        end

      delete_outdated_code_owner_rules(matched_rule_ids)

      expire_unapproved_key! if expire_unapproved_key
    end

    private

    attr_reader :merge_request, :previous_diff, :expire_unapproved_key

    def existing_rules
      rules = merge_request.approval_rules.matching_pattern(patterns)
      rules = rules.preload_users_and_groups if skip_unchanged_saves?
      rules
    end

    def skip_unchanged_saves?
      Feature.enabled?(:code_owner_rules_sync_skip_unchanged_saves, merge_request.target_project)
    end
    strong_memoize_attr :skip_unchanged_saves?

    def skip_duplicate_approvers?
      Feature.enabled?(:code_owner_rules_sync_skip_duplicate_approvers, merge_request.target_project)
    end
    strong_memoize_attr :skip_duplicate_approvers?

    def replace_users(rule, users)
      removed = rule.users - users
      added = users - rule.users
      return if removed.empty? && added.empty?

      rows = added.map do |user|
        { approval_merge_request_rule_id: rule.id, user_id: user.id, project_id: merge_request.target_project_id }
      end

      rule.transaction do
        rule.users.delete(*removed)
        next if rows.empty?

        # A concurrent sync can insert the same user after this one read the rule.
        ApprovalMergeRequestRulesUser.insert_all(rows, unique_by: [:approval_merge_request_rule_id, :user_id])
      end

      rule.users.reset
    end

    def replace_groups(rule, groups)
      removed = rule.groups - groups
      added = groups - rule.groups
      return if removed.empty? && added.empty?

      rows = added.map { |group| { approval_merge_request_rule_id: rule.id, group_id: group.id } }

      rule.transaction do
        rule.groups.delete(*removed)
        next if rows.empty?

        # A concurrent sync can insert the same group after this one read the rule.
        ApprovalRules::ApprovalMergeRequestRulesGroup.insert_all(
          rows, unique_by: [:approval_merge_request_rule_id, :group_id]
        )
      end

      rule.groups.reset
    end

    def create_rule(entry)
      ApprovalMergeRequestRule.find_or_create_code_owner_rule(merge_request, entry)
    end

    def delete_outdated_code_owner_rules(matched_rule_ids)
      outdated_rules = merge_request.approval_rules.not_matching_id(matched_rule_ids)

      # Even a DELETE that matches nothing sends the rest of the job's reads to the primary.
      return if skip_empty_delete? && !outdated_rules.exists?

      outdated_rules.delete_all
    end

    def skip_empty_delete?
      Feature.enabled?(:code_owner_rules_sync_skip_empty_delete, merge_request.target_project)
    end

    def patterns
      @patterns ||= code_owner_entries.map(&:pattern)
    end

    def code_owner_entries
      @code_owner_entries ||= Gitlab::CodeOwners
                                .entries_for_merge_request(merge_request, merge_request_diff: previous_diff)
    end

    def already_merged
      Gitlab::ErrorTracking.track_exception(
        AlreadyMergedError.new('MR already merged before code owner approval rules were synced'),
        merge_request_id: merge_request.id,
        merge_request_iid: merge_request.iid,
        project_id: merge_request.project_id
      )
      nil
    end

    def expire_unapproved_key!
      merge_request.approval_state.expire_unapproved_key!
      GraphqlTriggers.merge_request_merge_status_updated(merge_request)
      GraphqlTriggers.merge_request_approval_state_updated(merge_request)
    end
  end
end
