# frozen_string_literal: true

module Gitlab
  module Graphql
    module Loaders
      module Ai
        module Catalog
          # Batches, for every catalog item on the page, the project and organization that
          # `Ai::Catalog::ItemPolicy` and `Types::ProjectType` read, so `project` and
          # `userPermissions` stop walking project -> namespace -> root ancestor per item.
          class ItemWithProjectLoader
            def initialize(item, current_user)
              @item = item
              @current_user = current_user
            end

            def find
              BatchLoader::GraphQL.for(item).batch(key: current_user) do |items, loader, args|
                # Items from `Ai::Catalog::ItemPolicyPreloading` arrive with their project and its policy data
                # already loaded, so skip them instead of preloading again.
                items_for_preload = items.reject { |record| record.association(:project).loaded? }
                ::Ai::Catalog::Preloaders::ItemPolicyPreloader.new(items_for_preload, args[:key]).execute

                items.each { |record| loader.call(record, record) }
              end
            end

            private

            attr_reader :item, :current_user
          end
        end
      end
    end
  end
end
