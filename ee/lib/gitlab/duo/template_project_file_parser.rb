# frozen_string_literal: true

module Gitlab
  module Duo
    # Interface of the parsers that Gitlab::Duo::TemplateProjectResolver#resolve uses.
    class TemplateProjectFileParser
      # Raise it from #parse when the file content is invalid. The resolver records the
      # message on the file instead of reporting it as an application error.
      ParseError = Class.new(StandardError)

      # @return [String] path of the file in each layer's repository
      def file_path
        raise Gitlab::AbstractMethodError
      end

      # @return [Boolean] true to read the file at the default branch's commit SHA and expose that SHA
      def pin_commit?
        false
      end

      # @param _file [TemplateProjectResolver::SourceFile]
      # @return [Array] the items of the file
      def parse(_file)
        raise Gitlab::AbstractMethodError
      end

      # @param items [Array] the items of every layer, broadest layer first
      # @return [Array] the final items
      def merge(items)
        items
      end
    end
  end
end
