# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Profiles::EmailsController, feature_category: :user_profile do
  let(:user) { create(:user, :unconfirmed, :with_namespace) }

  before do
    stub_application_setting_enum('email_confirmation_setting', 'soft')
    sign_in(user)
  end

  context 'when an unconfirmed user must set up 2FA' do
    let_it_be_with_reload(:user) { create(:user, :unconfirmed, :with_namespace) }

    before_all do
      create(:group, require_two_factor_authentication: true, two_factor_grace_period: 0, developers: user)
    end

    describe 'GET /-/profile/two_factor_auth' do
      it 'redirects to the emails page, which renders without looping', :aggregate_failures do
        get profile_two_factor_auth_path

        expect(response).to redirect_to(profile_emails_path)

        follow_redirect!

        expect(response).to have_gitlab_http_status(:ok)
      end
    end

    describe 'GET /-/profile/emails' do
      it 'renders the page instead of redirecting to 2FA setup' do
        get profile_emails_path

        expect(response).to have_gitlab_http_status(:ok)
      end
    end

    describe 'POST /-/profile/emails' do
      it 'does not add the email and redirects to 2FA setup', :aggregate_failures do
        expect { post profile_emails_path, params: { email: { email: 'new@example.com' } } }
          .not_to change { user.emails.count }

        expect(response).to redirect_to(profile_two_factor_auth_path)
      end
    end

    describe 'PUT /-/profile/emails/:id/resend_confirmation_instructions' do
      let!(:email) { create(:email, user: user) }

      it 'does not resend the confirmation email and redirects to 2FA setup', :aggregate_failures do
        expect { put resend_confirmation_instructions_profile_email_path(email) }
        .not_to have_enqueued_mail(DeviseMailer, :confirmation_instructions)

        expect(response).to redirect_to(profile_two_factor_auth_path)
      end
    end

    describe 'DELETE /-/profile/emails/:id' do
      let!(:email) { create(:email, user: user) }

      it 'redirects to 2FA setup and keeps the email', :aggregate_failures do
        expect { delete profile_email_path(email) }.not_to change { Email.count }

        expect(response).to redirect_to(profile_two_factor_auth_path)
      end
    end
  end

  context 'when an unconfirmed user has no 2FA requirement' do
    it 'renders the emails page' do
      get profile_emails_path

      expect(response).to have_gitlab_http_status(:ok)
    end
  end

  context 'when a user with a verified primary email must set up 2FA' do
    let_it_be_with_reload(:user) { create(:user, :with_namespace) }

    before_all do
      create(:group, require_two_factor_authentication: true, two_factor_grace_period: 0, developers: user)
    end

    it 'redirects to 2FA setup' do
      get profile_emails_path

      expect(response).to redirect_to(profile_two_factor_auth_path)
    end
  end
end
