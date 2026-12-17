# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(V4::Public::ToursController, type: :controller) do
  let(:tour_set) { create(:tour_set) }

  def clean_reindex
    begin
      Tour.search_index.delete
    rescue StandardError
      nil
    end
    Tour.reindex
  end

  before do
    Apartment::Tenant.switch!(tour_set.subdir)
    clean_reindex
  end

  describe 'GET #index' do
    it 'returns 404 when no tours exist' do
      clean_reindex
      get :index, params: { tenant: tour_set.subdir }
      expect(response.status).to(eq(404))
    end

    it 'returns 200 and only published tours when unauthenticated' do
      create(:tour_with_stops, published: true)
      create(:tour, published: false)
      clean_reindex
      get :index, params: { tenant: tour_set.subdir }
      expect(response.status).to(eq(200))
      expect(v4_json[:tours].count).to(eq(Tour.published.count))
    end

    it 'returns all tours when requested by tenant admin' do
      create_list(:tour, 3, published: false)
      user = create(:user, super: false)
      user.tour_sets << tour_set
      signed_cookie(user)
      clean_reindex
      get :index, params: { tenant: tour_set.subdir }
      expect(v4_json[:tours].count).to(eq(Tour.count))
    end

    describe 'a tour with stops from Open Geographies' do
      let(:card) do
        {
          splash: { title: 'Cover', caption: nil, url: 'https://og.example.org/a.jpg' },
          stop_count: 4,
          bounds: { centerLat: 33.2, centerLng: -83.3, north: 33.8, south: 32.6, east: -82.8, west: -83.8 },
        }
      end

      def listed(**attributes)
        tour = create(:tour, published: true, open_geographies_endpoint: 'http://og.ecds.io', **attributes)
        tour.update!(open_geographies_card: card)
        clean_reindex
        get(:index, params: { tenant: tour_set.subdir })
        v4_json[:tours].find { |t| t[:id] == tour.id }
      end

      it 'shows the saved picture, stop count and bounds without fetching' do
        shown = listed
        expect(shown).to(include(card))
        expect(shown).not_to(have_key(:open_geographies_card))
        expect(a_request(:get, 'http://og.ecds.io')).not_to(have_been_made)
      end

      it 'shows the saved times' do
        card.merge!(read_seconds: 780, travel: { mode: 'driving', seconds: 4500 })
        shown = listed(mode: Mode.find_by(title: 'DRIVING'))
        expect(shown).to(include(read_duration: '13 minutes reading', travel_duration: 'About 1 hour driving'))
      end

      it "doesn't show a travel time worked out for another travel mode" do
        card.merge!(travel: { mode: 'driving', seconds: 4500 })
        expect(listed(mode: Mode.find_by(title: 'WALKING'))[:travel_duration]).to(eq(' walking'))
      end

      it 'shows no travel time when Google found no route' do
        card.merge!(travel: { mode: 'driving', seconds: nil })
        expect(listed(mode: Mode.find_by(title: 'DRIVING'))[:travel_duration]).to(eq(' driving'))
      end

      it "keeps the tour's own picture" do
        medium = create(:medium)
        shown = listed(medium:)
        expect(shown[:splash][:title]).to(eq(medium.title))
        expect(shown[:stop_count]).to(eq(4))
      end
    end

    it 'returns only published tours plus authored tours for a non-admin user' do
      published_tour = create(:tour, published: true)
      authored_unpublished = create_list(:tour, 3, published: false)
      other_unpublished = create(:tour, published: false)
      user = create(:user, super: false, tour_sets: [])
      user.tours << [published_tour, authored_unpublished.first, authored_unpublished.last]
      signed_cookie(user)
      clean_reindex
      get :index, params: { tenant: tour_set.subdir }
      expect(v4_json[:tours].count).to(be < Tour.count)
      expect(v4_json[:tours].count).to(eq([*user.tours, *Tour.published].uniq.count))
      expect(v4_json[:tours].map { |t| t[:id] }).not_to(include(other_unpublished.id))
    end
  end

  describe 'GET #show' do
    it 'returns 404 when tour is not published' do
      tour = create(:tour, published: false)
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slug }
      expect(response.status).to(eq(404))
      expect(v4_json[:errors].first).to(eq('Not found'))
    end

    it 'returns 200 when requested by tenant admin and tour is unpublished' do
      tour = create(:tour, published: false)
      user = create(:user)
      user.tour_sets << tour_set
      signed_cookie(user)
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slug }
      expect(response.status).to(eq(200))
      expect(v4_json[:tour][:title]).to(eq(tour.title))
    end

    it 'returns 200 when requested by tour author and tour is unpublished' do
      tour = create(:tour, published: false)
      user = create(:user, tour_sets: [])
      user.tours << tour
      signed_cookie(user)
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slug }
      expect(response.status).to(eq(200))
      expect(v4_json[:tour][:title]).to(eq(tour.title))
    end

    it 'returns 200 when requested by slug' do
      tour = create(:tour, published: true)
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slug }
      expect(response.status).to(eq(200))
      expect(v4_json[:tour][:title]).to(eq(tour.title))
    end

    it 'returns tour when requested by an old slug after title change' do
      tour = create(:tour, published: true)
      original_slug = tour.slugs.first.slug
      tour.update(title: Faker::Movies::HitchhikersGuideToTheGalaxy.location)
      clean_reindex
      expect(tour.slugs.count).to(eq(2))
      get :show, params: { tenant: tour_set.subdir, slug: original_slug }
      expect(response.status).to(eq(200))
      expect(v4_json[:tour][:title]).to(eq(tour.title))
      expect(v4_json[:tour][:slug]).not_to(eq(original_slug))
    end

    it 'returns stops from an Open Geographies endpoint' do
      tour = create(:tour, published: true, open_geographies: true, open_geographies_endpoint: 'http://og.ecds.io')
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug }
      # expect(v4_json[:tour][:stops]).to(eq(['Open Geographies']))
      expect(v4_json[:tour][:stop_count]).to(eq(4))
      expect(v4_json[:tour][:bounds]).to(eq({
        west: -83.8150232,
        east: -82.88327699999999,
        south: 32.6648851,
        north: 33.8113142,
        centerLat: 33.238099649999995,
        centerLng: -83.3491501,
      }))
      expect(v4_json[:tour][:title]).to(eq(tour.title))
      # Listed out of order in the fixture; shown in Open Geographies order.
      expect(v4_json[:tour][:stops].pluck(:title)).to(eq([
        'Oconee Baptist', 'Hardison Baptist', 'Adgateville Baptist', 'Antioch Baptist',
      ]))
      expect(v4_json[:tour][:stops].pluck(:position)).to(eq([1, 2, 3, 4]))
    end

    describe 'tour content from Open Geographies' do
      let(:og_image) { { uuid: 'og-1', name: 'Map of the tour', content_url: 'https://og.example.org/1.jpg', thumbnail: 'https://og.example.org/1-t.jpg' } }

      def show_tour(attributes: {}, document: {}, **options)
        fixture = JSON.parse(file_fixture('open_geographies.json').read)
        body = fixture.merge({ description: '<p>From Open Geographies.</p>', media: [og_image] }.merge(document).deep_stringify_keys)
        url = "https://og.example.org/tours/#{SecureRandom.hex(4)}"
        stub_request(:get, url).to_return(status: 200, body: body.to_json)
        tour = create(:tour, published: true, open_geographies: true, open_geographies_endpoint: url, stops: [], **attributes)
        tour.tour_media.create!(medium: options[:medium], position: 1) if options[:medium]
        clean_reindex
        get(:show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug })
        v4_json[:tour]
      end

      it 'fills in a blank description, media and splash' do
        shown = show_tour(attributes: { description: '<p><br></p>', meta_description: nil })
        expect(shown[:description]).to(eq('<p>From Open Geographies.</p>'))
        expect(shown[:sanitized_description]).to(eq('From Open Geographies.'))
        expect(shown[:meta_description]).to(eq('From Open Geographies.'))
        expect(shown[:media].pluck(:title)).to(eq(['Map of the tour']))
        expect(shown[:splash]).to(eq(title: 'Map of the tour', caption: nil, url: 'https://og.example.org/1.jpg'))
      end

      it "keeps the tour's own description, media and splash" do
        medium = create(:medium)
        shown = show_tour(attributes: { description: '<p>From OpenTour.</p>', meta_description: 'Short.', medium: }, medium:)
        expect(shown[:description]).to(eq('<p>From OpenTour.</p>'))
        expect(shown[:sanitized_description]).to(eq('From OpenTour.'))
        expect(shown[:meta_description]).to(eq('Short.'))
        expect(shown[:media].pluck(:id)).to(eq([medium.id]))
        expect(shown[:splash][:title]).to(eq(medium.title))
      end

      it 'refreshes the saved card only when Open Geographies has changed' do
        allow(RefreshOpenGeographiesCardJob).to(receive(:perform_later))
        shown = show_tour
        expect(shown).not_to(have_key(:open_geographies_card))
        tour = Tour.last
        expect(RefreshOpenGeographiesCardJob).to(have_received(:perform_later).with(tenant: tour_set.subdir, id: tour.id).twice)

        RefreshOpenGeographiesCardJob.perform_now(tenant: tour_set.subdir, id: tour.id)
        clean_reindex
        get :show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug }
        expect(RefreshOpenGeographiesCardJob).to(have_received(:perform_later).twice)
      end

      it 'refreshes the saved card at most once every few minutes' do
        extend(ActiveSupport::Testing::TimeHelpers)
        store = ActiveSupport::Cache::FileStore.new(Dir.mktmpdir)
        allow(Rails).to(receive(:cache).and_return(store))
        show_tour
        tour = Tour.last
        view = -> { get(:show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug }) }
        allow(RefreshOpenGeographiesCardJob).to(receive(:perform_later))
        view.call
        expect(RefreshOpenGeographiesCardJob).not_to(have_received(:perform_later))
        travel_to(6.minutes.from_now) { 2.times { view.call } }
        expect(RefreshOpenGeographiesCardJob).to(have_received(:perform_later).once)
      end

      it 'still serves the tour when the refresh cannot be queued' do
        show_tour
        allow(RefreshOpenGeographiesCardJob).to(receive(:perform_later).and_raise(RedisClient::CannotConnectError))
        get :show, params: { tenant: tour_set.subdir, slug: Tour.last.slugs.first.slug }
        expect(response.status).to(eq(200))
        expect(v4_json[:tour][:stop_count]).to(eq(4))
      end

      it 'leaves the tour as it is when Open Geographies has only stops' do
        shown = show_tour(attributes: { description: nil }, document: { description: nil, media: nil })
        expect(shown[:description]).to(be_nil)
        expect(shown[:media]).to(be_empty)
        expect(shown[:stop_count]).to(eq(4))
      end
    end

    it 'leaves admin-only Open Geographies details out of the public tour' do
      tour = create(:tour, published: true, open_geographies: true, open_geographies_endpoint: 'http://og.ecds.io')
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug }
      expect(v4_json[:tour]).not_to(include(:problems, :context, :version, :fetched_at))
      expect(v4_json[:tour][:stops].first).not_to(have_key(:description_html))
    end

    it 'still serves the tour when Open Geographies is unavailable' do
      stub_request(:get, 'https://og.example.org/down').to_return(status: 503)
      tour = create(:tour, published: true, open_geographies: true, open_geographies_endpoint: 'https://og.example.org/down')
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug }
      expect(response.status).to(eq(200))
      expect(v4_json[:tour][:title]).to(eq(tour.title))
    end

    it 'still serves the tour when Open Geographies times out' do
      stub_request(:get, 'https://og.example.org/slow').to_timeout
      tour = create(:tour, published: true, open_geographies: true, open_geographies_endpoint: 'https://og.example.org/slow')
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug }
      expect(response.status).to(eq(200))
    end

    it 'includes durations for published tour' do
      tour = create(:tour, mode: Mode.find_by(title: 'BICYCLING'), stops: create_list(:stop, 5), published: false)
      tour.stops.each { |stop| stop.update(description: Faker::Lorem.words(number: 400).join(' ')) }
      tour.update(published: true)
      clean_reindex
      get :show, params: { tenant: tour_set.subdir, slug: tour.slugs.first.slug }

      expect(v4_json[:tour][:travel_duration]).to(eq('About 4 hours bicycling'))
      expect(v4_json[:tour][:read_duration]).to(eq('10 minutes reading'))
    end
  end
end
