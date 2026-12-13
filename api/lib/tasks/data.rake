# frozen_string_literal: true

namespace :data do
  desc "Fetch every third-party feed and write the raw responses to the data directory"
  task fetch: :environment do
    now = Time.current
    manifest = DataStore.write(Feeds.fetch_raw(now), now)
    manifest["errors"].each { |name, message| warn "#{name}: #{message}" }
    puts "Fetched into #{DataStore.path.join(manifest["snapshot"])}#{" (#{manifest["errors"].size} failed)" if manifest["errors"].any?}"
  end

  desc "Copy the captured test responses (spec/fixtures) into DATA_PATH/latest, for building offline"
  task fake: :environment do
    dir = DataStore.path.join("latest")
    FileUtils.mkdir_p(dir)
    FileUtils.cp(Rails.root.glob("spec/fixtures/*"), dir)
    puts "Wrote fake data into #{dir}"
  end
end
