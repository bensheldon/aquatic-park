class PagesController < ApplicationController
  def index
    _, @manifest = DataStore.latest
  end
end
