# frozen_string_literal: true

require 'rails_helper'

RSpec.describe(GoogleDirections::DailyLimit) do
  include ActiveSupport::Testing::TimeHelpers

  def ask
    GoogleDirections.new([33.749, -84.388], [33.75, -84.389], 'bicycling').leg
  end

  def limit_to(number)
    allow(ENV).to(receive(:fetch).and_call_original)
    allow(ENV).to(receive(:fetch).with('GOOGLE_DIRECTIONS_DAILY_LIMIT', anything).and_return(number.to_s))
  end

  it 'stops asking Google once the day is used up, and logs it once' do
    limit_to(2)
    allow(Rails.logger).to(receive(:error))
    expect(Array.new(4) { ask.problem }).to(eq([nil, nil, :over_limit, :over_limit]))
    expect(a_request(:post, GoogleRoutes::URL)).to(have_been_made.twice)
    expect(Rails.logger).to(have_received(:error).once)
  end

  it 'starts again the next day' do
    travel_to(1.day.from_now) { described_class.reset }
    limit_to(1)
    expect(Array.new(2) { ask.problem }).to(eq([nil, :over_limit]))
    travel_to(1.day.from_now) { expect(ask.problem).to(be_nil) }
  end

  it 'can turn the requests off' do
    limit_to(0)
    expect(ask.problem).to(eq(:over_limit))
    expect(a_request(:post, GoogleRoutes::URL)).not_to(have_been_made)
  end

  it "doesn't ask when the requests can't be counted" do
    allow(Sidekiq).to(receive(:redis).and_raise(RedisClient::CannotConnectError))
    expect(ask.problem).to(eq(:over_limit))
    expect(a_request(:post, GoogleRoutes::URL)).not_to(have_been_made)
  end
end
