# frozen_string_literal: true

module OpenGeographies
  # How long it takes to get from each stop to the next, in order. There's only
  # a time when Google has one for every leg, since a partial total would look
  # like the whole trip. It stops asking at the first leg without one.
  class TravelTime
    attr_reader :seconds

    # points are [lat, lng] pairs; mode is the travel mode's name, like "driving".
    def initialize(points, mode)
      @points = points
      @mode = mode
    end

    def call
      return self if @points.size < 2

      total = 0
      @points.each_cons(2) do |from, to|
        @leg = GoogleDirections.new(from, to, @mode).leg
        if @leg.problem
          Rails.logger.warn("No #{@mode} time from #{from.join(",")} to #{to.join(",")}: #{@leg.problem} #{@leg.status}")
          return self
        end
        total += @leg.seconds
      end
      @seconds = total
      self
    end

    # Google found no way between two stops, which won't change until they do.
    def no_route?
      @leg&.problem == :no_route
    end

    # Google didn't answer, so asking again later may work.
    def retry?
      @leg&.problem == :unreachable
    end
  end
end
