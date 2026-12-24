class Rack::Attack

  # `Rack::Attack` is configured to use the `Rails.cache` value by default,
  # but you can override that by setting the `Rack::Attack.cache.store` value
  Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

  # Allow all local traffic
#  whitelist('allow-localhost') do |req|
#    '127.0.0.1' == req.ip || '::1' == req.ip
#  end

  AI_PATH = %r{\A(?:/agent|/nodes/full_search_with_summary|/nodes/[^/]+/magic_append)\z}.freeze

  # zencephalon's build renders ~17 pages/s from one IP. A throttled fetch there
  # used to get cached as a permanent 404, so authenticated callers skip the general
  # limit, while login and Anthropic-backed routes stay throttled.
  safelist('authenticated') do |req|
    next false if req.path == '/login' || AI_PATH.match?(req.path)

    token = req.get_header('HTTP_AUTHORIZATION')
    token.present? && (ApiToken.active.exists?(token: token) || User.exists?(api_key: token))
  end

  throttle('login/ip', limit: 10, period: 60) do |req|
    req.ip if req.post? && req.path == '/login'
  end

  throttle('ai/ip', limit: 20, period: 60) do |req|
    req.ip if AI_PATH.match?(req.path)
  end

  # Allow an IP address to make 20 requests every 5 seconds
  throttle('req/ip', limit: 20, period: 5) do |req|
    req.ip
  end

  # Send the following response to throttled clients
  self.throttled_responder = ->(req) {
    retry_after = (req.env['rack.attack.match_data'] || {})[:period]
    [
      429,
      {'content-type' => 'application/json', 'retry-after' => retry_after.to_s},
      [{error: "Throttle limit reached. Retry later."}.to_json]
    ]
  }
end
