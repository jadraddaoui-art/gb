# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Layouts::StaticPanelComponent, feature_category: :design_system do
  include ActionView::Helpers::TagHelper

  let(:component) { described_class.new }

  describe 'html_options' do
    it 'passes html_options to the root element' do
      render_inline described_class.new(html_options: { class: 'custom-class' })

      expect(page).to have_css('.static-panel.custom-class')
    end
  end

  describe 'container_options' do
    it 'passes container_options to the container div' do
      render_inline described_class.new(container_options: { class: 'container-limited' })

      expect(page).to have_css('.container-limited > main')
    end
  end

  describe 'main_options' do
    it 'passes main_options as attributes on the main element' do
      render_inline described_class.new(main_options: { itemscope: true, itemtype: 'https://schema.org/WebPage' })

      expect(page).to have_css('main#content-body[itemscope][itemtype="https://schema.org/WebPage"]')
    end
  end

  describe 'sidebar' do
    let(:sidebar_options) { { label: 'Docs' } }
    let(:component) { described_class.new(sidebar_options: sidebar_options) }

    def render_panel(with_sidebar_actions: false)
      render_inline(component) do |c|
        c.with_sidebar { 'Sidebar content' }
        c.with_sidebar_actions { 'Sidebar actions' } if with_sidebar_actions
        c.with_header { 'Breadcrumbs' }
      end
    end

    it 'renders the sidebar as a nav labeled with the label, in the panel sidebar region' do
      render_panel

      expect(page).to have_css('.static-panel > .panel-sidebar > nav.js-panel-sidebar[aria-label="Docs"]')
    end

    it 'renders the sidebar content in a scrollable region' do
      render_panel

      expect(page).to have_css('.js-panel-sidebar-body.gl-overflow-y-auto', text: 'Sidebar content')
    end

    it 'marks the panel as having a sidebar' do
      render_panel

      expect(page).to have_css('.static-panel.paneled-view--with-sidebar')
    end

    it 'requires a label' do
      expect { render_inline described_class.new(sidebar_options: { storage_key: 'docs' }) }
        .to raise_error(KeyError, /label/)
    end

    it 'renders the close button in the sidebar' do
      render_panel

      expect(page).to have_css('.js-panel-sidebar .js-panel-sidebar-close[aria-label="Close sidebar"]')
    end

    it 'renders the sidebar actions next to the close button' do
      render_panel(with_sidebar_actions: true)

      expect(page).to have_css('.js-panel-sidebar-close + .js-panel-sidebar-actions', text: 'Sidebar actions')
    end

    it 'renders an empty sidebar actions region without sidebar actions, for Vue pages to fill' do
      render_panel

      expect(page).to have_css('.js-panel-sidebar-actions', text: '', exact_text: true)
    end

    it 'renders the open button first in the panel header bar, hidden in print' do
      render_panel

      expect(page).to have_css(
        '.panel-header-inner > .panel-sidebar-toggle.js-panel-sidebar-toggle.print\\:gl-hidden:first-child ' \
          '.js-panel-sidebar-open[aria-label="Open sidebar"]'
      )
    end

    it 'renders the sidebar and the open toggle without a state class, so CSS picks the default state' do
      render_panel

      expect(page).to have_no_css('.panel-sidebar-collapsed, .panel-sidebar-remembered-open')
    end

    it 'makes the sidebar resizable at the default width' do
      render_panel

      expect(page).to have_css('.js-panel-sidebar[style="--panel-sidebar-width: 290px"]')
      expect(page).to have_css(
        '.js-panel-sidebar-resizer[data-width="290"][data-default-width="290"][data-min-width="200"]' \
          '[data-max-width="600"]'
      )
      expect(page).to have_no_css('.js-panel-sidebar-resizer[data-storage-key]')
    end

    context 'with a storage key' do
      using RSpec::Parameterized::TableSyntax

      let(:sidebar_options) { { label: 'Docs', storage_key: 'docs_sidebar' } }

      it 'passes the cookie names to the toggle and the resizer' do
        render_panel

        expect(page).to have_css('.js-panel-sidebar[data-open-storage-key="docs_sidebar_open"]')
        expect(page).to have_css('.js-panel-sidebar-resizer[data-storage-key="docs_sidebar_width"]')
      end

      context 'with a remembered width' do
        where(:cookie, :width) do
          '300' | 300
          '100' | 200
          '900' | 600
          'abc' | 290
        end

        with_them do
          it 'renders the sidebar at the remembered width, within the limits' do
            vc_test_controller.request.cookies['docs_sidebar_width'] = cookie

            render_panel

            expect(page).to have_css(".js-panel-sidebar[style=\"--panel-sidebar-width: #{width}px\"]")
            expect(page).to have_css(".js-panel-sidebar-resizer[data-width=\"#{width}\"]")
          end
        end
      end

      context 'with a remembered open state' do
        where(:cookie, :state_class) do
          'true'  | 'panel-sidebar-remembered-open'
          'false' | 'panel-sidebar-collapsed'
        end

        with_them do
          it 'renders the sidebar and the open toggle in the remembered state' do
            vc_test_controller.request.cookies['docs_sidebar_open'] = cookie

            render_panel

            expect(page).to have_css(".js-panel-sidebar.#{state_class}")
            expect(page).to have_css(".js-panel-sidebar-toggle.#{state_class}")
          end
        end
      end
    end

    context 'when the sidebar is not resizable' do
      let(:sidebar_options) { { label: 'Docs', storage_key: 'docs_sidebar', resizable: false } }

      it 'renders no resizer, at the default width despite a remembered width' do
        vc_test_controller.request.cookies['docs_sidebar_width'] = '300'

        render_panel

        expect(page).to have_css('.js-panel-sidebar[style="--panel-sidebar-width: 290px"]')
        expect(page).to have_no_css('.js-panel-sidebar-resizer')
      end
    end

    context 'without sidebar options' do
      let(:component) { described_class.new }

      it 'renders no sidebar or open toggle, even with sidebar content' do
        render_panel

        expect(page).to have_no_css('.panel-sidebar')
        expect(page).to have_no_css('.js-panel-sidebar-toggle')
        expect(page).to have_no_css('.paneled-view--with-sidebar')
        expect(page).to have_no_text('Sidebar content')
      end
    end
  end

  describe '.panel-header' do
    it 'is a panel container' do
      render_inline component

      expect(page).to have_css('.panel-header[class~="gl-@container/panel"]')
    end
  end

  describe '.panel-header-inner' do
    context 'when page_breadcrumbs_in_top_bar_feature_flag is true' do
      it 'adds the without-breadcrumbs class' do
        render_inline described_class.new(page_breadcrumbs_in_top_bar_feature_flag: true)

        expect(page).to have_css('.panel-header-inner.without-breadcrumbs')
      end
    end

    context 'when page_breadcrumbs_in_top_bar_feature_flag is false' do
      it 'does not add the without-breadcrumbs class' do
        render_inline described_class.new(page_breadcrumbs_in_top_bar_feature_flag: false)

        expect(page).not_to have_css('.panel-header-inner.without-breadcrumbs')
      end
    end
  end

  describe 'root element' do
    it 'has the js-paneled-view class' do
      render_inline component

      expect(page).to have_css('.paneled-view.js-paneled-view')
    end

    context 'when page_breadcrumbs_in_top_bar_feature_flag is true' do
      it 'adds the static-panel--headerless class' do
        render_inline described_class.new(page_breadcrumbs_in_top_bar_feature_flag: true)

        expect(page).to have_css('.static-panel.static-panel--headerless')
      end

      it 'merges the class from html_options with the static-panel--headerless class' do
        render_inline described_class.new(
          html_options: { class: 'custom-class' },
          page_breadcrumbs_in_top_bar_feature_flag: true
        )

        expect(page).to have_css('.static-panel.static-panel--headerless.custom-class')
      end
    end

    context 'when page_breadcrumbs_in_top_bar_feature_flag is false' do
      it 'does not add the static-panel--headerless class' do
        render_inline described_class.new(page_breadcrumbs_in_top_bar_feature_flag: false)

        expect(page).not_to have_css('.static-panel--headerless')
      end
    end
  end

  describe 'actions portal target' do
    it 'is always rendered' do
      render_inline component

      expect(page).to have_css('.js-panel-actions-portal-target')
    end

    it 'is inside the page actions landmark' do
      render_inline component

      expect(page).to have_css(
        'section.panel-header-inner-actions.js-panel-actions-landmark[data-label="Page actions"] ' \
          '> .js-panel-actions-portal-target'
      )
    end

    it 'leaves the landmark unlabelled without actions' do
      render_inline component do |c|
        c.with_actions { '' }
      end

      expect(page).to have_css('section.panel-header-inner-actions:not([aria-label])')
    end

    it 'labels the landmark when it has actions' do
      render_inline component do |c|
        c.with_actions { tag.div(class: 'test-action') }
      end

      expect(page).to have_css('section.panel-header-inner-actions[aria-label="Page actions"] .test-action')
    end
  end

  describe 'slots' do
    it 'renders header slot inside the top bar' do
      render_inline component do |c|
        c.with_header { 'Header content' }
      end

      expect(page).to have_css('.panel-header-inner', text: 'Header content')
    end

    it 'renders actions slot inside .panel-header-inner-actions' do
      render_inline component do |c|
        c.with_actions { tag.div(class: 'test-action') }
      end

      expect(page).to have_css('.panel-header-inner-actions .test-action')
    end

    it 'renders before_body slot before the container' do
      render_inline described_class.new(container_options: { class: 'test-container' }) do |c|
        c.with_before_body { tag.div(class: 'test-before-body') }
      end

      expect(page).to have_css('.test-before-body + .test-container')
    end

    it 'renders body slot inside main' do
      render_inline component do |c|
        c.with_body { 'Body content' }
      end

      expect(page).to have_css('main', text: 'Body content')
    end

    it 'renders after_body slot after the container' do
      render_inline described_class.new(container_options: { class: 'test-container' }) do |c|
        c.with_after_body { tag.div(class: 'test-after-body') }
      end

      expect(page).to have_css('.test-container + .test-after-body')
    end

    it 'renders footer slot after .panel-content-inner' do
      render_inline component do |c|
        c.with_footer { tag.div(class: 'test-footer') }
      end

      expect(page).to have_css('.panel-content-inner + .test-footer')
    end
  end
end
