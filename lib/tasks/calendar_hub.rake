# frozen_string_literal: true

namespace :calendar_hub do
  desc "Snapshot the SQLite databases and key store (CALENDAR_HUB_BACKUP_DIR, CALENDAR_HUB_BACKUP_KEEP)"
  task backup: :environment do
    path = CalendarHub::Backup.run
    puts "Backup written to #{path}"
  end

  namespace :backup do
    desc "Snapshot the databases and key store if a migration is pending (run before db:prepare)"
    task pre_migration: :environment do
      path = CalendarHub::Backup.run_before_migrations
      puts "Pending migrations found, backup written to #{path}" if path
    end
  end
end
