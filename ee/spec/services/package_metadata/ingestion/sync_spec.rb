# frozen_string_literal: true

require 'spec_helper'

RSpec.describe PackageMetadata::Ingestion::Sync, feature_category: :software_composition_analysis do
  let(:sync_service) do
    Class.new do
      def self.execute(lease:); end

      def self.max_lease_length
        22.minutes
      end
    end
  end

  let(:lease) { instance_double(Gitlab::ExclusiveLease) }

  before do
    # PackageVersionSyncService arrives in https://gitlab.com/gitlab-org/gitlab/-/work_items/639688,
    # so a stand-in keeps this entry point testable on its own.
    stub_const('PackageMetadata::PackageVersionSyncService', sync_service)
  end

  describe '.execute' do
    it 'runs the package versions sync with the lease' do
      expect(sync_service).to receive(:execute).with(lease: lease).and_return(:result)

      expect(described_class.execute(data_type: 'package_versions', lease: lease)).to be_nil
    end

    it 'raises for a data type that does not route through the entry point' do
      expect { described_class.execute(data_type: 'licenses', lease: lease) }
        .to raise_error(described_class::UnknownDataTypeError, 'Unknown PMDB data type: licenses')
    end
  end

  describe '.lease_timeout' do
    it 'returns the lease length of the package versions sync' do
      expect(described_class.lease_timeout('package_versions')).to eq(22.minutes)
    end

    it 'raises for a data type that does not route through the entry point' do
      expect { described_class.lease_timeout('advisories') }
        .to raise_error(described_class::UnknownDataTypeError, 'Unknown PMDB data type: advisories')
    end
  end
end
