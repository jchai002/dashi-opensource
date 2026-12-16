# Rake tasks for migrating Active Storage blobs from local disk to S3-compatible
# cloud storage. Used during the transition from local filesystem to GCS/Hetzner.
#
# Usage:
#   bin/rails storage:migrate   # Copy all local blobs to cloud
#   bin/rails storage:verify    # Check all blobs exist in cloud
namespace :storage do
  desc "Migrate Active Storage blobs from local disk to cloud (S3-compatible)"
  task migrate: :environment do
    require "aws-sdk-s3"

    local_service = ActiveStorage::Service::DiskService.new(
      root: Rails.root.join("storage")
    )
    cloud_service = ActiveStorage::Blob.services.fetch(:amazon)

    total = ActiveStorage::Blob.count
    migrated = 0
    skipped = 0
    failed = 0

    puts "Migrating #{total} blobs from local to cloud..."

    ActiveStorage::Blob.find_each do |blob|
      if cloud_service.exist?(blob.key)
        skipped += 1
        next
      end

      begin
        local_service.open(blob.key) do |local_file|
          cloud_service.upload(
            blob.key,
            local_file,
            checksum: blob.checksum,
            content_type: blob.content_type
          )
        end
        migrated += 1
        print "\r  Migrated #{migrated}/#{total} (#{skipped} skipped, #{failed} failed)"
      rescue => e
        failed += 1
        puts "\n  FAILED blob #{blob.id} (key: #{blob.key}): #{e.message}"
      end
    end

    puts "\nDone. Migrated: #{migrated}, Skipped: #{skipped}, Failed: #{failed}, Total: #{total}"
  end

  desc "Verify all Active Storage blobs exist in cloud storage"
  task verify: :environment do
    require "aws-sdk-s3"

    cloud_service = ActiveStorage::Blob.services.fetch(:amazon)
    total = ActiveStorage::Blob.count
    missing = []

    puts "Verifying #{total} blobs in cloud storage..."

    ActiveStorage::Blob.find_each do |blob|
      missing << blob unless cloud_service.exist?(blob.key)
    end

    if missing.empty?
      puts "All #{total} blobs verified in cloud storage."
    else
      puts "MISSING #{missing.size} of #{total} blobs:"
      missing.each { |blob| puts "  id=#{blob.id} key=#{blob.key} filename=#{blob.filename}" }
    end
  end
end
