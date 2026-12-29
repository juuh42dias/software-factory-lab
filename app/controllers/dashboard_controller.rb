class DashboardController < ApplicationController
  def show
    @metrics = Factory::Metrics.new
  end
end
