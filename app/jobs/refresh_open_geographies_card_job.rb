# frozen_string_literal: true

# Saves what the tour list shows for a tour from Open Geographies, and
# reindexes the tour. Its site is reindexed too when the list of sites is
# affected. If Open Geographies can't be read, the last saved values are kept.
class RefreshOpenGeographiesCardJob < ApplicationJob
  queue_as :default

  # The parts of the card the list of sites uses (see Tour#listing_bounds).
  LISTED = ['stop_count', 'bounds'].freeze

  # How often to try when Google doesn't answer.
  TRAVEL_TIME_ATTEMPTS = 3

  def perform(tenant:, id:)
    Apartment::Tenant.switch(tenant) do
      tour = Tour.find_by(id:)
      next if tour.nil? || tour.open_geographies_endpoint.blank?

      card = OpenGeographies::TourCard.from(OpenGeographies::Source.new(tour.open_geographies_endpoint).call)
      card['travel'] = travel(tour, card)
      listing_changed = tour.published? && card.slice(*LISTED) != tour.open_geographies_card&.slice(*LISTED)
      # Not an edit to the tour, so it skips validation, callbacks and updated_at.
      tour.update_column(:open_geographies_card, card) # rubocop:disable Rails/SkipsModelValidations
      ReindexService.call(tour)
      tour.reindex_tour_set if listing_changed
      retry_job(wait: 10.minutes) if @travel_time&.retry? && executions < TRAVEL_TIME_ATTEMPTS
    rescue OpenGeographies::Source::Error => e
      Rails.logger.error("Open Geographies #{tour.open_geographies_endpoint} failed: #{e.message}")
    end
  end

  private

  # Google is asked only for a published tour, and only when its stops or
  # travel mode have changed since the last time it had an answer. Finding no
  # route is an answer too, saved without any seconds.
  def travel(tour, card)
    mode = tour.mode&.title&.downcase
    return if mode.blank?

    saved = tour.open_geographies_card
    return saved['travel'] if saved&.dig('travel', 'mode') == mode && saved['points'] == card['points']
    return unless tour.published?

    @travel_time = OpenGeographies::TravelTime.new(card['points'], mode).call
    { 'mode' => mode, 'seconds' => @travel_time.seconds } if @travel_time.seconds || @travel_time.no_route?
  end
end
