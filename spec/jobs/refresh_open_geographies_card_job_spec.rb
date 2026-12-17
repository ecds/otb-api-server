# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(RefreshOpenGeographiesCardJob) do
  include ActiveJob::TestHelper

  let(:tenant) { Apartment::Tenant.current }
  let(:url) { 'https://og.example.org/tours/wilkes' }
  let(:tour) { create(:tour, open_geographies_endpoint: url) }

  def og_responds(status: 200, **document)
    body = JSON.parse(file_fixture('open_geographies.json').read).merge(document.deep_stringify_keys)
    stub_request(:get, url).to_return(status:, body: body.to_json)
  end

  it 'saves the picture, stop count and bounds without counting as an edit' do
    og_responds(media: [{ uuid: 'a', name: 'Cover', thumbnail: 'https://og.example.org/t.jpg', content_url: 'https://og.example.org/a.jpg' }])
    expect { described_class.perform_now(tenant:, id: tour.id) }.not_to(change { tour.reload.updated_at })
    expect(tour.open_geographies_card).to(include(
      'stop_count' => 4,
      'splash' => { 'title' => 'Cover', 'caption' => nil, 'url' => 'https://og.example.org/a.jpg' },
      'bounds' => include('centerLat', 'centerLng', 'north', 'south', 'east', 'west'),
    ))
  end

  it 'reindexes the tour' do
    og_responds
    allow(ReindexService).to(receive(:call))
    described_class.perform_now(tenant:, id: tour.id)
    expect(ReindexService).to(have_received(:call).with(tour))
  end

  describe "the site's entry in the list of sites" do
    let(:tour_set) { create(:tour_set) }
    let(:tenant) { tour_set.subdir }

    def refresh(tour)
      clear_enqueued_jobs
      described_class.perform_now(tenant:, id: tour.id)
      enqueued_jobs.count { |job| job[:job] == ReindexJob && job[:args].first['class_name'] == 'TourSet' }
    end

    def site_tour(**)
      Apartment::Tenant.switch(tenant) { create(:tour, open_geographies_endpoint: url, **) }
    end

    it 'is refreshed when the stops change, and not otherwise' do
      og_responds
      tour = site_tour(published: true)
      expect(refresh(tour)).to(eq(1))
      expect(refresh(tour)).to(eq(0))
    end

    it "isn't refreshed for an unpublished tour" do
      og_responds
      expect(refresh(site_tour(published: false))).to(eq(0))
    end
  end

  it "keeps the last values when Open Geographies can't be read" do
    og_responds
    described_class.perform_now(tenant:, id: tour.id)
    og_responds(status: 503)
    expect { described_class.perform_now(tenant:, id: tour.id) }.not_to(change { tour.reload.open_geographies_card })
    expect(tour.open_geographies_card['stop_count']).to(eq(4))
  end

  it 'does nothing for a tour that no longer uses Open Geographies' do
    plain = create(:tour, open_geographies_endpoint: nil)
    described_class.perform_now(tenant:, id: plain.id)
    expect(plain.reload.open_geographies_card).to(be_nil)
  end

  describe 'when a tour is saved' do
    def queued
      enqueued_jobs.select { |job| job[:job] == described_class }.map { |job| job[:args].first['id'] }
    end

    it 'is queued only for a tour with an endpoint' do
      plain = create(:tour, open_geographies_endpoint: nil)
      expect(queued).not_to(include(plain.id))
      expect(queued).to(be_empty)
      tour
      expect(queued).to(include(tour.id))
    end

    it "drops the old source's values when the endpoint changes" do
      og_responds
      described_class.perform_now(tenant:, id: tour.id)
      tour.reload.update!(title: 'Renamed')
      expect(tour.open_geographies_card).to(be_present)
      tour.update!(open_geographies_endpoint: 'https://og.example.org/tours/other')
      expect(tour.open_geographies_card).to(be_nil)
    end
  end
end
