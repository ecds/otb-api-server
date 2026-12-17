# frozen_string_literal: true

module OpenGeographies
  # The few values the tour list needs from Open Geographies: a picture, how
  # many stops there are, and where they are. They're kept on the tour so the
  # list doesn't fetch every tour's Open Geographies document.
  # RefreshOpenGeographiesCardJob keeps them up to date.
  module TourCard
    class << self
      # preview is what Source#call returns.
      def from(preview)
        {
          splash: preview.dig(:tour, :splash),
          stop_count: preview[:stop_count],
          bounds: preview[:bounds],
        }.as_json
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
        data
      end
    end
  end
end
