# frozen_string_literal: true

# Asks Google's Routes API how long it takes to get from one place to another.
class GoogleDirections
  # One leg's travel time in seconds, or why there isn't one: :no_route (Google
  # found no way there), :refused (Google turned the request down; `status`
  # says why), :unreachable (no usable answer from Google), or :over_limit
  # (not asked, because today's requests are used up; see DailyLimit).
  Leg = Struct.new(:seconds, :problem, :status, keyword_init: true)

  URL = 'https://routes.googleapis.com/distanceMatrix/v2:computeRouteMatrix'
  TIMEOUT = 10

  # Our travel modes and Google's names for them.
  MODES = {
    'bicycling' => 'BICYCLE',
    'driving' => 'DRIVE',
    'transit' => 'TRANSIT',
    'walking' => 'WALK',
  }.freeze

  # Refusals that can go away on their own, so they're treated like Google
  # not answering and retried on the next save.
  TRANSIENT_STATUSES = ['DEADLINE_EXCEEDED', 'INTERNAL', 'RESOURCE_EXHAUSTED', 'UNAVAILABLE', 'UNKNOWN'].freeze

  # origin and destination are [lat, lng] pairs.
  def initialize(origin, destination, mode)
    @origin = origin
    @destination = destination
    @mode = mode
  end

  def leg
    return Leg.new(problem: :over_limit) unless DailyLimit.take

    answer = fetch
    return Leg.new(problem: :unreachable) if answer.nil?

    refusal = answer.dig(:error, :status)
    return Leg.new(problem: :unreachable) if TRANSIENT_STATUSES.include?(refusal)
    return Leg.new(problem: :refused, status: refusal) if answer[:error]
    # Google writes durations like "1673s".
    return Leg.new(seconds: answer[:duration].to_i) if answer[:condition] == 'ROUTE_EXISTS'

    Leg.new(problem: :no_route, status: answer[:condition] || answer.dig(:status, :message))
  end

  private

  # Google answers with a list: one item per pair of places, or one error. Nil
  # when Google can't be reached or answers with anything else.
  def fetch
    response = HTTParty.post(URL, headers:, body: body.to_json, timeout: TIMEOUT)
    answer = Array.wrap(response.parsed_response).first
    answer.with_indifferent_access if answer.is_a?(Hash)
  rescue HTTParty::Error, JSON::ParserError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => e
    Rails.logger.error("Google Directions failed: #{e.class}: #{e.message}")
    nil
  end

  def headers
    {
      'Content-Type' => 'application/json',
      'X-Goog-Api-Key' => Rails.env.test? ? 'fake-key' : Rails.application.credentials.dig(:g_maps_key),
      # Without status, every answer looks like it worked.
      'X-Goog-FieldMask' => 'status,condition,duration',
    }
  end

  def body
    { origins: [waypoint(@origin)], destinations: [waypoint(@destination)], travelMode: MODES.fetch(@mode, @mode.upcase) }
  end

  def waypoint((lat, lng))
    { waypoint: { location: { latLng: { latitude: lat.to_f, longitude: lng.to_f } } } }
  end
end
