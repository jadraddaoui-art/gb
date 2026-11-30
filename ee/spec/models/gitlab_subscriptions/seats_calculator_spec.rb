# frozen_string_literal: true

require 'spec_helper'

RSpec.describe GitlabSubscriptions::SeatsCalculator, :click_house, :saas, feature_category: :seat_cost_management do
  let_it_be_with_reload(:organization) { create(:organization) }
  let_it_be_with_reload(:root_namespace) { create(:group, organization: organization) }
  let_it_be(:project) { create(:project, group: root_namespace) }
  let_it_be(:owner) { create(:user) }
  let_it_be(:guest) { create(:user) }
  let_it_be(:user) { create(:user) }

  before_all do
    root_namespace.add_owner(owner)
    root_namespace.add_guest(guest)
  end

  before do
    insert_users_to_click_house(User.all)
    insert_members_to_click_house(Member.all)
  end

  subject(:calculator) { described_class }

  context 'with an ultimate subscription' do
    before_all do
      subscription = create(:gitlab_subscription, :ultimate, namespace: root_namespace)
      create(:organization_gitlab_subscription, organization: organization, gitlab_subscription: subscription)
    end

    it 'gives a total seat count for a root namespace' do
      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'gives a total seat count for an organization' do
      result = calculator.execute(organization)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'does not include seats in other organizations' do
      other_org = create(:organization)
      other_root_namespace = create(:group, organization: other_org)
      other_owner = create(:user)
      member = other_root_namespace.add_owner(other_owner)
      insert_users_to_click_house([other_owner])
      insert_members_to_click_house([member])

      result = calculator.execute(organization)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'counts seats properly across multiple top level groups' do
      other_root_namespace = create(:group, organization: organization)
      member_a = other_root_namespace.add_owner(owner)
      member_b = other_root_namespace.add_guest(guest)
      member_c = root_namespace.add_developer(user)
      member_d = other_root_namespace.add_guest(user)
      insert_members_to_click_house([member_a, member_b, member_c, member_d])

      result = calculator.execute(organization)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, user.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'counts planners as planner seats' do
      member = root_namespace.add_planner(user)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [user.id],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'counts users with a billable custom role as base seats' do
      custom_role = create(:member_role, :billable, namespace: root_namespace)
      member = create(:group_member, :guest, group: root_namespace, user: user, member_role: custom_role)
      insert_member_roles_to_click_house([custom_role])
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, user.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'counts users with a non-billable custom role as free seats' do
      custom_role = create(:member_role, :non_billable, namespace: root_namespace)
      member = create(:group_member, :guest, group: root_namespace, user: user, member_role: custom_role)
      insert_member_roles_to_click_house([custom_role])
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: contain_exactly(guest.id, user.id)
      })
    end

    it 'counts minimal access based custom billable roles as free seats' do
      custom_role = create(:member_role, :billable, :minimal_access, namespace: root_namespace)
      member = create(:group_member, :minimal_access, group: root_namespace, user: user, member_role: custom_role)
      insert_member_roles_to_click_house([custom_role])
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: contain_exactly(guest.id, user.id)
      })
    end

    it 'counts users switching from a billable custom role to a non-billable standard role as free seats' do
      custom_role = create(:member_role, :billable, namespace: root_namespace)
      member = create(:group_member, :guest, group: root_namespace, user: user, member_role: custom_role)
      insert_member_roles_to_click_house([custom_role])
      insert_members_to_click_house([member])
      member.update!(member_role: nil)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: contain_exactly(guest.id, user.id)
      })
    end

    it 'uses the highest role across all memberships in the hierarchy' do
      subgroup = create(:group, parent: root_namespace)
      member = subgroup.add_developer(guest)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, guest.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: []
      })
    end

    it 'counts memberships in projects' do
      member = project.add_guest(user)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: contain_exactly(guest.id, user.id)
      })
    end

    it 'takes the highest membership for each user across projects and groups' do
      member_a = root_namespace.add_guest(user)
      member_b = project.add_planner(user)
      insert_members_to_click_house([member_a, member_b])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [user.id],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'takes the highest membership across multiple namespace hierarchies within an organization' do
      other_root_namespace = create(:group, organization: organization)
      subgroup = create(:group, parent: root_namespace)
      member_a = subgroup.add_maintainer(user)
      member_b = other_root_namespace.add_planner(user)
      insert_members_to_click_house([member_a, member_b])

      result = calculator.execute(organization)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, user.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'does not count members awaiting approval' do
      member = create(:group_member, :developer, :awaiting, group: root_namespace, user: user)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'does not count access requests' do
      member = create(:group_member, :developer, :access_request, group: root_namespace, user: user)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'counts approved access requests' do
      member = create(:group_member, :developer, :access_request, group: root_namespace, user: user)
      insert_members_to_click_house([member])
      member.accept_request(owner)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, user.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'does not count invitations' do
      member = create(:group_member, :developer, :invited, group: root_namespace)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'counts accepted invitations' do
      member = create(:group_member, :developer, :invited, group: root_namespace)
      insert_members_to_click_house([member])
      new_user = build(:user)
      member.accept_invite!(new_user)
      insert_members_to_click_house([member])
      insert_users_to_click_house([new_user])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, new_user.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'does not count users banned from the namespace' do
      member = root_namespace.add_developer(user)
      ban = create(:namespace_ban, namespace: root_namespace, user: user)
      insert_members_to_click_house([member])
      insert_namespace_bans_to_click_house([ban])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'handles bans when there are multiple top level groups in an organization' do
      other_root_namespace = create(:group, organization: organization)
      subgroup = create(:group, parent: other_root_namespace)
      member_a = root_namespace.add_planner(user)
      member_b = subgroup.add_maintainer(user)
      ban = create(:namespace_ban, namespace: other_root_namespace, user: user)
      insert_members_to_click_house([member_a, member_b])
      insert_namespace_bans_to_click_house([ban])

      result = calculator.execute(organization)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [user.id],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'does not count blocked users' do
      blocked = create(:user, :blocked)
      member = root_namespace.add_developer(blocked)
      insert_users_to_click_house([blocked])
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'does not count bot users' do
      bot = create(:user, :project_bot)
      member = root_namespace.add_developer(bot)
      insert_users_to_click_house([bot])
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'logs with a namespace' do
      allow(::ClickHouse::Client).to receive(:select).and_wrap_original do |original, *args|
        expect(::Gitlab::ApplicationContext.current['meta.feature_category']).to eq('seat_cost_management')
        expect(::Gitlab::ApplicationContext.current['meta.gl_root_namespace_id']).to eq(root_namespace.id)

        original.call(*args)
      end

      calculator.execute(root_namespace)
    end

    it 'logs with an organization' do
      allow(::ClickHouse::Client).to receive(:select).and_wrap_original do |original, *args|
        expect(::Gitlab::ApplicationContext.current['meta.feature_category']).to eq('seat_cost_management')
        expect(::Gitlab::ApplicationContext.current['meta.organization_id']).to eq(organization.id)

        original.call(*args)
      end

      calculator.execute(organization)
    end

    it 'deduplicates member rows in ClickHouse' do
      member = root_namespace.add_developer(user)
      insert_members_to_click_house([member])
      member.update!(access_level: ::Gitlab::Access::GUEST)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: contain_exactly(guest.id, user.id)
      })
    end

    it 'handles deleted member rows in ClickHouse' do
      member = root_namespace.add_developer(user)
      insert_members_to_click_house([member])
      member.destroy!
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'handles deleted namespace ban rows in ClickHouse' do
      member = root_namespace.add_developer(user)
      ban = create(:namespace_ban, namespace: root_namespace, user: user)
      insert_members_to_click_house([member])
      insert_namespace_bans_to_click_house([ban])
      ban.destroy!
      insert_namespace_bans_to_click_house([ban])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, user.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'deduplicates member role rows in ClickHouse' do
      custom_role = create(:member_role, :billable, namespace: root_namespace)
      member = create(:group_member, :guest, group: root_namespace, user: user, member_role: custom_role)
      insert_member_roles_to_click_house([custom_role])
      insert_members_to_click_house([member])
      revoked_permissions = custom_role.enabled_permissions.keys.index_with(false)
      custom_role.update!(revoked_permissions.merge(read_code: true))
      insert_member_roles_to_click_house([custom_role])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: contain_exactly(guest.id, user.id)
      })
    end

    it 'deduplicates user rows in ClickHouse' do
      new_user = create(:user)
      member = root_namespace.add_developer(new_user)
      insert_users_to_click_house([new_user])
      insert_members_to_click_house([member])
      new_user.block!
      insert_users_to_click_house([new_user])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end

    it 'handles deleted user rows in ClickHouse' do
      new_user = create(:user)
      member = root_namespace.add_developer(new_user)
      insert_users_to_click_house([new_user])
      insert_members_to_click_house([member])
      new_user.destroy!
      insert_users_to_click_house([new_user])

      result = calculator.execute(root_namespace)

      expect(result).to eq({
        base_seat_user_ids: [owner.id],
        planner_seat_user_ids: [],
        free_seat_user_ids: [guest.id]
      })
    end
  end

  context 'with a premium subscription' do
    before_all do
      subscription = create(:gitlab_subscription, :premium, namespace: root_namespace)
      create(:organization_gitlab_subscription, organization: organization, gitlab_subscription: subscription)
    end

    it 'counts guests and planners as base seats' do
      member = root_namespace.add_planner(user)
      insert_members_to_click_house([member])

      result = calculator.execute(root_namespace)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, user.id, guest.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: []
      })
    end

    it 'counts guests and planners as base seats when given an organization' do
      member = root_namespace.add_planner(user)
      insert_members_to_click_house([member])

      result = calculator.execute(organization)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, user.id, guest.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: []
      })
    end

    it 'counts minimal access as a free seat' do
      member = root_namespace.add_member(user, ::Gitlab::Access::MINIMAL_ACCESS)
      insert_members_to_click_house([member])

      result = calculator.execute(organization)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, guest.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [user.id]
      })
    end
  end

  context 'without a subscription' do
    it 'counts seats as if on a premium subscription' do
      member = root_namespace.add_member(user, ::Gitlab::Access::MINIMAL_ACCESS)
      insert_members_to_click_house([member])

      result = calculator.execute(organization)

      expect(result).to match({
        base_seat_user_ids: contain_exactly(owner.id, guest.id),
        planner_seat_user_ids: [],
        free_seat_user_ids: [user.id]
      })
    end
  end
end
