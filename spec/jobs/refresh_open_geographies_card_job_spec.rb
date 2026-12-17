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

  describe 'times' do
    let(:tour) { create(:tour, published: true, mode: Mode.find_by(title: 'DRIVING'), open_geographies_endpoint: url) }

    def google_answers(seconds)
      google_routes_responds(nil, { condition: 'ROUTE_EXISTS', duration: "#{seconds}s" })
    end

    def refresh
      WebMock.reset_executed_requests!
      described_class.perform_now(tenant:, id: tour.id)
      tour.reload.open_geographies_card
    end

    def moved_stops
      stops = JSON.parse(file_fixture('open_geographies.json').read)['stops']
      stops.first['geo']['point']['lat'] += 0.01
      stops
    end

    it 'saves how long the stops take to read and to travel between' do
      og_responds
      google_answers(600)
      card = refresh
      expect(card['read_seconds']).to(be_positive)
      expect(card['travel']).to(eq('mode' => 'driving', 'seconds' => 1800))
    end

    it 'asks Google again only when the stops or the travel mode change' do
      og_responds
      google_answers(600)
      refresh
      refresh
      expect(a_request(:post, GoogleRoutes::URL)).not_to(have_been_made)

      og_responds(stops: moved_stops)
      refresh
      expect(a_request(:post, GoogleRoutes::URL)).to(have_been_made.times(3))

      tour.update!(mode: Mode.find_by(title: 'BICYCLING'))
      expect(refresh['travel']['mode']).to(eq('bicycling'))
    end

    it "doesn't ask again about a tour Google found no route for" do
      og_responds
      google_routes_responds(nil, { condition: 'ROUTE_NOT_FOUND' })
      expect(refresh['travel']).to(eq('mode' => 'driving', 'seconds' => nil))
      refresh
      expect(a_request(:post, GoogleRoutes::URL)).not_to(have_been_made)
    end

    it "doesn't ask Google about an unpublished tour" do
      og_responds
      tour.update!(published: false)
      expect(refresh['travel']).to(be_nil)
      expect(a_request(:post, GoogleRoutes::URL)).not_to(have_been_made)
    end

    it "saves the rest and tries again later, up to a limit, when Google doesn't answer" do
      og_responds
      google_routes_stub.to_timeout
      tour
      clear_enqueued_jobs
      expect(refresh).to(include('stop_count' => 4, 'travel' => nil))
      retries = -> { enqueued_jobs.count { |job| job[:job] == described_class } }
      expect(retries.call).to(eq(1))

      last_try = described_class.new(tenant:, id: tour.id)
      last_try.executions = described_class::TRAVEL_TIME_ATTEMPTS - 1
      clear_enqueued_jobs
      last_try.perform_now
      expect(retries.call).to(eq(0))
    end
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
