module Api
  module V1
    class LatestController < ApplicationController
      def show
        render json: LatestPayload.build
      end
    end
  end
end
