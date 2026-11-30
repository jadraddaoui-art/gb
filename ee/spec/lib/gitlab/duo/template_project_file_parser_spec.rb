# frozen_string_literal: true

require 'fast_spec_helper'

RSpec.describe Gitlab::Duo::TemplateProjectFileParser, feature_category: :dap_code_review do
  subject(:parser) { described_class.new }

  it 'requires a file path and a parse method', :aggregate_failures do
    expect { parser.file_path }.to raise_error(Gitlab::AbstractMethodError)
    expect { parser.parse(nil) }.to raise_error(Gitlab::AbstractMethodError)
  end

  it 'reads files at the branch by default' do
    expect(parser.pin_commit?).to be(false)
  end

  it 'keeps the items of every layer by default' do
    expect(parser.merge(%w[group-a project-a])).to eq(%w[group-a project-a])
  end
end
