# frozen_string_literal: true

module Notifications
  class TargetedMessageNamespace < ApplicationRecord
    belongs_to :targeted_message, optional: false
    belongs_to :namespace, optional: false
    has_many :targeted_message_dismissals

    validates_uniqueness_of :namespace_id, scope: :targeted_message_id

    scope :for_namespaces, ->(namespace_ids) { where(namespace_id: namespace_ids) }
  end
end
