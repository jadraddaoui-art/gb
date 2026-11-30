# frozen_string_literal: true
require 'spec_helper'

RSpec.describe 'shared/wikis/_sidebar.html.haml', feature_category: :wiki do
  let(:project) { build_stubbed(:project) }
  let(:wiki) { Wiki.for_container(project, project.first_owner) }

  before do
    assign(:wiki, wiki)
    assign(:project, project)
  end

  context 'when the sidebar comes from a custom page' do
    before do
      assign(:sidebar_page, double('WikiPage', path: 'sidebar.md', slug: 'sidebar', content: 'Some sidebar content', wiki: wiki))
    end

    it 'does not show an alert' do
      render

      expect(rendered).not_to include('The sidebar failed to load')
      expect(rendered).not_to have_css('.gl-alert.gl-alert-info')
    end

    it 'renders the wiki content' do
      render

      expect(rendered).to include('Some sidebar content')
    end

    it 'sets edit_sidebar_url with edit param' do
      render

      sidebar_element = Nokogiri::HTML.fragment(rendered).at_css('#js-wiki-sidebar')
      edit_url = sidebar_element['data-edit-sidebar-url']

      expect(edit_url).to include('edit=true')
      expect(edit_url).not_to include('action=edit')
    end
  end

  context 'when there is no custom sidebar' do
    before do
      allow(view.request).to receive(:fullpath).and_return('/group/project/-/wikis/home')
    end

    it 'sets edit_sidebar_url to the create view with the current page as back_url' do
      render

      sidebar_element = Nokogiri::HTML.fragment(rendered).at_css('#js-wiki-sidebar')
      query = Rack::Utils.parse_query(URI.parse(sidebar_element['data-edit-sidebar-url']).query)

      expect(query).to include('view' => 'create', 'back_url' => '/group/project/-/wikis/home')
    end
  end
end
