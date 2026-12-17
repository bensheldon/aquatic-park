module Api
  module V1
    # Current predictions for every NOAA station in SF Bay (the app's Bay map).
    class BayController < ApplicationController
      def show
        raw, = DataStore.latest
        body = raw["noaa-bay-currents"]
        render json: body ? Sources::Fetch.bay(body) : { "version" => 1, "fetchedAt" => nil, "stations" => [] }
      end
    end
  end
end
