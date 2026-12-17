# frozen_string_literal: true

class GoogleDirections
  # Caps how many times a day Google is asked, so a mistake can't run up the
  # bill. Google allows 10,000 a month for free, so 300 a day stays under that.
  # GOOGLE_DIRECTIONS_DAILY_LIMIT changes it, and 0 turns the requests off.
  # Counted in Redis, so the web and Sidekiq containers share one total.
  module DailyLimit
    DEFAULT = 300

    class << self
      # Counts one request, and says whether it may be made. Not when the count
      # can't be kept.
      def take
        used = Sidekiq.redis do |redis|
          count = redis.call('INCR', key)
          redis.call('EXPIRE', key, 2.days.to_i)
          count
        end
        return true if used <= limit

        Rails.logger.error("Google Directions: today's limit of #{limit} requests is used up") if used == limit + 1
        false
      rescue RedisClient::Error, ConnectionPool::TimeoutError => e
        Rails.logger.error("Google Directions: couldn't count the request: #{e.class}: #{e.message}")
        false
      end

      def reset
        Sidekiq.redis { |redis| redis.call('DEL', key) }
      end

      private

      def limit
        ENV.fetch('GOOGLE_DIRECTIONS_DAILY_LIMIT', DEFAULT).to_i
      end

      # Google's own daily quotas start again at midnight Pacific time.
      def key
        "google_directions/#{Rails.env}/#{Time.current.in_time_zone("Pacific Time (US & Canada)").to_date}"
      end
    end
  end
end
