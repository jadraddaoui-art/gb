# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Epic boards Integration (GraphQL fixtures)', type: :request, feature_category: :portfolio_management do
  include ApiHelpers
  include GraphqlHelpers
  include JavaScriptFixturesHelpers
  include_context 'with unique board fixture ids'

  let_it_be(:group) { create(:group, :public, path: 'epic-boards') }
  let_it_be(:user) { create(:user, maintainer_of: group) }
  let_it_be(:epic_board) { create(:epic_board, group: group, name: 'Epic board 1') }
  let_it_be(:epic_board_2) { create(:epic_board, group: group, name: 'Epic board 2') }

  base_output_path = 'graphql/boards/epic_integration/'

  before do
    stub_licensed_features(epics: true)
  end

  def query(file)
    get_graphql_query_as_string("boards/graphql/#{file}", ee: true)
  end

  def board_variables(board)
    { fullPath: group.full_path, boardId: board.to_global_id.to_s }
  end

  def record(file, operation, variables)
    post_graphql(query(operation), current_user: user, variables: variables)
    expect_graphql_errors_to_be_empty
    store_frontend_fixture(json_response.to_json, file)
  end

  it "#{base_output_path}epic_boards.query.graphql.json" do
    post_graphql(query('epic_boards.query.graphql'), current_user: user, variables: { fullPath: group.full_path })

    expect_graphql_errors_to_be_empty
    expect(graphql_dig_at(graphql_data, :group, :boards, :nodes, :name))
      .to contain_exactly('Epic board 1', 'Epic board 2')
  end

  it "#{base_output_path}epic_board.query.graphql.json" do
    post_graphql(query('epic_board.query.graphql'), current_user: user, variables: board_variables(epic_board))

    expect_graphql_errors_to_be_empty
    expect(graphql_dig_at(graphql_data, :namespace, :board, :name)).to eq('Epic board 1')
  end

  it "#{base_output_path}epic_board_2.query.graphql.json" do
    post_graphql(query('epic_board.query.graphql'), current_user: user, variables: board_variables(epic_board_2))

    expect_graphql_errors_to_be_empty
    expect(graphql_dig_at(graphql_data, :namespace, :board, :name)).to eq('Epic board 2')
  end

  # The seeded boards have no lists, so only the created board records list queries.
  it "#{base_output_path}board_list_epics.query.graphql.json" do
    post_graphql(query('epic_board_lists.query.graphql'), current_user: user, variables: board_variables(epic_board))

    expect_graphql_errors_to_be_empty
    expect(graphql_dig_at(graphql_data, :group, :board, :lists, :nodes)).to be_empty
  end

  it "#{base_output_path}board_list_epics_2.query.graphql.json" do
    post_graphql(query('epic_board_lists.query.graphql'), current_user: user,
      variables: board_variables(epic_board_2))

    expect_graphql_errors_to_be_empty
    expect(graphql_dig_at(graphql_data, :group, :board, :lists, :nodes)).to be_empty
  end

  # The app switches to the created board, so its metadata and default lists are recorded with it.
  it "#{base_output_path}epic_board_created.query.graphql.json" do
    record("#{base_output_path}create_epic_board.mutation.graphql.json", 'epic_board_create.mutation.graphql',
      { input: { name: 'This is a new board', groupPath: group.full_path } })
    created = Boards::EpicBoard.find_by!(name: 'This is a new board')
    expect(graphql_dig_at(graphql_data, :epicBoardCreate, :epicBoard, :id)).to eq(created.to_global_id.to_s)

    record("#{base_output_path}board_list_epics_created.query.graphql.json", 'epic_board_lists.query.graphql',
      board_variables(created))
    expect(graphql_dig_at(graphql_data, :group, :board, :lists, :nodes, :listType)).to eq(%w[backlog closed])

    created.lists.each do |list|
      record("#{base_output_path}epic_board_list_epics_with_color_#{list.list_type}.query.graphql.json",
        'lists_epics_with_color.query.graphql', { **board_variables(created), id: list.to_global_id.to_s })
      expect(graphql_dig_at(graphql_data, :group, :board, :lists, :nodes, 0, :epics, :nodes)).to be_empty

      record("#{base_output_path}epic_board_list_ee_#{list.list_type}.query.graphql.json",
        'epic_board_lists_deferred.query.graphql', { id: list.to_global_id.to_s })
    end

    post_graphql(query('epic_board.query.graphql'), current_user: user, variables: board_variables(created))

    expect_graphql_errors_to_be_empty
    expect(graphql_dig_at(graphql_data, :namespace, :board, :name)).to eq('This is a new board')
  end

  it "#{base_output_path}destroy_epic_board.mutation.graphql.json" do
    post_graphql(query('epic_board_destroy.mutation.graphql'), current_user: user,
      variables: { id: epic_board.to_global_id.to_s })

    expect_graphql_errors_to_be_empty
    expect(Boards::EpicBoard.exists?(epic_board.id)).to be(false)
  end
end
