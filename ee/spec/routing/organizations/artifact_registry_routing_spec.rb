# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Organizations artifact registry routing', :routing, feature_category: :artifact_registry do
  let_it_be(:organization) { build(:organization) }

  specify 'to #index' do
    expect(get("/o/#{organization.path}/-/artifact_registry"))
      .to route_to('organizations/artifact_registry#index', organization_path: organization.path)
  end

  describe 'slug-scoped repositories routes' do
    it 'routes the repositories base path to artifact_registry_repositories#index, capturing the slug' do
      expect(get("/o/#{organization.path}/-/artifact_registry/any-slug/repositories"))
        .to route_to(
          'organizations/artifact_registry_repositories#index',
          organization_path: organization.path,
          slug: 'any-slug'
        )
    end

    it 'routes a deep sub-path to the same action through the vueroute catch-all' do
      expect(get("/o/#{organization.path}/-/artifact_registry/any-slug/repositories/some/deep/link"))
        .to route_to(
          'organizations/artifact_registry_repositories#index',
          organization_path: organization.path,
          slug: 'any-slug',
          vueroute: 'some/deep/link'
        )
    end

    it 'keeps a dotted deep segment in the vueroute rather than parsing it as a format' do
      expect(get("/o/#{organization.path}/-/artifact_registry/any-slug/repositories/deep/file.json"))
        .to route_to(
          'organizations/artifact_registry_repositories#index',
          organization_path: organization.path,
          slug: 'any-slug',
          vueroute: 'deep/file.json'
        )
    end
  end

  describe 'slug-scoped trash route' do
    it 'routes the trash path to artifact_registry_repositories#trash, capturing the slug' do
      expect(get("/o/#{organization.path}/-/artifact_registry/any-slug/trash"))
        .to route_to(
          'organizations/artifact_registry_repositories#trash',
          organization_path: organization.path,
          slug: 'any-slug'
        )
    end

    it 'does not route a sub-path of the trash path' do
      expect(get("/o/#{organization.path}/-/artifact_registry/any-slug/trash/some/deep/link"))
        .to route_to_route_not_found
    end
  end

  describe 'settings route' do
    it 'routes the settings path to settings/artifact_registry#show' do
      expect(get("/o/#{organization.path}/-/settings/artifact_registry"))
        .to route_to(
          'organizations/settings/artifact_registry#show',
          organization_path: organization.path
        )
    end
  end

  describe 'Artifact Central paths' do
    using RSpec::Parameterized::TableSyntax

    let(:org) { "/o/#{organization.path}/-" }

    where(:path, :action, :extra_params) do
      'artifact_central'                    | 'artifact_registry#index'              | {}
      'artifact_central/s/repositories'     | 'artifact_registry_repositories#index' | { slug: 's' }
      'artifact_central/s/repositories/a/b' | 'artifact_registry_repositories#index' | { slug: 's', vueroute: 'a/b' }
      'artifact_central/s/trash'            | 'artifact_registry_repositories#trash' | { slug: 's' }
      'settings/artifact_central'           | 'settings/artifact_registry#show'      | {}
      'access/artifact-central'             | 'access#artifact_registry'             | {}
    end

    with_them do
      it 'routes to the same action as the Artifact Registry path' do
        expect(get("#{org}/#{path}"))
          .to route_to("organizations/#{action}", organization_path: organization.path, **extra_params)
      end
    end

    it 'keeps the route helpers on the Artifact Registry paths', :aggregate_failures do
      helpers = Gitlab::Routing.url_helpers

      expect(helpers.artifact_registry_organization_index_path(organization)).to eq("#{org}/artifact_registry")
      expect(helpers.artifact_registry_repositories_organization_path(organization, 'any-slug'))
        .to eq("#{org}/artifact_registry/any-slug/repositories")
      expect(helpers.artifact_registry_trash_organization_path(organization, 'any-slug'))
        .to eq("#{org}/artifact_registry/any-slug/trash")
      expect(helpers.artifact_registry_settings_organization_path(organization))
        .to eq("#{org}/settings/artifact_registry")
      expect(helpers.artifact_registry_access_organization_path(organization)).to eq("#{org}/access/artifact-registry")
    end
  end
end
