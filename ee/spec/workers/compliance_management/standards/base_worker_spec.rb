# frozen_string_literal: true

require 'spec_helper'

RSpec.describe ComplianceManagement::Standards::BaseWorker, feature_category: :compliance_management do
  let(:project_workers) do
    [
      ComplianceManagement::Standards::Gitlab::PreventApprovalByAuthorWorker,
      ComplianceManagement::Standards::Gitlab::PreventApprovalByCommitterWorker,
      ComplianceManagement::Standards::Gitlab::AtLeastTwoApprovalsWorker,
      ComplianceManagement::Standards::Gitlab::SastWorker,
      ComplianceManagement::Standards::Gitlab::DastWorker,
      ComplianceManagement::Standards::Soc2::AtLeastOneNonAuthorApprovalWorker
    ]
  end

  describe 'concurrency limit' do
    it 'limits the concurrency of every per-project standards worker' do
      expect(project_workers.map(&:configured_concurrency_limit)).to all(eq(described_class::CONCURRENCY_LIMIT))
    end

    context 'when compliance_standards_worker_concurrency_limit is disabled' do
      before do
        stub_feature_flags(compliance_standards_worker_concurrency_limit: false)
      end

      it 'does not set a concurrency limit' do
        expect(project_workers.map(&:configured_concurrency_limit)).to all(be_nil)
      end
    end
  end
end
