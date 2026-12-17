# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(TourSet, type: :model) do
  it { is_expected.to(validate_presence_of(:name)) }

  it 'creates four travel modes' do
    tour_set = create(:tour_set)
    Apartment::Tenant.switch!(tour_set.subdir)
    expect(Mode.count).to(eq(4))
  end

  it "builds the new site's search indexes with exact-match slugs" do
    tour_set = create(:tour_set)
    Apartment::Tenant.switch!(tour_set.subdir)
    mapping = Tour.search_index.mapping.values.first.dig('mappings', 'properties', 'slugs')
    expect(mapping).to(include('type' => 'keyword'))
  ensure
    Apartment::Tenant.reset
  end

  it 'lists published tours with stops, and which of them are mapable' do
    tour_set = create(:tour_set)
    Apartment::Tenant.switch(tour_set.subdir) do
      [['On a map', true], ['Not on a map', false]].each do |title, is_geo|
        tour = create(:tour, title:, published: true, is_geo:)
        create(:tour_stop, tour:, stop: create(:stop, lat: 33.7, lng: -84.3))
      end
      create(:tour, title: 'Draft', published: false)
    end

    expect(tour_set.published_tours.pluck(:title)).to(contain_exactly('On a map', 'Not on a map'))
    expect(tour_set.published_tours.first.keys).to(contain_exactly(:title, :slug, :location))
    expect(tour_set.mapable_tours.pluck(:title)).to(eq(['On a map']))
    expect(tour_set.mapable_tours.first.keys).to(contain_exactly(:title, :slug, :center))
    expect(tour_set.should_index?).to(be(true))
  end

  describe 'tours with stops from Open Geographies' do
    let(:tour_set) { create(:tour_set) }
    let(:card) { { stop_count: 7, bounds: { centerLat: 33.8, centerLng: -82.7, north: 33.9, south: 33.7, east: -82.6, west: -82.8 } } }

    def og_tour(card, **attributes)
      Apartment::Tenant.switch(tour_set.subdir) do
        tour = create(:tour, published: true, open_geographies_endpoint: 'https://og.example.org/tours/wilkes', **attributes)
        yield tour if block_given?
        tour.update!(open_geographies_card: card)
        tour
      end
    end

    it 'are listed and put on the map' do
      og_tour(card, title: 'Wilkes', is_geo: true)
      expect(tour_set.published_tours).to(contain_exactly(include(title: 'Wilkes', location: { lat: 33.8, lng: -82.7 })))
      expect(tour_set.mapable_tours.pluck(:title)).to(eq(['Wilkes']))
      expect(tour_set.should_index?).to(be(true))
    end

    it 'are placed by their Open Geographies stops over their own' do
      og_tour(card) { |tour| create(:tour_stop, tour:, stop: create(:stop, lat: 31.6, lng: -81.4)) }
      expect(tour_set.published_tours.first[:location]).to(eq(lat: 33.8, lng: -82.7))
    end

    it 'are left out when Open Geographies has no stops or has not been read' do
      og_tour({ stop_count: 0, bounds: nil }, title: 'Empty')
      og_tour(nil, title: 'Not read yet')
      expect(tour_set.published_tours).to(be_empty)
    end
  end

  describe 'its index entry' do
    include ActiveJob::TestHelper

    it 'is refreshed when one of its tours is published' do
      tour_set = create(:tour_set)
      Apartment::Tenant.switch(tour_set.subdir) do
        tour = create(:tour, published: false)
        clear_enqueued_jobs
        tour.update!(published: true)
      end
      expect(ReindexJob).to(have_been_enqueued.with(tenant: tour_set.subdir, class_name: 'TourSet', id: tour_set.id))
    end

    it "isn't refreshed for edits that don't change the list" do
      tour_set = create(:tour_set)
      Apartment::Tenant.switch(tour_set.subdir) do
        tour = create(:tour, published: true)
        clear_enqueued_jobs
        tour.update!(description: 'New words')
      end
      expect(ReindexJob).not_to(have_been_enqueued.with(hash_including(class_name: 'TourSet')))
    end
  end

  it 'attaches logo' do
    tour_set = create(:tour_set)
    expect(tour_set.logo.attached?).to(be(false))
    tour_set.update(
      logo_title: Faker::File.file_name(dir: '', ext: 'png', directory_separator: ''),
      base_sixty_four: File.read(Rails.root.join('spec/factories/images/png_base64.txt')),
    )
    expect(tour_set.logo.attached?).to(be(true))
  end

  it 'removes logo' do
    tour_set = create(
      :tour_set,
      logo_title: Faker::File.file_name(dir: '', ext: 'png', directory_separator: ''),
      base_sixty_four: File.read(Rails.root.join('spec/factories/images/png_base64.txt')),
    )
    tour_set.save
    expect(tour_set.logo.attached?).to(be(true))
    tour_set.update(base_sixty_four: nil)
    expect(tour_set.logo.attached?).to(be(false))
  end

  describe 'renaming' do
    it 'renames the tenant schema and records the old subdir in history' do
      tour_set = create(:tour_set)
      old_subdir = tour_set.subdir

      tour_set.update!(name: 'A Brand New Name')

      expect(tour_set.subdir).to(eq('a-brand-new-name'))
      expect(described_class.exists?(subdir: old_subdir)).to(be(false))
      expect(tour_set.subdir_histories.pluck(:subdir)).to(include(old_subdir))

      Apartment::Tenant.switch!(tour_set.subdir)
      expect(Mode.count).to(eq(4))
      Apartment::Tenant.switch!('public')
    end

    it "rejects a rename that collides with another tenant's current subdir" do
      create(:tour_set, name: 'Bobs Site')
      tour_set = create(:tour_set)

      tour_set.name = 'BOBS SITE' # different name, same parameterized subdir
      expect(tour_set.save).to(be(false))
      expect(tour_set.errors[:subdir]).to(be_present)
    end

    it 'does not create a site with a reserved subdir' do
      tour_set = build(:tour_set, name: 'WWW')
      expect(tour_set.save).to(be(false))
      expect(tour_set.errors.full_messages.first).to(start_with('The address "'))
    end

    it 'rejects a reserved subdir' do
      tour_set = create(:tour_set)
      tour_set.name = 'Docs'
      expect(tour_set.save).to(be(false))
      expect(tour_set.errors.full_messages.first).to(start_with('The address "'))
    end

    it 'rejects reusing a subdir that used to belong to another tenant' do
      renamed_away = create(:tour_set)
      old_subdir = renamed_away.subdir
      renamed_away.update!(name: 'Something Else Entirely')

      tour_set = create(:tour_set)
      tour_set.name = old_subdir.titleize
      expect(tour_set.save).to(be(false))
      expect(tour_set.errors[:subdir]).to(be_present)
    end
  end
end
