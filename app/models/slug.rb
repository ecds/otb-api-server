# frozen_string_literal: true

class Slug < ApplicationRecord
  belongs_to :tour
  validates :slug, uniqueness: true

  # The public site finds tours by their slugs in the search index, so the
  # tour that gained or lost a slug is reindexed, and on a move the tour it
  # came from too.
  after_commit :reindex_tours

  private

  def reindex_tours
    tenant = Apartment::Tenant.current
    [tour_id, tour_id_before_last_save].compact.uniq.each do |id|
      ReindexJob.perform_later(tenant:, class_name: 'Tour', id:)
    end
  end
end
