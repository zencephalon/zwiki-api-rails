require 'rails_helper'

RSpec.describe "Public nodes", type: :request do
  let(:user) { FactoryBot.create(:user, password: "password123", password_confirmation: "password123") }

  it "serves a node whose slug contains dots" do
    node = user.nodes.create!(content: "# W. S. Merwin\n\nPoet", is_private: false)
    expect(node.slug).to eq("w.-s.-merwin")

    get "/public/node/#{node.slug}", headers: { "Authorization" => user.api_key }

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body)["slug"]).to eq("w.-s.-merwin")
  end

  # zencephalon renders these payloads directly.
  describe "payloads" do
    let(:iso8601) { /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z\z/ }
    let(:headers) { { "Authorization" => user.create_read_only_token.token } }
    let!(:target) { user.nodes.create!(content: "# Target\n\nBody <em>x</em> ₴secret₴", is_private: false) }
    let!(:linker) { user.nodes.create!(content: "# Linker\n\n[t](#{target.short_id})", is_private: false) }
    let!(:hidden) { user.nodes.create!(content: "# Hidden\n\n[t](#{target.short_id})") }

    def body
      JSON.parse(response.body)
    end

    it "serves a public node with exported content and public backlinks only" do
      get "/public/node/target", headers: headers

      expect(response).to have_http_status(:ok)
      expect(body.keys).to contain_exactly("content", "name", "slug", "created_at", "updated_at", "backlinks")
      expect(body).to include(
        "content" => "# Target\n\nBody <em>x</em> ", "name" => "Target", "slug" => "target",
        "backlinks" => [["linker", "Linker"]]
      )
      expect(body.values_at("created_at", "updated_at")).to all(match(iso8601))
    end

    it "answers 422 for private and missing nodes" do
      hidden.update_column(:slug, "hidden")

      %w[hidden nowhere].each do |slug|
        get "/public/node/#{slug}", headers: headers
        expect(response.status).to eq(422)
        expect(body).to eq("error" => "entity is private")
      end
    end

    it "serves the root, or 422 when none is set" do
      get "/public/root", headers: headers
      expect(response.status).to eq(422)

      user.update_column(:public_root_id, linker.short_id)
      get "/public/root", headers: headers
      expect(response).to have_http_status(:ok)
      expect(body).to include("name" => "Linker", "content" => "# Linker\n\n[t](/target)")
    end

    it "lists public slugs and the site index" do
      get "/public/index", headers: headers
      expect(body).to contain_exactly("target", "linker")

      get "/public/site_index", headers: headers
      expect(body.map { |row| row.first(2) }).to contain_exactly(["target", "Target"], ["linker", "Linker"])
      expect(body.flat_map { |row| row.drop(2) }).to all(match(iso8601))
    end

    it "still requires a token" do
      get "/public/node/target"

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
