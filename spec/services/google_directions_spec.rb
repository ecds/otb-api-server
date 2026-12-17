# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(GoogleDirections) do
  def leg(mode)
    described_class.new([33.749, -84.388], [BigDecimal('33.75'), BigDecimal('-84.389')], mode).leg
  end

  it 'gives the time when Google has a route' do
    expect(leg('bicycling')).to(have_attributes(seconds: 3736, problem: nil))
  end

  it 'asks for one trip, by our travel mode' do
    leg('transit')
    place = ->(latitude, longitude) { [{ waypoint: { location: { latLng: { latitude:, longitude: } } } }] }
    expect(a_request(:post, GoogleRoutes::URL).with(
      headers: { 'X-Goog-FieldMask' => 'status,condition,duration', 'X-Goog-Api-Key' => 'fake-key' },
      body: { origins: place.call(33.749, -84.388), destinations: place.call(33.75, -84.389), travelMode: 'TRANSIT' },
    )).to(have_been_made.once)
  end

  it "can't reach the real Google from the specs" do
    WebMock.reset!
    expect { leg('driving') }.to(raise_error(WebMock::NetConnectNotAllowedError))
  end

  it 'counts two stops in the same place as no time at all' do
    google_routes_responds('DRIVE', { status: {}, condition: 'ROUTE_EXISTS' })
    expect(leg('driving')).to(have_attributes(seconds: 0, problem: nil))
  end

  it 'says there is no route' do
    expect(leg('walking')).to(have_attributes(seconds: nil, problem: :no_route, status: 'ROUTE_NOT_FOUND'))
  end

  it 'says Google turned it down, and why' do
    expect(leg('driving')).to(have_attributes(problem: :refused, status: 'INVALID_ARGUMENT'))
  end

  it "says Google couldn't be reached on a timeout, a non-JSON answer or a passing refusal" do
    google_routes_stub.to_timeout
    expect(leg('bicycling').problem).to(eq(:unreachable))
    google_routes_stub.to_return(status: 502, body: '<html>Bad gateway</html>', headers: { 'Content-Type' => 'text/html' })
    expect(leg('bicycling').problem).to(eq(:unreachable))
    google_routes_stub.to_return(status: 502, body: '<html>', headers: { 'Content-Type' => 'application/json' })
    expect(leg('bicycling').problem).to(eq(:unreachable))
    google_routes_responds(nil, { error: { code: 429, status: 'RESOURCE_EXHAUSTED' } })
    expect(leg('bicycling').problem).to(eq(:unreachable))
  end
end
