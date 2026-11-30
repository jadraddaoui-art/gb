# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Querying security scan profile variables', feature_category: :security_testing_configuration do
  include GraphqlHelpers
  using RSpec::Parameterized::TableSyntax

  let_it_be(:user) { create(:user) }

  let(:scan_type) { :SECRET_DETECTION }

  let(:query) do
    graphql_query_for(
      :security_scan_profile_variables,
      { scan_type: scan_type },
      'key envVar ciKeyword inputName label description valueType placeholder min max options { value text }'
    )
  end

  let(:variables) { graphql_data_at(:security_scan_profile_variables) }

  it 'returns the secret detection variables' do
    post_graphql(query, current_user: user)

    expect(variables.pluck('key')).to eq(%w[
      secureAnalyzersPrefix imageSuffix historicScan logOptions excludedPaths rulesetGitReference runnerTags
    ])
    expect(variables).to include(
      'key' => 'excludedPaths',
      'envVar' => 'SECRET_DETECTION_EXCLUDED_PATHS',
      'ciKeyword' => nil,
      'inputName' => nil,
      'label' => 'Paths to exclude',
      'description' => 'Paths left out of the scan.',
      'valueType' => 'STRING_LIST',
      'placeholder' => 'spec/**',
      'min' => nil,
      'max' => nil,
      'options' => nil
    )
  end

  it 'returns the options of an enum variable' do
    post_graphql(query, current_user: user)

    expect(variables).to include(
      a_hash_including(
        'key' => 'imageSuffix',
        'valueType' => 'ENUM',
        'options' => [{ 'value' => '', 'text' => 'Default' }, { 'value' => '-fips', 'text' => 'FIPS' }]
      )
    )
  end

  describe 'a variable that sets a CI/CD job keyword' do
    where(:scan_type) { %i[SECRET_DETECTION SAST DEPENDENCY_SCANNING] }

    with_them do
      it 'returns a variable that sets a CI/CD job keyword' do
        post_graphql(query, current_user: user)

        expect(variables).to include(
          a_hash_including('key' => 'runnerTags', 'envVar' => nil, 'ciKeyword' => 'tags', 'valueType' => 'STRING_LIST')
        )
      end
    end
  end

  context 'when a placeholder is a literal example containing a pipe' do
    before do
      stub_const('::Security::ScanProfiles::Configuration::ScanProfileVariables::MAPPINGS', {
        secret_detection: {
          log_options: { env: 'SECRET_DETECTION_LOG_OPTIONS', type: :string, label: 'Label',
                         description: 'Description', placeholder: 'main|develop' }
        }
      })
    end

    it 'returns the placeholder unchanged' do
      post_graphql(query, current_user: user)

      expect(variables).to contain_exactly(a_hash_including('key' => 'logOptions', 'placeholder' => 'main|develop'))
    end
  end

  context 'when the scan type is SAST' do
    let(:scan_type) { :SAST }

    it 'returns the SAST variables' do
      post_graphql(query, current_user: user)

      expect(variables.pluck('envVar')).to include('SAST_EXCLUDED_ANALYZERS', 'GITLAB_ADV_SAST_INCR_SCAN')
    end
  end

  context 'when the scan type is DEPENDENCY_SCANNING' do
    let(:scan_type) { :DEPENDENCY_SCANNING }

    it 'returns the dependency scanning variables' do
      post_graphql(query, current_user: user)

      expect(variables).to include(
        a_hash_including('key' => 'pipExtraIndexUrl', 'envVar' => 'PIP_EXTRA_INDEX_URL', 'valueType' => 'STRING_LIST'),
        a_hash_including('key' => 'includeDevDependencies', 'valueType' => 'BOOLEAN'),
        a_hash_including('key' => 'maxDepth', 'envVar' => 'DS_MAX_DEPTH', 'valueType' => 'INTEGER')
      )
    end

    it 'returns the input of a variable that is also passed as a CI/CD input' do
      post_graphql(query, current_user: user)

      expect(variables).to include(
        a_hash_including('key' => 'maxDepth', 'envVar' => 'DS_MAX_DEPTH', 'inputName' => 'max_scan_depth')
      )
    end

    it 'returns a variable that is passed only as a CI/CD input' do
      post_graphql(query, current_user: user)

      expect(variables).to include(
        a_hash_including('key' => 'analyzerImageVersion', 'envVar' => nil, 'inputName' => 'analyzer_image_version')
      )
    end

    it 'returns the options of a multi-select variable' do
      post_graphql(query, current_user: user)

      expect(variables).to include(
        a_hash_including(
          'key' => 'disabledResolutionJobs',
          'valueType' => 'MULTI_SELECT',
          'placeholder' => 'Select jobs to skip',
          'options' => [
            { 'value' => 'maven', 'text' => 'Maven' },
            { 'value' => 'gradle', 'text' => 'Gradle' },
            { 'value' => 'python', 'text' => 'Python' }
          ]
        )
      )
    end

    it 'returns the range of an integer variable' do
      post_graphql(query, current_user: user)

      expect(variables).to include(
        a_hash_including('key' => 'maxDepth', 'min' => -1, 'max' => nil),
        a_hash_including('key' => 'apiTimeout', 'min' => 5, 'max' => 300)
      )
    end
  end

  context 'when the scan type has no configuration variables' do
    where(:scan_type) { %i[CONTAINER_SCANNING DEPENDENCY_SCANNING_POST_PROCESSING BUSINESS_LOGIC SKILLGUARD] }

    with_them do
      it 'returns an empty list' do
        post_graphql(query, current_user: user)

        expect(variables).to eq([])
      end
    end
  end

  describe 'scanner configuration coverage' do
    where(:scan_type, :input_type) do
      :SECRET_DETECTION    | Types::Security::ScanProfiles::SecretDetectionConfigurationInputType
      :SAST                | Types::Security::ScanProfiles::SastConfigurationInputType
      :DEPENDENCY_SCANNING | Types::Security::ScanProfiles::DependencyScanningConfigurationInputType
    end

    with_them do
      it 'returns one variable for each argument of the configuration input type' do
        post_graphql(query, current_user: user)

        expect(variables.pluck('key')).to match_array(input_type.arguments.keys)
      end
    end
  end

  it_behaves_like 'authorizing granular token permissions for GraphQL', :read_metadata do
    let(:boundary_object) { :instance }
    let(:request) { post_graphql(query, token: { personal_access_token: pat }) }
  end

  context 'with a granular token that holds read_metadata' do
    let(:pat) do
      create(:granular_pat, user: user, boundary: ::Authz::Boundary.for(:instance),
        permissions: [::Authz::PermissionGroups::Assignable.preferred_for_permission(:read_metadata).name])
    end

    it 'returns the options of an enum variable', :aggregate_failures do
      post_graphql(query, token: { personal_access_token: pat })

      expect_graphql_errors_to_be_empty
      expect(graphql_data_at(:security_scan_profile_variables, :options, :value)).to include('', '-fips')
    end
  end
end
