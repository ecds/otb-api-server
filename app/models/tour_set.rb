# frozen_string_literal: true

# Model class for tour sets. This is the main model for "instances" of Open Tour Builder.
class TourSet < ApplicationRecord
  include Searchable

  # Subdomains of opentour.site that point somewhere other than a tour
  # site, or that the app uses itself. A site's address comes from its
  # name, so these names can't be used for one.
  RESERVED_SUBDIRS = ['admin', 'api', 'dev', 'docs', 'mail', 'public', 'staging', 'static', 'www'].freeze

  before_validation :compute_subdir
  validate :subdir_available, if: :will_save_change_to_subdir?
  before_save :rename_tenant_schema, if: :renaming_tenant?
  before_save :attach_file
  after_create :create_tenant
  after_create :create_defaults
  before_destroy :drop_tenant

  validates :name, presence: true, uniqueness: true

  has_one_attached 'logo'

  has_many :tour_set_admins, dependent: :destroy
  has_many :admins, through: :tour_set_admins, source: :user
  has_many :subdir_histories, class_name: 'TourSetSubdirHistory', dependent: :destroy

  def published_tours
    tour_summaries.map { |t| t.except(:center, :is_geo) }
  end

  def mapable_tours
    tour_summaries.select { |t| t[:is_geo] }.map { |t| t.except(:location, :is_geo) }
  end

  # Published tours with stops, read in one go per site and kept for this
  # object: listing every site asks for these several times each, and the
  # bounds need every stop.
  def tour_summaries
    @tour_summaries ||= Apartment::Tenant.switch(subdir) do
      Tour.published.includes(:map_overlay, tour_stops: :stop).filter_map do |t|
        bounds = t.listing_bounds
        next unless bounds

        center = { lat: bounds[:centerLat], lng: bounds[:centerLng] }
        { title: t.title, slug: t.slug, location: center, center:, is_geo: t.is_geo }
      end
    end
  rescue Apartment::TenantNotFound => _e
    logger.warn('Tenant not found.')
    []
  end

  def logo_url
    Apartment::Tenant.switch!('public')
    return logo.url if logo.attached?

    nil
  end

  def should_index?
    tour_summaries.any?
  end

  def preview_data
    {
      id:,
      description:,
      external_url:,
      footer_logo:,
      name:,
      logo_url:,
      matomo_id:,
      notes:,
      subdir:,
    }
  end

  def search_data
    {
      **preview_data,
      mapable_tours:,
      published_tours:,
    }
  end

  def admin_data
    {
      **preview_data,
      admins: tour_set_admins.map { |ta| { id: ta.id, display_name: ta.user.display_name || ta.user.email } },
      tour_authors:,
    }
  end

  private

  def compute_subdir
    self.subdir = name.parameterize_intl if name.present? && (new_record? || will_save_change_to_name?)
  end

  def subdir_available
    if RESERVED_SUBDIRS.include?(subdir)
      errors.add(:base, "The address \"#{subdir}\" is reserved for OpenTour itself. Choose a different site name.")
      return
    end

    return unless TourSet.where(subdir:).where.not(id:).exists? ||
      TourSetSubdirHistory.where(subdir:).exists?

    errors.add(:subdir, 'is already in use')
  end

  def renaming_tenant?
    !new_record? && will_save_change_to_subdir? && subdir_was.present?
  end

  # Postgres schema rename is metadata-only (no data copy) and, since this
  # runs inside the same before_save transaction as the record's own update,
  # rolls back automatically if anything else in this save fails.
  def rename_tenant_schema
    old_subdir = subdir_was
    ActiveRecord::Base.connection.execute(
      %(ALTER SCHEMA "#{old_subdir}" RENAME TO "#{subdir}"),
    )
    subdir_histories.create!(subdir: old_subdir)
  end

  def create_tenant
    Apartment::Tenant.create(subdir)
    versions = ActiveRecord::Base.connection.select_values('SELECT version FROM schema_migrations')
    Apartment::Tenant.switch!(subdir)
    versions.each do |version|
      ActiveRecord::Base.connection.execute(
        "INSERT INTO schema_migrations (version) VALUES ('#{version}') ON CONFLICT DO NOTHING",
      )
    end
    create_search_indexes
    Apartment::Tenant.reset
  end

  # Builds the new site's empty search indexes with the app's mappings.
  # Otherwise the first record indexed makes Elasticsearch create the index
  # and guess the field types, and slugs become text that exact lookups miss.
  def create_search_indexes
    # Searchable models kept in each site's schema, each with its own index.
    [Tour, VoiceOver].each(&:reindex)
  rescue StandardError => e
    Rails.logger.error("Could not create search indexes for #{subdir}: #{e.message}")
  end

  def create_defaults
    # Apartment::Tenant.reset
    # themes = Theme.all.collect(&:title)
    Apartment::Tenant.switch!(subdir)
    Mode.create([
      { title: 'BICYCLING', icon: 'bicycle' },
      { title: 'DRIVING', icon: 'car' },
      { title: 'TRANSIT', icon: 'subway' },
      { title: 'WALKING', icon: 'walking' },
    ])
    Apartment::Tenant.switch!('public')
    # themes.each do |t|
    #   Theme.create(title: t)
    # end
  end

  def drop_tenant
    Apartment::Tenant.drop(subdir)
  end

  def tmp_file_path
    return if logo_title.nil?

    Rails.root.join('public', 'storage', 'tmp', logo_title)
  end

  #
  # Create and attach file from Base64 string.
  #
  # This should only be called once when a new medium object is created via the API
  # It assumes
  #
  # Some code taken from https://github.com/rootstrap/active-storage-base64/blob/v1.2.0/lib/active_storage_support/base64_attach.rb#L17-L32
  #
  #
  def attach_file
    return if base_sixty_four.nil? && !logo.attached?
    return if !will_save_change_to_base_sixty_four? && logo.attached?

    if base_sixty_four.nil? && logo.attached?
      logo.purge
    else
      _, self.base_sixty_four = base_sixty_four.split(',')

      return if base_sixty_four.nil?

      File.open(tmp_file_path, 'wb') do |f|
        f.write(Base64.decode64(base_sixty_four))
      end

      image = MiniMagick::Image.open(tmp_file_path)

      if image[:height] > 80
        image.resize('300x80')
        image.write(tmp_file_path)
      end

      logo.attach(
        io: File.open(tmp_file_path),
        filename: logo_title,
      )
    end
  end

  def tour_authors
    Apartment::Tenant.switch!(subdir)
    TourAuthor.all.map do |ta|
      user = ta.user.display_name || ta.user.email
      {
        id: ta.id,
        user:,
        tour: ta.tour.title,
        student: ta.student,
        may_create_tour: ta.user.current_tenant_tour_creator?,
      }
    end.sort_by { |ta| ta[:user] }
  end
end
