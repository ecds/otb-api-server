# frozen_string_literal: true

# Stands in for Google's Routes API, which times the trip between two places.
module GoogleRoutes
  URL = 'https://routes.googleapis.com/distanceMatrix/v2:computeRouteMatrix'

  # Answers in order, one per request, for one of Google's travel modes or any.
  def google_routes_responds(mode, *answers)
    responses = answers.map do |answer|
      { status: answer.dig(:error, :code) || 200, body: [answer].to_json, headers: { 'Content-Type' => 'application/json' } }
    end
    google_routes_stub(mode).to_return(*responses)
  end

  def google_routes_stub(mode = nil)
    stub = stub_request(:post, URL)
    mode ? stub.with(body: hash_including(travelMode: mode)) : stub
  end
end

RSpec.configure { |config| config.include(GoogleRoutes) }
