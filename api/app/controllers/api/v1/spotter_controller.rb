module Api
  module V1
    # The Sofar Spotter buoy off Aquatic Park. The app doesn't use it.
    class SpotterController < ApplicationController
      def show
        render json: SpotterPayload.build
      end
    end
  end
end
