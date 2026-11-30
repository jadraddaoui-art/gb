# frozen_string_literal: true

module Layouts
  class StaticPanelComponent < ViewComponent::Base
    # The class names match app/assets/javascripts/panel_sidebar.js and layouts/panel_sidebar.scss.
    # The widths reach the resizer through data attributes.
    # Same as $right-sidebar-width in app/assets/stylesheets/framework/variables.scss
    SIDEBAR_DEFAULT_WIDTH = 290
    SIDEBAR_MIN_WIDTH = 200
    SIDEBAR_MAX_WIDTH = 600
    SIDEBAR_COLLAPSED_CLASS = 'panel-sidebar-collapsed'
    SIDEBAR_REMEMBERED_OPEN_CLASS = 'panel-sidebar-remembered-open'

    # @param [Hash] html_options
    # @param [Hash] container_options
    # @param [Hash] main_options
    # @param [Boolean] page_breadcrumbs_in_top_bar_feature_flag
    # @param [Hash] sidebar_options renders the panel sidebar, see PageLayoutHelper#panel_sidebar
    def initialize(
      html_options: {},
      container_options: {},
      main_options: {},
      page_breadcrumbs_in_top_bar_feature_flag: false,
      sidebar_options: nil
    )
      @html_options = html_options
      @container_options = container_options
      @main_options = main_options
      @page_breadcrumbs_in_top_bar_feature_flag = page_breadcrumbs_in_top_bar_feature_flag
      @sidebar_options = sidebar_options
    end

    renders_one :sidebar
    renders_one :sidebar_actions
    renders_one :header
    renders_one :actions
    renders_one :before_body
    renders_one :body
    renders_one :after_body
    renders_one :footer

    private

    def panel_classes
      class_names(
        'static-panel--headerless': @page_breadcrumbs_in_top_bar_feature_flag,
        'paneled-view--with-sidebar': render_sidebar?
      )
    end

    def panel_header_bar_classes
      class_names('without-breadcrumbs': @page_breadcrumbs_in_top_bar_feature_flag)
    end

    # @note PanelActionsPortal sets aria-label from data-label when it mounts actions
    def actions_landmark_attributes
      label = _('Page actions')

      { 'aria-label': (label if actions.to_s.present?), data: { label: label } }
    end

    def render_sidebar?
      @sidebar_options.present?
    end

    def sidebar_label
      @sidebar_options.fetch(:label)
    end

    def sidebar_resizable?
      @sidebar_options.fetch(:resizable, true)
    end

    def sidebar_open_cookie
      "#{@sidebar_options[:storage_key]}_open" if @sidebar_options[:storage_key]
    end

    def sidebar_width_cookie
      "#{@sidebar_options[:storage_key]}_width" if @sidebar_options[:storage_key]
    end

    # @note Without a class, CSS opens the sidebar on `xl` panels only
    def sidebar_state_class
      return unless sidebar_open_cookie

      case helpers.cookies[sidebar_open_cookie]
      when 'true' then SIDEBAR_REMEMBERED_OPEN_CLASS
      when 'false' then SIDEBAR_COLLAPSED_CLASS
      end
    end

    def sidebar_width
      return SIDEBAR_DEFAULT_WIDTH unless sidebar_resizable? && sidebar_width_cookie

      stored_width = Integer(helpers.cookies[sidebar_width_cookie].to_s, exception: false)
      return SIDEBAR_DEFAULT_WIDTH unless stored_width

      stored_width.clamp(SIDEBAR_MIN_WIDTH, SIDEBAR_MAX_WIDTH)
    end
  end
end
