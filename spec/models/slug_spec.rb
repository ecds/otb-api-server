# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(Slug, type: :model) do
  it { is_expected.to(belong_to(:tour)) }

  it 'gets reassigned' do
    title = Faker::Movies::HitchhikersGuideToTheGalaxy.location
    tour1 = create(:tour, title:)
    slug = described_class.find_by(slug: title.parameterize_intl)
    expect(slug.tour).to(eq(tour1))
    tour1.update(title: 'changed')
    expect(tour1.slugs).to(include(slug))
    tour2 = create(:tour, title:)
    expect(tour1.slugs).not_to(include(slug))
    expect(tour2.slugs).to(include(slug))
  end

  describe 'reindexing' do
    include ActiveJob::TestHelper

    it 'reindexes the tour a slug is added to' do
      tour = create(:tour)
      clear_enqueued_jobs
      described_class.create!(tour:, slug: 'another-name')
      expect(ReindexJob).to(have_been_enqueued.with(hash_including(class_name: 'Tour', id: tour.id)))
    end

    it 'reindexes both tours when a slug moves' do
      tour1 = create(:tour)
      tour2 = create(:tour)
      slug = described_class.create!(tour: tour1, slug: 'shared-name')
      clear_enqueued_jobs
      slug.update!(tour: tour2)
      expect(ReindexJob).to(have_been_enqueued.with(hash_including(id: tour1.id)))
      expect(ReindexJob).to(have_been_enqueued.with(hash_including(id: tour2.id)))
    end
  end
end
