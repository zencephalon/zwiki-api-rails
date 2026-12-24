require 'rails_helper'

# The clients send the raw token in Authorization, with no scheme prefix.
RSpec.describe "Authentication", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { User.create!(name: 'Auth', email: 'auth@example.com', password: 'password') }

  before { Rack::Attack.reset! }

  def expect_rejected
    expect(response).to have_http_status(:unauthorized)
    expect(response.body).to eq('Bad credentials')
    expect(response.headers['WWW-Authenticate']).to eq('Token realm="Application"')
  end

  describe "the Authorization header" do
    it "accepts the raw token and records when it was used" do
      token = user.create_full_access_token

      get "/users/me", headers: { 'Authorization' => token.token }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to eq(
        'id' => user.id, 'name' => 'Auth', 'email' => 'auth@example.com', 'root_id' => user.root_id
      )
      expect(token.reload.last_used_at).to be_within(1.minute).of(Time.current)
    end

    it "accepts a legacy api_key with full access" do
      post "/nodes", params: { content: "# Legacy" }, headers: { 'Authorization' => user.api_key }, as: :json

      expect(response).to have_http_status(:created)
    end

    it "rejects a Bearer or Token prefix" do
      token = user.create_full_access_token.token

      ["Bearer #{token}", "Token #{token}", "Token token=\"#{token}\""].each do |value|
        get "/users/me", headers: { 'Authorization' => value }
        expect_rejected
      end
    end

    it "rejects a missing, unknown or expired token" do
      get "/users/me"
      expect_rejected

      get "/users/me", headers: { 'Authorization' => 'unknown' }
      expect_rejected

      expired = user.create_full_access_token
      travel_to(ApiToken::FULL_ACCESS_EXPIRY.from_now + 1.day) do
        get "/users/me", headers: { 'Authorization' => expired.token }
        expect_rejected
      end
    end

    it "refuses writes from a read-only token but allows reads" do
      node = user.nodes.create!(content: "# Mine\n\nbody")
      auth = { 'Authorization' => user.create_read_only_token.token }
      path = "/nodes/#{CGI.escape(node.short_id)}"

      get path, headers: auth
      expect(response).to have_http_status(:ok)

      [[:post, "/nodes"], [:put, path], [:post, "#{path}/append"], [:delete, path]].each do |verb, url|
        send(verb, url, params: { content: "# Changed", text: "x", version: 99 }, headers: auth, as: :json)
        expect(response).to have_http_status(:forbidden), "#{verb} #{url} returned #{response.status}"
        expect(JSON.parse(response.body)).to eq('error' => 'This endpoint requires full access')
      end
      expect(node.reload.content).to eq("# Mine\n\nbody")
    end
  end

  describe "POST /login" do
    before { user }

    it "returns a working token and an ISO 8601 expiry" do
      post "/login", params: { name: 'Auth', password: 'password' }, as: :json

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body.keys).to contain_exactly('token', 'expires_at')
      expect(body['expires_at']).to match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z\z/)

      get "/users/me", headers: { 'Authorization' => body['token'] }
      expect(response).to have_http_status(:ok)
    end

    it "rejects bad credentials" do
      [{ name: 'Auth', password: 'wrong' }, { name: 'Nobody', password: 'password' }].each do |params|
        post "/login", params: params, as: :json
        expect(response).to have_http_status(:unauthorized)
        expect(response.body).to eq('ILUVU')
      end
    end
  end

  describe "CORS" do
    it "lets the editor's origin preflight an authenticated write" do
      options "/nodes/abc", headers: {
        'Origin' => 'https://zwiki.zencephalon.com',
        'Access-Control-Request-Method' => 'PUT',
        'Access-Control-Request-Headers' => 'authorization,content-type'
      }

      expect(response).to have_http_status(:ok)
      expect(response.headers['Access-Control-Allow-Origin']).to eq('https://zwiki.zencephalon.com')
      expect(response.headers['Access-Control-Allow-Methods']).to include('PUT')
      expect(response.headers['Access-Control-Allow-Headers']).to eq('authorization,content-type')
    end

    it "does not allow other origins" do
      options "/nodes/abc", headers: { 'Origin' => 'https://evil.example', 'Access-Control-Request-Method' => 'PUT' }

      expect(response.headers['Access-Control-Allow-Origin']).to be_nil
    end
  end
end
