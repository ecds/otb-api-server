# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(OpenGeographies::TravelTime) do
  let(:points) { [[33.7, -84.3], [33.8, -84.4], [33.9, -84.5]] }

  def google_answers(*legs)
    responses = legs.map do |seconds|
      element = seconds ? { status: 'OK', duration: { value: seconds } } : { status: 'ZERO_RESULTS' }
      { status: 200, body: { status: 'OK', rows: [{ elements: [element] }] }.to_json, headers: { 'Content-Type' => 'application/json' } }
    end
    stub_request(:get, /maps\.googleapis\.com/).to_return(*responses)
  end

  it 'adds up the time between each stop and the next' do
    google_answers(600, 900)
    expect(described_class.new(points, 'driving').call.seconds).to(eq(1500))
    expect(a_request(:get, /maps\.googleapis\.com.*destinations=33\.8.*origins=33\.7/)).to(have_been_made.once)
  end

  it 'has no time, and stops asking, when a leg has none' do
    google_answers(nil, 900)
    travel_time = described_class.new(points, 'driving').call
    expect(travel_time.seconds).to(be_nil)
    expect(travel_time.retry?).to(be(false))
    expect(a_request(:get, /maps\.googleapis\.com/)).to(have_been_made.once)
  end

  it "can be retried when Google doesn't answer" do
    stub_request(:get, /maps\.googleapis\.com/).to_timeout
    expect(described_class.new(points, 'driving').call).to(have_attributes(seconds: nil, retry?: true))
  end

  it 'asks nothing for a tour with one stop' do
    expect(described_class.new(points.first(1), 'driving').call).to(have_attributes(seconds: nil, retry?: false))
    expect(a_request(:get, /maps\.googleapis\.com/)).not_to(have_been_made)
  end
end
