# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require Rails.root.join("db/queue_migrate/20270102042223_add_batches_to_solid_queue.rb").to_s

class AddBatchesToSolidQueueTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  EXECUTION_TABLES = [:solid_queue_ready_executions, :solid_queue_scheduled_executions, :solid_queue_failed_executions].freeze

  test "upgrading and rolling back keep waiting, scheduled and failed jobs" do
    with_scratch_queue_database do |connection|
      # The tables as they were before the upgrade, reduced to what matters here.
      connection.create_table(:solid_queue_jobs) { |t| t.string(:class_name) }
      EXECUTION_TABLES.each.with_index(1) do |table, id|
        connection.create_table(table) do |t|
          t.references(:job, foreign_key: { to_table: :solid_queue_jobs, on_delete: :cascade })
        end
        connection.execute("INSERT INTO solid_queue_jobs (id, class_name) VALUES (#{id}, 'SomeJob')")
        connection.execute("INSERT INTO #{table} (job_id) VALUES (#{id})")
      end

      [:up, :down, :up].each do |direction|
        migrate(connection, direction)

        assert_equal(direction == :up, connection.column_exists?(:solid_queue_jobs, :batch_id), direction)
        assert_equal(direction == :up, connection.table_exists?(:solid_queue_batches), direction)
        EXECUTION_TABLES.each do |table|
          assert_equal(1, connection.select_value("SELECT COUNT(*) FROM #{table}"), "#{table} after #{direction}")
        end
      end
    end
  end

  private

  # Runs inside a transaction, as `db:migrate` and `db:rollback` do.
  def migrate(connection, direction)
    migration = AddBatchesToSolidQueue.new
    migration.suppress_messages do
      connection.transaction { migration.exec_migration(connection, direction) }
    end
  end

  def with_scratch_queue_database(&)
    Dir.mktmpdir do |dir|
      record_class = Class.new(ApplicationRecord) do
        self.abstract_class = true

        class << self
          def name = "SolidQueueMigrationScratchRecord"
        end
      end
      record_class.establish_connection(adapter: "sqlite3", database: File.join(dir, "queue.sqlite3"))

      record_class.with_connection(&)
    ensure
      record_class&.remove_connection
    end
  end
end
