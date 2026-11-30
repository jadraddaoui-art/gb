# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Epic work item detail', :js, feature_category: :team_planning do
  include DragTo
  include ListboxHelpers

  let_it_be_with_refind(:user) { create(:user) }

  let_it_be(:group) { create(:group, :nested, developers: user) }
  let_it_be(:label) { create(:group_label, group: group) }
  let_it_be(:label2) { create(:group_label, group: group) }
  let_it_be_with_reload(:work_item) do
    create(:work_item, :epic_with_legacy_epic, :group_level, namespace: group, labels: [label])
  end

  let(:work_items_path) { group_epic_path(group, work_item.iid) }

  context 'for signed in user' do
    let(:child_item) { create(:work_item, :epic_with_legacy_epic, namespace: group) }
    let(:linked_item) { child_item }
    let(:child_links) { [] }

    before do
      stub_licensed_features(epic_colors: true, epics: true, linked_items_epics: true,
        related_epics: true, subepics: true)
      page.current_window.resize_to(1200, 2400)
      child_links
      sign_in(user)
      visit work_items_path

      # The child items card mounts after the linked items card and pushes it down by one card,
      # which is the exact gap between their "Add" buttons, so a click aimed at the linked items
      # card before the shift reaches the child items card instead.
      find_by_testid('work-item-tree')
      find_by_testid('work-item-relationships')
    end

    # Title, todos, confidentiality and notifications on an epic are covered in epic_boards_sidebar_spec.rb.
    # Health status and time tracking are covered in work_item_detail_spec.rb and okr_spec.rb.
    it_behaves_like 'work items hierarchy', 'work-item-tree', :epic
    it_behaves_like 'work items linked items blocking relationships'
    it_behaves_like 'work items toggle status button'
    it_behaves_like 'work items assignees'
    it_behaves_like 'work items labels', 'group'
    it_behaves_like 'work items rolled up dates'

    describe 'work item hierarchy',
      quarantine: 'https://gitlab.com/gitlab-org/quality/test-failure-issues/-/issues/4998' do
      let(:child1) { create(:work_item, :epic_with_legacy_epic, namespace: group, title: 'Child 1') }
      let(:child2) { create(:work_item, :epic_with_legacy_epic, namespace: group, title: 'Child 2') }
      let(:child1a) { create(:work_item, :epic_with_legacy_epic, namespace: group, title: 'Child 1a') }

      describe 'nested children' do
        let(:child_links) do
          [
            create(:parent_link, work_item_parent: work_item, work_item: child1),
            create(:parent_link, work_item_parent: work_item, work_item: child2),
            create(:parent_link, work_item_parent: child1, work_item: child1a)
          ]
        end

        it 'can be expanded, removed, and re-added', :aggregate_failures do
          within_testid 'work-item-tree' do
            expect(page).to have_link 'Child 1'
            expect(page).to have_link 'Child 2'
            expect(page).not_to have_link 'Child 1a'

            click_button('Expand', match: :first)

            expect(page).to have_link 'Child 1'
            expect(page).to have_link 'Child 2'
            expect(page).to have_link 'Child 1a'

            within('li[data-child-title="Child 1a"]') { click_button 'Remove' }

            expect(page).not_to have_link 'Child 1a'
          end

          expect(page).to have_css('.gl-toast', text: _('Child removed'))

          click_link 'Undo', href: nil

          within_testid 'work-item-tree' do
            expect(page).to have_link 'Child 1a'
          end
        end
      end
    end
  end

  context 'without epics license' do
    before do
      stub_licensed_features(epics: false)
      sign_in(user)
      visit work_items_path
    end

    it 'shows 404' do
      expect(page).to have_content 'Page not found'
    end
  end
end
