# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Ai::Catalog::FoundationalFlow::RiskClassification::Definition, feature_category: :dap_code_review do
  subject(:flow) { Ai::Catalog::FoundationalFlow.risk_classification_v1 }

  describe '#precondition' do
    it 'is blank, so the stored trigger filter alone decides' do
      expect(flow.precondition).to be_blank
    end
  end

  describe '#default_trigger_filter' do
    it 'provisions triggers that run on created and pushed merge requests only' do
      expect(flow.default_trigger_filter).to eq(
        'merge_request' => { 'rules' => [{ 'field' => 'action', 'operator' => 'in', 'value' => %w[created pushed] }] }
      )
    end

    it 'is a filter that a merge request trigger accepts' do
      flow_trigger = Ai::FlowTrigger.new(event_types: flow.triggers, filter: flow.default_trigger_filter)
      flow_trigger.validate

      expect(flow_trigger.errors[:filter]).to be_empty
    end
  end

  describe '#triggers' do
    it 'runs on merge request events only' do
      expect(flow.triggers).to contain_exactly(::Ai::FlowTrigger::EVENT_TYPES[:merge_request])
    end
  end

  describe '#supported_resource_types' do
    it 'accepts merge requests only' do
      expect(flow.supported_resource_types).to eq([::MergeRequest])
    end
  end

  it 'grants only the file and GitLab privileges its flow config needs', :aggregate_failures do
    expect(flow.agent_privileges).to eq([
      ::Ai::DuoWorkflows::Workflow::AgentPrivileges::READ_ONLY_FILES,
      ::Ai::DuoWorkflows::Workflow::AgentPrivileges::READ_ONLY_GITLAB,
      ::Ai::DuoWorkflows::Workflow::AgentPrivileges::READ_WRITE_GITLAB
    ])
  end

  describe '#resolve_flow_version_for' do
    let_it_be(:project) { create(:project) }

    subject(:resolved) { flow.resolve_flow_version_for(container: project, user: nil) }

    it 'uses flow version 1.0.0' do
      expect(resolved).to eq(
        flow_config_id: 'risk_classification',
        flow_config_schema_version: 'v1',
        flow_version: '1.0.0'
      )
    end
  end

  describe '#suppress_progress_note' do
    it 'is enabled, so the flow does not add a generic progress note' do
      expect(flow.suppress_progress_note).to be true
    end
  end

  describe '#run_on_session_created' do
    let_it_be(:project) { create(:project, :repository) }
    let_it_be_with_reload(:merge_request) { create(:merge_request, source_project: project) }

    it 'queues an assessment, so the widget can tell running from never run' do
      flow.run_on_session_created(resource: merge_request)

      assessment = merge_request.reload.risk_assessment
      expect(assessment).to be_queued
      expect(assessment.diff_sha).to eq(merge_request.diff_head_sha)
    end

    context 'when an assessment already exists' do
      let(:previous_sha) { Digest::SHA1.hexdigest('older') } # rubocop:disable Fips/SHA1 -- test data

      before do
        create(:merge_requests_risk_assessment, :complete, merge_request: merge_request, diff_sha: previous_sha)
      end

      it 'reuses the row, so the previous score stays readable until a new one lands' do
        expect { flow.run_on_session_created(resource: merge_request) }
          .not_to change { MergeRequests::RiskAssessment.count }

        assessment = merge_request.reload.risk_assessment
        expect(assessment.diff_sha).to eq(previous_sha)
        expect(assessment).to be_queued
      end
    end

    context 'when a run is already in flight' do
      let!(:assessment) { create(:merge_requests_risk_assessment, :queued, merge_request: merge_request) }

      it 'keeps the row queued for the run already in flight' do
        flow.run_on_session_created(resource: merge_request)

        expect(assessment.reload).to be_queued
      end
    end

    context 'when a submitted result is still being scored' do
      let!(:assessment) { create(:merge_requests_risk_assessment, :scoring, merge_request: merge_request) }

      it 'leaves the row to the score job' do
        expect { flow.run_on_session_created(resource: merge_request) }
          .not_to change { assessment.reload.updated_at }
      end
    end

    it 'ignores a resource that is not a merge request' do
      expect { flow.run_on_session_created(resource: create(:issue, project: project)) }
        .not_to change { MergeRequests::RiskAssessment.count }
    end
  end

  describe 'lifecycle hooks' do
    it 'fails an abandoned assessment on every way a session can end', :aggregate_failures do
      hook = Ai::Catalog::FoundationalFlow::RiskClassification::OnSessionEnded

      expect(flow.on_session_finished).to eq(hook)
      expect(flow.on_session_failed).to eq(hook)
      expect(flow.on_session_stopped).to eq(hook)
    end
  end
end
