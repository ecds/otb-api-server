# frozen_string_literal: true

# Saves what the tour list shows for a tour from Open Geographies, and
# reindexes the tour. If Open Geographies can't be read, the last saved values
# are kept.
class RefreshOpenGeographiesCardJob < ApplicationJob
  queue_as :default

  def perform(tenant:, id:)
    Apartment::Tenant.switch(tenant) do
      tour = Tour.find_by(id:)
      next if tour.nil? || tour.open_geographies_endpoint.blank?

      card = OpenGeographies::TourCard.from(OpenGeographies::Source.new(tour.open_geographies_endpoint).call)
      # Not an edit to the tour, so it skips validation, callbacks and updated_at.
      tour.update_column(:open_geographies_card, card) # rubocop:disable Rails/SkipsModelValidations
      ReindexService.call(tour)
    rescue OpenGeographies::Source::Error => e
      Rails.logger.error("Open Geographies #{tour.open_geographies_endpoint} failed: #{e.message}")
    end
  end
end
