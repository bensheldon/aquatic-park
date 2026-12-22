module Api
  module V1
    class DaysController < ApplicationController
      def show
        render json: DayPayload.build(Date.iso8601(params[:date]))
      end
    end
  end
end
