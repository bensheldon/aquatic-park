require_relative "boot"

require "rails"
require "action_controller/railtie"
require "action_view/railtie"

Bundler.require(*Rails.groups)

module AquaticPark
  # A small Rails app with no database. It fetches the third-party feeds into the data
  # directory (a checkout of the `data` branch), and serves the API from it. Parklife saves
  # the pages as static files for GitHub Pages.
  class Application < Rails::Application
    config.load_defaults 8.1
    config.secret_key_base = ENV.fetch("SECRET_KEY_BASE", "aquatic-park-static-site")
    config.api_only = false

    # Directory with the raw feed responses (checked out from the `data` branch; see bin/data).
    config.data_path = Pathname.new(ENV.fetch("DATA_PATH", Rails.root.join("data").to_s))
  end
end
