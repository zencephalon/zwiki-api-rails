require 'rails_helper'

# Pins the JSON contract the zwiki editor saves through.
RSpec.describe "Node reads and writes", type: :request do
  let(:user) { User.create!(name: 'Writer', email: 'writer@example.com', password: 'password') }
  let(:auth) { { 'Authorization' => user.create_full_access_token.token } }

  def body
    JSON.parse(response.body)
  end

  def path(node)
    "/nodes/#{CGI.escape(node.short_id)}"
  end

  describe "POST /nodes" do
    it "creates a private node from a name" do
      post "/nodes", params: { name: 'Fresh Idea' }, headers: auth, as: :json

      node = user.nodes.find_by!(name: 'Fresh Idea')
      expect(response).to have_http_status(:created)
      expect(response.media_type).to eq('application/json')
      expect(body).to eq(
        'id' => node.short_id, 'name' => 'Fresh Idea', 'content' => "# Fresh Idea\n\n", 'version' => 0, 'is_private' => true
      )
    end

    it "takes the name, slug and journal date from the content" do
      post "/nodes", params: { content: "# Fri Nov 25 2022\n\nHi", is_private: false }, headers: auth, as: :json

      expect(response).to have_http_status(:created)
      node = user.nodes.find_by!(short_id: body['id'])
      expect(node.name).to eq('Fri Nov 25 2022')
      expect(node.slug).to eq('fri-nov-25-2022')
      expect(node.journal_date).to eq(Time.local(2022, 11, 25, 12))
    end

    it "returns the existing node instead of a duplicate name" do
      existing = user.nodes.create!(content: "# Known\n\nkeep me")

      expect { post "/nodes", params: { name: 'Known' }, headers: auth, as: :json }
        .not_to change { user.nodes.count }

      expect(response).to have_http_status(:ok)
      expect(body).to include('id' => existing.short_id, 'content' => "# Known\n\nkeep me")
    end
  end

  describe "GET /nodes" do
    let!(:duck) { user.nodes.create!(content: "# Ducks\n\nWaterproof <b>feathers</b> & 你好") }

    it "shows one node" do
      get path(duck), headers: auth

      expect(response).to have_http_status(:ok)
      expect(body).to eq(
        'id' => duck.short_id, 'name' => 'Ducks', 'content' => "# Ducks\n\nWaterproof <b>feathers</b> & 你好",
        'version' => 0, 'is_private' => true
      )
    end

    it "lists short nodes and searches by prefix" do
      get "/nodes", headers: auth
      expect(body).to include({ 'id' => duck.short_id, 'name' => 'Ducks', 'version' => 0 })

      get "/nodes", params: { q: 'waterpr' }, headers: auth
      expect(body).to eq([{ 'id' => duck.short_id, 'name' => 'Ducks', 'version' => 0 }])

      get "/nodes/search", params: { q: 'duck' }, headers: auth
      expect(body.map(&:keys)).to eq([%w[name content version is_private id]])
    end
  end

  describe "PUT /nodes/:id" do
    let(:node) { user.nodes.create!(content: "# Draft\n\nv0").tap { |n| n.update_column(:version, 3) } }

    it "saves a newer version" do
      put path(node), params: { content: "# Final\n\nv4", version: 4, is_private: false }, headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(body).to eq(
        'id' => node.short_id, 'name' => 'Final', 'content' => "# Final\n\nv4", 'version' => 4, 'is_private' => false
      )
      expect(node.reload).to have_attributes(content: "# Final\n\nv4", version: 4, slug: 'final')
    end

    it "answers 422 with both versions when the client is stale, and writes nothing" do
      [3, 2].each do |stale|
        put path(node), params: { content: "# Clobber", version: stale }, headers: auth, as: :json

        expect(response.status).to eq(422)
        expect(body).to eq('server_version' => 3, 'client_version' => stale)
      end
      expect(node.reload).to have_attributes(content: "# Draft\n\nv0", version: 3)
    end

    it "treats a missing version as stale" do
      put path(node), params: { content: "# Clobber" }, headers: auth, as: :json

      expect(response.status).to eq(422)
      expect(body).to eq('server_version' => 3, 'client_version' => nil)
    end

    it "does not reach another user's node" do
      other = User.create!(name: 'Other', email: 'other@example.com', password: 'password')
      theirs = other.nodes.create!(content: "# Theirs")

      put path(theirs), params: { content: "# Mine now", version: 9 }, headers: auth, as: :json

      expect(response).to have_http_status(:not_found)
      expect(theirs.reload.content).to eq("# Theirs")
    end
  end

  it "deletes a node with 204" do
    node = user.nodes.create!(content: "# Gone")

    delete path(node), headers: auth

    expect(response).to have_http_status(:no_content)
    expect(Node.exists?(node.id)).to be(false)
  end

  describe "quests and questlogs" do
    it "logs from the flat JSON body the editor sends" do
      post "/questlogs", params: { private: true, description: 'did it' }, headers: auth, as: :json

      expect(response).to have_http_status(:created)
      expect(body).to include('description' => 'did it', 'private' => true)
    end

    it "stores a nested blob and rejects a stale version" do
      get "/quests", headers: auth
      expect(body).to include('blob' => {}, 'version' => 0)

      blob = { 'yaks' => { 'a' => { 'title' => 'A', 'childrenIds' => ['b'], 'closed' => false } }, 'listIds' => [] }
      put "/quests", params: { blob: blob, version: 1 }, headers: auth, as: :json
      expect(response).to have_http_status(:ok)
      expect(body).to include('blob' => blob, 'version' => 1)

      put "/quests", params: { blob: {}, version: 1 }, headers: auth, as: :json
      expect(response.status).to eq(422)
      expect(body).to eq('server_version' => 1, 'client_version' => 1)
      expect(Quest.find_by!(user_id: user.id).blob).to eq(blob)
    end
  end
end
