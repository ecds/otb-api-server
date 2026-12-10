# frozen_string_literal: true

# Calls to other services (video providers, link checks, thumbnails) run
# while the request waits. Without a limit, one slow service can hold a web
# thread for minutes; calls that pass their own timeout keep it.
HTTParty::Basement.default_timeout(ENV.fetch('HTTP_TIMEOUT', 10).to_i)
