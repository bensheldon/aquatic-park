# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"
ENV["DATA_PATH"] ||= File.expand_path("../tmp/test-data", __dir__)
require File.expand_path("../config/environment", __dir__)
require "rspec/rails"
require "webmock/rspec"

RSpec.configure do |config|
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!
  config.include ActiveSupport::Testing::TimeHelpers
end

FIXTURES = Rails.root.join("spec/fixtures")

def fixture_raw
  FIXTURES.glob("*.{json,html}").reject { |p| p.basename.to_s == "manifest.json" }
          .to_h { |p| [p.basename.to_s.sub(/\.(json|html)\z/, ""), p.read] }
end

def fixture_manifest = JSON.parse(FIXTURES.join("manifest.json").read)
