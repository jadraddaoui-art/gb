# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Merge request notes Integration (REST fixtures)', type: :request, feature_category: :code_review_workflow do
  include JavaScriptFixturesHelpers

  let_it_be(:project) { create(:project, :repository) }
  let_it_be(:user) { create(:user, :with_namespace, maintainer_of: project) }
  let_it_be(:merge_request) { create(:merge_request, source_project: project) }
  # Authored by someone else, so the recorded can_edit comes from the maintainer role.
  let_it_be(:note) { create(:note_on_merge_request, noteable: merge_request, project: project) }
  let_it_be(:diff_note) { create(:diff_note_on_merge_request, noteable: merge_request, project: project) }

  before do
    sign_in(user)
  end

  it 'merge_request_notes/integration/discussions.json' do
    get discussions_project_merge_request_path(project, merge_request, format: :json)

    expect(response).to have_gitlab_http_status(:ok)
    expect(json_response.flat_map { |discussion| discussion['notes'] })
      .to contain_exactly(recorded_note(note), recorded_note(diff_note))
  end

  context 'with a resolved diff thread' do
    let_it_be(:resolved_note) do
      create(:diff_note_on_merge_request, noteable: merge_request, project: project,
        note: "| Markdown | Table |\n|-------|---------|\n| first | second |")
    end

    before_all do
      resolved_note.discussion.resolve!(user)
    end

    it 'merge_request_notes/integration/discussions_resolved.json' do
      get discussions_project_merge_request_path(project, merge_request, format: :json)

      discussion = json_response.find { |discussion| discussion['id'] == resolved_note.discussion_id }

      # Collapsed, so the page loads the diff lines only when the thread is expanded.
      expect(discussion).to include('resolved' => true, 'expanded' => false)
      expect(discussion['truncated_diff_lines_path']).to be_present
      expect(discussion).not_to have_key('truncated_diff_lines')
      expect(discussion['notes'].first['note_html']).to include('<table')
    end

    it 'merge_request_notes/integration/discussion_diff_lines.json' do
      get project_discussion_path(project, 'merge_requests', merge_request, resolved_note.discussion_id)

      expect(response).to have_gitlab_http_status(:ok)
      expect(json_response['truncated_diff_lines']).to be_present
    end
  end

  context 'with a suggestion' do
    let_it_be(:suggestion_note) do
      create(:diff_note_on_merge_request, noteable: merge_request, project: project,
        note: "```suggestion\n# change to a comment\n```")
    end

    before_all do
      create(:suggestion, :content_from_repo, note: suggestion_note, to_content: "# change to a comment\n")
    end

    it 'merge_request_notes/integration/discussions_with_suggestion.json' do
      get discussions_project_merge_request_path(project, merge_request, format: :json)

      recorded = json_response.flat_map { |discussion| discussion['notes'] }
        .find { |note| note['id'] == suggestion_note.id.to_s }

      expect(recorded['note_html']).to include('js-render-suggestion')
      expect(recorded['suggestions']).to contain_exactly(
        a_hash_including('appliable' => true, 'current_user' => { 'can_apply' => true })
      )
    end
  end

  # The #js-vue-mr-discussions dataset as the MR page renders it, keyed like `el.dataset`.
  describe 'discussions root dataset' do
    let(:response) do
      get project_merge_request_path(project, merge_request)

      attributes = Nokogiri::HTML(integration_session.response.body).at_css('#js-vue-mr-discussions').attributes
      data_attributes = attributes.select { |name, _| name.start_with?('data-') }

      data_attributes.to_h do |name, attr|
        [name.delete_prefix('data-').underscore.camelize(:lower), attr.value]
      end.to_json
    end

    it 'merge_request_notes/integration/discussions_root_dataset.json' do
      expect(response).to include('notesData', 'currentUserData', 'reportAbusePath', 'endpointMetadata')

      noteable_data = Gitlab::Json::SafeParser.parse(Gitlab::Json::SafeParser.parse(response)['noteableData'])

      expect(noteable_data).to include('state' => 'opened')
      expect(noteable_data['current_user']).to include('can_update' => true, 'can_create_note' => true)
    end

    context 'when the merge request is closed' do
      before do
        MergeRequest.find(merge_request.id).close!
      end

      it 'merge_request_notes/integration/discussions_root_dataset_closed.json' do
        noteable_data = Gitlab::Json::SafeParser.parse(Gitlab::Json::SafeParser.parse(response)['noteableData'])

        expect(noteable_data).to include('state' => 'closed')
        expect(noteable_data['current_user']).to include('can_update' => true)
      end
    end
  end

  private

  # The fields reportable_note_spec.js reads. A shape change fails here instead of
  # passing the Jest spec against a stale fixture.
  def recorded_note(note)
    a_hash_including(
      'id' => note.id.to_s,
      'author' => a_hash_including('id' => note.author.id),
      'noteable_note_url' => Gitlab::UrlBuilder.build(note),
      'current_user' => a_hash_including('can_edit' => true)
    )
  end
end
