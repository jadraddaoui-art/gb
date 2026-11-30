# frozen_string_literal: true

require 'spec_helper'

RSpec.describe EE::Gitlab::Auth::RequestAuthenticator, feature_category: :system_access do
  let(:env) do
    {
      'rack.input' => ''
    }
  end

  let(:request) { ActionDispatch::Request.new(env) }

  subject { Gitlab::Auth::RequestAuthenticator.new(request) }

  describe '#find_sessionless_user' do
    let_it_be(:geo_token_user) { build(:user) }
    let_it_be(:dependency_proxy_user) { build(:user) }

    it 'returns geo_token user first' do
      allow_next_instance_of(::Gitlab::Auth::RequestAuthenticator) do |instance|
        allow(instance).to receive_messages(
          find_user_from_geo_token: geo_token_user,
          find_user_from_dependency_proxy_token: dependency_proxy_user
        )
      end

      expect(subject.find_sessionless_user(:graphql_api)).to eq geo_token_user
    end

    it 'returns nil if no user found' do
      expect(subject.find_sessionless_user(:graphql_api)).to be_nil
    end

    it 'rescue Gitlab::Auth::AuthenticationError exceptions' do
      allow_next_instance_of(::Gitlab::Auth::RequestAuthenticator) do |instance|
        allow(instance).to receive(:find_user_from_geo_token).and_raise(Gitlab::Auth::UnauthorizedError)
      end

      expect(subject.find_sessionless_user(:graphql_api)).to be_nil
    end
  end

  describe 'job token authentication on an API path' do
    let_it_be(:user) { create(:user) }
    let_it_be(:job) { create(:ci_build, :running, user: user) }

    before do
      env['SCRIPT_NAME'] = '/api/v4/job'
      allow(::Gitlab::Audit::Auditor).to receive(:audit)
    end

    it 'resolves a JOB-TOKEN header without streaming the job token audit event' do
      env['HTTP_JOB_TOKEN'] = job.token

      expect(subject.find_sessionless_user(:api)).to eq(user)
      expect(::Gitlab::Audit::Auditor).not_to have_received(:audit)
    end

    it 'resolves basic auth without streaming the job token audit event' do
      env['HTTP_AUTHORIZATION'] =
        ActionController::HttpAuthentication::Basic.encode_credentials(Gitlab::Auth::CI_JOB_USER, job.token)

      expect(subject.find_sessionless_user(:api)).to eq(user)
      expect(::Gitlab::Audit::Auditor).not_to have_received(:audit)
    end
  end

  # Rack::Attack identifies the requester with this class, so an ID-token
  # exchange must count against the user, like a job-token exchange does.
  describe 'CI/CD ID token authentication' do
    let_it_be(:user) { create(:user) }
    let_it_be(:ci_build) { create(:ci_build, :running, user: user) }
    let_it_be(:ci_jwt_signing_key) { OpenSSL::PKey::RSA.generate(2048) }

    let(:id_token) do
      Gitlab::Ci::JwtV2.for_build(ci_build, aud: "#{Gitlab.config.gitlab.url}/api/v4/token_exchange")
    end

    let(:env) do
      {
        'rack.input' => StringIO.new(''),
        'REQUEST_METHOD' => 'POST',
        'PATH_INFO' => path,
        'HTTP_AUTHORIZATION' => "Bearer #{id_token}"
      }
    end

    before do
      stub_application_setting(ci_jwt_signing_key: ci_jwt_signing_key.to_s)
    end

    context 'on the token exchange endpoint' do
      let(:path) { '/api/v4/token_exchange' }

      it 'identifies the job user' do
        expect(subject.find_sessionless_user(:api)).to eq(user)
      end

      context 'when the token_exchange_ci_id_token feature flag is disabled' do
        before do
          stub_feature_flags(token_exchange_ci_id_token: false)
        end

        it { expect(subject.find_sessionless_user(:api)).to be_nil }
      end
    end

    # As for job tokens: the API rejects the ID token there, but the limiter still
    # counts the request against the user.
    context 'on another API endpoint' do
      let(:path) { '/api/v4/user' }

      it 'identifies the job user' do
        expect(subject.find_sessionless_user(:api)).to eq(user)
      end
    end

    context 'on a path outside the API' do
      let(:path) { '/group/project' }

      it { expect(subject.find_sessionless_user(:api)).to be_nil }
    end
  end

  describe '#graphql_authorization_scopes' do
    it 'includes :ai_features and :ai_workflows' do
      scopes = subject.send(:graphql_authorization_scopes)
      expect(scopes).to include(:ai_features, :ai_workflows)
    end

    it 'includes base scopes' do
      scopes = subject.send(:graphql_authorization_scopes)
      expect(scopes).to include(:api, :read_api)
    end
  end
end
