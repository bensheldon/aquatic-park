module Api
  module V1
    # Current predictions for every NOAA station in SF Bay (the app's Bay map).
    class BayController < ApplicationController
      def show
        render json: BayPayload.build
      end
    end
  end
end
