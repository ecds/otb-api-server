# frozen_string_literal: true

module OpenGeographies
  # The few values the tour list needs from Open Geographies: a picture, how
  # many stops there are, where they are, and how long they take to read and to
  # travel between. They're kept on the tour so the list doesn't fetch every
  # tour's Open Geographies document. RefreshOpenGeographiesCardJob keeps them
  # up to date, and adds the travel time, which comes from Google.
  module TourCard
    class << self
      # preview is what Source#call returns.
      def from(preview)
        {
          splash: preview.dig(:tour, :splash),
          stop_count: preview[:stop_count],
          bounds: preview[:bounds],
          points: preview[:stops].map { |stop| [stop[:lat], stop[:lng]] },
          read_seconds: preview[:stops].sum { |stop| Tour.read_seconds(stop[:sanitized_description]) },
        }.as_json
      end

      # Whether a saved card still matches Open Geographies.
      def current?(card, preview)
        card.present? && card.except('travel') == from(preview)
      end

      # An indexed tour as the list shows it. As on the tour's own page, stops
      # come from Open Geographies, and the picture only when OpenTour has none.
      def apply(record)
        data = record.to_h
        card = data.delete('open_geographies_card')
        return data if card.blank? || data['open_geographies_endpoint'].blank?

        data['stop_count'] = card['stop_count']
        data['bounds'] = card['bounds']
        data['splash'] = card['splash'] if card['splash'].present? && Tour.default_splash?(data['splash'])
        data.merge(times(card, data))
      end

      # The card's times, worded like the tour's own. Travel time counts only
      # for the travel mode it was worked out for.
      def times(card, data)
        mode = data.dig('mode', 'title').to_s.downcase
        travel = card['travel']
        {
          'read_duration' => (Tour.duration_label(card['read_seconds'], 'reading') if card['read_seconds']),
          'travel_duration' => (Tour.duration_label(travel['seconds'], mode) if travel&.dig('seconds') && travel['mode'] == mode),
        }.compact
      end
    end
  end
end
