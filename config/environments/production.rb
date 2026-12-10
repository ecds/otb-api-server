# frozen_string_literal: true

Rails.application.configure do
  config.hosts = nil
  Rails.application.routes.default_url_options[:host] = 'https://api.opentour.site'
  # Settings specified here will take precedence over those in config/application.rb.

  # Store uploaded files on the local file system in a temporary directory.
  config.active_storage.service = :production

  # Code is not reloaded between requests.
  config.cache_classes = true

  config.force_ssl = false

  # Eager load code on boot. This eager loads most of Rails and
  # your application in memory, allowing both threaded web servers
  # and those relying on copy on write to perform better.
  # Rake tasks automatically ignore this option for performance.
  config.eager_load = true

  # Full error reports are disabled and caching is turned on.
  config.consider_all_requests_local       = false
  config.action_controller.perform_caching = true

  # Attempt to read encrypted secrets from `config/secrets.yml.enc`.
  # Requires an encryption key in `ENV["RAILS_MASTER_KEY"]` or
  # `config/secrets.yml.key`.
  config.read_encrypted_secrets = true

  # Disable serving static files from the `/public` folder by default since
  # Apache or NGINX already handles this.
  config.public_file_server.enabled = ENV['RAILS_SERVE_STATIC_FILES'].present?

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.action_controller.asset_host = 'http://assets.example.com'

  # Specifies the header that your server uses for sending files.
  # config.action_dispatch.x_sendfile_header = 'X-Sendfile' # for Apache
  # config.action_dispatch.x_sendfile_header = 'X-Accel-Redirect' # for NGINX

  # Mount Action Cable outside main process or domain
  # config.action_cable.mount_path = nil
  # config.action_cable.url = 'wss://example.com/cable'
  # config.action_cable.allowed_request_origins = [ 'http://example.com', /http:\/\/example.*/ ]

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  # config.force_ssl = true

  # One "Completed ... in Nms" line per request, so slow requests show up.
  # LOG_LEVEL overrides it, e.g. "error" to go quiet again.
  config.log_level = ENV.fetch('LOG_LEVEL', 'info').to_sym
  config.active_record.logger = nil
  # Request id and client IP on each line, to follow a request and spot floods.
  config.log_tags = [:request_id, :remote_ip]
  # The load balancer checks this every few seconds; keep it out of the log.
  config.silence_healthcheck_path = '/health'

  # Use a different cache store in production.
  # config.cache_store = :mem_cache_store

  # Use a real queuing backend for Active Job (and separate queues per environment)
  # config.active_job.queue_adapter     = :resque
  # config.active_job.queue_name_prefix = "open_tour_api_#{Rails.env}"
  config.action_mailer.perform_caching = false
  # Kill switch: set DISABLE_EMAIL=true in the task environment to stop all outgoing mail.
  config.action_mailer.perform_deliveries = ENV['DISABLE_EMAIL'] != 'true'

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Use the Amazon SESV2 API in the us-east-1 region
  config.action_mailer.delivery_method = :ses_v2
  config.action_mailer.ses_v2_settings = {
    credentials: Aws::Credentials.new(
      Rails.application.credentials.dig(:s3Staging, :access_key_id),
      Rails.application.credentials.dig(:s3Staging, :secret_access_key),
    ),
    region: 'us-east-1',

  }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Send deprecation notices to registered listeners.
  config.active_support.deprecation = :notify

  # Use default logging formatter so that PID and timestamp are not suppressed.
  config.log_formatter = Logger::Formatter.new

  # Use a different logger for distributed setups.
  # require 'syslog/logger'
  # config.logger = ActiveSupport::TaggedLogging.new(Syslog::Logger.new 'app-name')

  if ENV['RAILS_LOG_TO_STDOUT'].present?
    logger = ActiveSupport::Logger.new($stdout)
    logger.formatter = config.log_formatter
    config.logger    = ActiveSupport::TaggedLogging.new(logger)
  end

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  ENV['BASE_URL'] = 'https://api.opentour.site'
  ENV['INSECURE_IMAGE_BASE_URL'] = 'http://otbimages.ecdsdev.org'
end
