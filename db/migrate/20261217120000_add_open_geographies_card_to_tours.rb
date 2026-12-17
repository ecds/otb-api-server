# frozen_string_literal: true

class AddOpenGeographiesCardToTours < ActiveRecord::Migration[8.0]
  def change
    # What the tour list shows for a tour whose stops come from Open
    # Geographies (see OpenGeographies::TourCard).
    add_column(:tours, :open_geographies_card, :jsonb)
  end
end
