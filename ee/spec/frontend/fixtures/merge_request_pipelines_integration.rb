# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Merge request pipelines tab Integration (GraphQL fixtures)', type: :request,
  feature_category: :continuous_integration do
  include GraphqlHelpers
  include JavaScriptFixturesHelpers

  let_it_be(:user) { create(:user, :with_namespace) }
  let_it_be(:group) { create(:group, path: 'merge-request-pipelines-group') }
  let_it_be(:project, freeze: false) do
    create(:project, :repository, group: group, path: 'merge-request-pipelines-project', maintainers: user)
  end

  let_it_be(:merge_request, freeze: false) do
    create(:merge_request, source_project: project, target_project: project,
      source_branch: 'feature', target_branch: 'master')
  end

  let_it_be(:pipeline) do
    create(:ci_pipeline, :success, project: project, ref: merge_request.source_branch,
      sha: merge_request.diff_head_sha, head_pipeline_of: merge_request)
  end

  let_it_be(:test_stage) { create(:ci_stage, pipeline: pipeline, name: 'test', position: 0, status: 'success') }
  let_it_be(:deploy_stage) { create(:ci_stage, pipeline: pipeline, name: 'deploy', position: 1, status: 'manual') }
  let_it_be(:job) { create(:ci_build, :success, name: 'job2', ci_stage: test_stage, pipeline: pipeline) }
  let_it_be(:manual_job) { create(:ci_build, :manual, name: 'job1', ci_stage: deploy_stage, pipeline: pipeline) }
  let_it_be(:downstream_pipelines) { create_list(:ci_pipeline, 4, :success, child_of: pipeline) }

  let_it_be(:merged_result_merge_request) do
    create(:merge_request, source_project: project, target_project: project,
      source_branch: 'markdown', target_branch: 'master')
  end

  let_it_be(:merged_result_pipeline) do
    create(:ci_pipeline, :merged_result_pipeline, :success, merge_request: merged_result_merge_request,
      sha: project.commit.sha)
  end

  let_it_be(:merged_result_stage) do
    create(:ci_stage, pipeline: merged_result_pipeline, name: 'test', position: 0, status: 'success')
  end

  let_it_be(:merged_result_job) do
    create(:ci_build, :success, name: 'test', ci_stage: merged_result_stage, pipeline: merged_result_pipeline)
  end

  let_it_be(:empty_merge_request) do
    create(:merge_request, source_project: project, target_project: project,
      source_branch: 'fix', target_branch: 'master')
  end

  base_output_path = 'graphql/ci/merge_request_pipelines/integration/'
  page_output_path = 'ci/merge_request_pipelines/integration/'

  before do
    sign_in(user)
  end

  def run_graphql(file, variables)
    query = get_graphql_query_as_string("ci/merge_requests/graphql/queries/#{file}")
    post_graphql(query, current_user: user, variables: variables)

    expect_graphql_errors_to_be_empty
  end

  def run_mr_graphql(file, mr, variables = {})
    run_graphql(file, { fullPath: project.full_path, mergeRequestIid: mr.iid.to_s }.merge(variables))
  end

  def pipeline_nodes
    graphql_data_at(:project, :merge_request, :pipelines, :nodes)
  end

  describe 'page data' do
    {
      'page' => :merge_request,
      'page_merged_result' => :merged_result_merge_request,
      'page_empty' => :empty_merge_request
    }.each do |fixture_name, merge_request_name|
      context "for #{merge_request_name}" do
        let(:page_merge_request) { public_send(merge_request_name) }

        it "#{page_output_path}#{fixture_name}.html" do
          get project_merge_request_path(project, page_merge_request)

          expect(response).to have_gitlab_http_status(:ok)
          expect(response.body).to include('id="commit-pipeline-table-view"')
        end

        it "#{page_output_path}#{fixture_name}_widget.json" do
          get project_merge_request_path(project, page_merge_request, format: :json, serializer: 'widget')

          expect(json_response).to include(
            'iid' => page_merge_request.iid,
            'merge_request_path' => project_merge_request_path(project, page_merge_request),
            'can_create_pipeline_in_target_project' => true,
            'source_project_full_path' => project.full_path,
            'target_project_full_path' => project.full_path
          )
        end
      end
    end
  end

  describe 'merge request with a branch pipeline' do
    it "#{base_output_path}get_merge_request_pipelines.query.graphql.json" do
      run_mr_graphql('get_merge_request_pipelines.query.graphql', merge_request, first: 15)

      expect(pipeline_nodes).to contain_exactly(a_hash_including(
        'id' => pipeline.to_global_id.to_s,
        'detailedStatus' => a_hash_including('text' => 'Passed'),
        'mergeRequestEventType' => nil,
        'hasManualActions' => true
      ))
      expect(pipeline_nodes.first.dig('stages', 'nodes').map { |stage| stage.dig('detailedStatus', 'text') })
        .to eq(%w[Passed Manual])
    end

    it "#{base_output_path}get_pipelines_downstream.query.graphql.json" do
      run_mr_graphql('get_pipelines_downstream.query.graphql', merge_request, ids: [pipeline.to_global_id.to_s])

      expect(pipeline_nodes.first['downstream']).to include('count' => 4, 'nodes' => have_attributes(size: 3))
    end

    it "#{base_output_path}get_pipeline_creation_requests.query.graphql.json" do
      run_mr_graphql('get_pipeline_creation_requests.query.graphql', merge_request)

      expect(graphql_data_at(:project, :merge_request, :pipeline_creation_requests)).to eq([])
    end
  end

  describe 'merge request with a merged results pipeline' do
    it "#{base_output_path}get_merge_request_pipelines_merged_result.query.graphql.json" do
      run_mr_graphql('get_merge_request_pipelines.query.graphql', merged_result_merge_request, first: 15)

      expect(pipeline_nodes).to contain_exactly(a_hash_including(
        'detailedStatus' => a_hash_including('text' => 'Passed'),
        'mergeRequestEventType' => 'MERGED_RESULT'
      ))
    end
  end

  describe 'merge request without pipelines' do
    it "#{base_output_path}get_merge_request_pipelines_empty.query.graphql.json" do
      run_mr_graphql('get_merge_request_pipelines.query.graphql', empty_merge_request, first: 15)

      expect(graphql_data_at(:project, :merge_request, :pipelines)).to include('count' => 0, 'nodes' => [])
    end
  end
end
