# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Workforce::Sync::RunService, feature_category: :value_stream_management do
  let_it_be(:group) { create(:group) }
  let_it_be(:alex) { create(:user, email: 'alex.rivera@example.com', developer_of: group) }
  let_it_be(:sam) { create(:user, email: 'sam.okafor@example.com', developer_of: group) }
  let_it_be_with_reload(:hierarchy) { create(:workforce_hierarchy, group: group) }

  let(:row_class) { Struct.new(:row_number, :external_id, :email, :unit_external_id, keyword_init: true) }
  let(:rows) do
    [
      row(1, '100001', 'Alex.Rivera@example.com'),
      row(2, '100002', 'sam.okafor@example.com'),
      row(3, nil, 'nobody@example.com')
    ]
  end

  let(:source_class) { Struct.new(:people) }

  def row(row_number, external_id, email)
    row_class.new(row_number: row_number, external_id: external_id, email: email, unit_external_id: 'SUP_ORG_0001')
  end

  def run(people_rows = rows)
    described_class.new(hierarchy, source: source_class.new(people_rows)).execute
  end

  def people
    Workforce::Person.in_hierarchy(hierarchy).order(:external_xid).pluck(:id, :external_xid, :user_id)
  end

  describe '#execute' do
    context 'with a valid report' do
      it 'writes the people, the defects and the status', :freeze_time, :aggregate_failures do
        result = run

        expect(result).to be_success
        expect(people.map { |_, *attributes| attributes }).to eq(
          [['100001', alex.id], ['100002', sam.id]]
        )
        expect(Workforce::SyncDefect.in_hierarchy(hierarchy).pluck(:reason, :row_number))
          .to contain_exactly(['missing_identifier', 3])
        expect(hierarchy.reload).to have_attributes(last_sync_status: 'success', last_successful_sync_at: Time.current)
        expect(result.payload).to include(people_count: 3, invalid: 1, matched: 2, unmatched: 0, defects: 1,
          people_joined: 2, people_changed: 0, people_left: 0)
      end

      it 'changes nothing on a second run with the same report', :aggregate_failures do
        run
        before = Workforce::Person.in_hierarchy(hierarchy).order(:id).pluck(:id, :updated_at)

        result = run

        expect(Workforce::Person.in_hierarchy(hierarchy).order(:id).pluck(:id, :updated_at)).to eq(before)
        expect(result.payload).to include(people_joined: 0, people_changed: 0, people_left: 0)
      end

      it 'logs identifiers and counts only' do
        allow(Gitlab::AppJsonLogger).to receive(:info).and_call_original
        expect(Gitlab::AppJsonLogger).to receive(:info)
          .with(hash_including('message' => 'Workforce hierarchy sync finished')) do |payload|
            expect(payload).to include('outcome' => 'success', 'hierarchy_id' => hierarchy.id, 'people_count' => 3,
              'started_at' => be_present, 'finished_at' => be_present)
            expect(payload.values.map(&:to_s))
              .to all(satisfy { |value| value.exclude?('@') && value.exclude?('100001') })
          end

        run
      end
    end

    context 'when the run is rejected' do
      using RSpec::Parameterized::TableSyntax

      where(:case_name, :bad_source, :reason) do
        'the source returns nil'     | ref(:nil_source)           | :source_failed
        'the report breaks contract' | ref(:long_id_source)       | :report_invalid
        'the report is empty'        | ref(:empty_source)         | :report_empty
        'every row is invalid'       | ref(:all_invalid_source)   | :report_empty
      end

      let(:nil_source) { source_class.new(nil) }
      let(:long_id_source) { source_class.new([row(1, '1' * 256, 'long@example.com')]) }
      let(:empty_source) { source_class.new([]) }
      let(:all_invalid_source) { source_class.new(rows.map { |r| r.dup.tap { |copy| copy.external_id = nil } }) }

      with_them do
        it 'keeps the people and the defects of the last good run', :aggregate_failures do
          run
          stored_people = people
          stored_defects = Workforce::SyncDefect.in_hierarchy(hierarchy).pluck(:reason, :row_number)

          result = described_class.new(hierarchy, source: bad_source).execute

          expect(result.reason).to eq(reason)
          expect(people).to eq(stored_people)
          expect(Workforce::SyncDefect.in_hierarchy(hierarchy).pluck(:reason, :row_number)).to eq(stored_defects)
          expect(hierarchy.reload).to have_attributes(last_sync_status: 'failed', last_sync_failure_reason: reason.to_s)
        end
      end
    end

    context 'when the source raises' do
      it 'raises the error and keeps the people and the status of the last good run', :aggregate_failures do
        run
        stored_people = people
        source = source_class.new.tap { |s| allow(s).to receive(:people).and_raise(Timeout::Error) }

        expect { described_class.new(hierarchy, source: source).execute }.to raise_error(Timeout::Error)
        expect(people).to eq(stored_people)
        expect(hierarchy.reload.last_sync_status).to eq('success')
      end
    end

    context 'with an empty report on the first sync' do
      it 'is rejected too' do
        expect(run([]).reason).to eq(:report_empty)
      end
    end

    context 'when writing the people fails partway' do
      it 'records a failed run, raises the database error, and the next run converges', :aggregate_failures do
        stub_const('Workforce::Sync::PeopleWriter::BATCH_SIZE', 1)
        calls = 0
        allow(Workforce::Person).to receive(:upsert_changed).and_wrap_original do |original, *args|
          calls += 1
          raise ActiveRecord::StatementInvalid, 'DETAIL: Key (external_xid)=(100002)' if calls == 2

          original.call(*args)
        end

        expect { run }.to raise_error(ActiveRecord::StatementInvalid)
        expect(hierarchy.reload.last_sync_failure_reason).to eq('apply_failed')

        expect(run).to be_success
        expect(people.map { |_, xid, *| xid }).to eq(%w[100001 100002])
      end
    end

    context 'when another database statement fails' do
      using RSpec::Parameterized::TableSyntax

      where(:step, :receiver, :method_name) do
        'matching'           | Workforce::UserLookup  | :tenant_member_ids
        'writing defects'    | Workforce::SyncDefect  | :insert_for_hierarchy
      end

      with_them do
        it 'records and logs apply_failed, and raises the database error', :aggregate_failures do
          allow(receiver).to receive(method_name).and_raise(ActiveRecord::StatementInvalid)
          allow(Gitlab::AppJsonLogger).to receive(:info).and_call_original
          expect(Gitlab::AppJsonLogger).to receive(:info).with(hash_including(
            'message' => 'Workforce hierarchy sync finished', 'outcome' => 'failed', 'failure_reason' => 'apply_failed',
            'error_type' => 'ActiveRecord::StatementInvalid'
          ))

          expect { run }.to raise_error(ActiveRecord::StatementInvalid)
          expect(hierarchy.reload)
            .to have_attributes(last_sync_status: 'failed', last_sync_failure_reason: 'apply_failed')
        end
      end
    end

    context 'when recording the failure fails too' do
      it 'raises that error, with the first one as its cause' do
        allow(Workforce::UserLookup).to receive(:tenant_member_ids).and_raise(ActiveRecord::StatementInvalid)
        allow(hierarchy).to receive(:update!).and_raise(ActiveRecord::ConnectionNotEstablished)

        expect { run }.to raise_error(ActiveRecord::ConnectionNotEstablished) { |error|
          expect(error.cause).to be_a(ActiveRecord::StatementInvalid)
        }
      end
    end

    context 'with an organization tenant' do
      let_it_be(:organization_hierarchy) { create(:workforce_hierarchy, :instance_level) }

      it 'is not supported yet, and never calls the source' do
        source = source_class.new(rows)
        expect(source).not_to receive(:people)

        expect { described_class.new(organization_hierarchy, source: source).execute }
          .to raise_error(ArgumentError, /group tenants only/)
      end
    end
  end
end
