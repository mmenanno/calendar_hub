# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module CalendarHub
  class PreMigrationBackupTest < ActiveSupport::TestCase
    # Transactional tests would open a transaction on the scratch databases too.
    self.use_transactional_tests = false

    PENDING_VERSION = "20260102000000"
    APPLIED_VERSION = "20260101000000"

    setup do
      @tmpdir = Pathname.new(Dir.mktmpdir("calendar_hub_pre_migration_test"))
      @backup_dir = @tmpdir.join("backups")
      @migrations = @tmpdir.join("queue_migrate")
      @migrations.mkpath
      @original_configurations = ActiveRecord::Base.configurations
      ActiveRecord::Base.configurations = {
        "backup_test" => {
          "primary" => database_config("primary", @tmpdir.join("no_migrations")),
          "queue" => database_config("queue", @migrations),
        },
      }
    end

    teardown do
      ActiveRecord::Base.configurations = @original_configurations
      FileUtils.rm_rf(@tmpdir)
    end

    test "backs up every database when only the queue has a pending migration" do
      create_databases
      add_migration(PENDING_VERSION)

      path = run_backup

      assert_equal(@backup_dir.join("pre_migration"), path.dirname)
      assert_equal(["primary.sqlite3", "queue.sqlite3"], path.children.map { |f| f.basename.to_s }.sort)
    end

    test "takes no backup when nothing is pending" do
      create_databases
      add_migration(APPLIED_VERSION)

      assert_nil(run_backup)
      refute_path_exists(@backup_dir)
    end

    test "takes no backup on first boot and creates no database files" do
      add_migration(PENDING_VERSION)

      assert_nil(run_backup)
      assert_empty(@tmpdir.glob("*.sqlite3"))
    end

    test "does not push out scheduled backups" do
      create_databases
      add_migration(PENDING_VERSION)
      scheduled = Backup.run(**options)

      run_backup

      assert_predicate(scheduled, :exist?)
    end

    private

    def database_config(name, migrations_path)
      { "adapter" => "sqlite3", "database" => @tmpdir.join("#{name}.sqlite3").to_s, "migrations_paths" => migrations_path.to_s }
    end

    def create_databases
      SQLite3::Database.new(@tmpdir.join("primary.sqlite3").to_s) { |db| db.execute("CREATE TABLE things (id)") }
      SQLite3::Database.new(@tmpdir.join("queue.sqlite3").to_s) do |db|
        db.execute("CREATE TABLE schema_migrations (version TEXT PRIMARY KEY)")
        db.execute("INSERT INTO schema_migrations VALUES (?)", [APPLIED_VERSION])
      end
    end

    # Only the file name matters for telling whether a migration is pending.
    def add_migration(version)
      @migrations.join("#{version}_noop.rb").write("")
    end

    def options
      { dir: @backup_dir, keep: 1, env: "backup_test", key_store_path: @tmpdir.join("key_store.json"), now: Time.utc(2026, 1, 1, 3) }
    end

    def run_backup
      Backup.run_before_migrations(**options)
    end
  end
end
