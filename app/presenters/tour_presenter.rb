# frozen_string_literal: true

class TourPresenter
  # The parts of an Open Geographies preview that replace the tour's own. The
  # tour's description, media and splash only fill gaps (see
  # fill_tour_content). The rest (problems, context, sanitized HTML, ...) is
  # for the admin.
  OPEN_GEOGRAPHIES_FIELDS = [:bounds, :stops, :stop_count].freeze

  def initialize(record, tour_set)
    @record = record
    @tour_set = tour_set
  end

  def as_json(*)
    @data = @record.to_h

    merge_open_geographies if @record['open_geographies_endpoint'].present?

    { tour: @data.as_json, tour_set: @tour_set.as_json }
  end

  private

  # Fetched (and cached briefly) by OpenGeographies::Source, which the admin
  # preview shares. If the source can't be read, the tour is served without
  # its Open Geographies content rather than failing.
  def merge_open_geographies
    preview = OpenGeographies::Source.new(@record['open_geographies_endpoint']).call
    og_data = preview.slice(*OPEN_GEOGRAPHIES_FIELDS)
    og_data[:stops] = og_data[:stops].map { |stop| stop.except(:description_html) }
    @data = @data.as_json.merge(og_data.deep_stringify_keys)
    fill_tour_content(preview[:tour] || {})
  rescue OpenGeographies::Source::Error => e
    Rails.logger.error("Open Geographies #{@record["open_geographies_endpoint"]} failed: #{e.message}")
  end

  # The tour's description, media and splash come from Open Geographies only
  # where OpenTour has none of its own. Stops always come from Open Geographies.
  def fill_tour_content(og_tour)
    fill_description(og_tour[:description]) if og_tour[:description].present? && blank_html?(@data['description'])
    @data['media'] = og_tour[:media].as_json if og_tour[:media].present? && @data['media'].blank?
    @data['splash'] = og_tour[:splash].as_json if og_tour[:splash].present? && default_splash?
  end

  def fill_description(description)
    sanitized = HtmlSanitizer.accessible(description)
    @data['description'] = description
    @data['sanitized_description'] = sanitized
    @data['meta_description'] = sanitized if @data['meta_description'].blank?
  end

  # An emptied rich text field still holds markup, such as "<p><br></p>".
  def blank_html?(html)
    fragment = Nokogiri::HTML5.fragment(html.to_s)
    fragment.text.blank? && fragment.at_css('img, iframe, video, audio').nil?
  end

  def default_splash?
    url = @data.dig('splash', 'url')
    url.blank? || url == Tour::DEFAULT_SPLASH[:url]
  end
end
