class NodesController < ApplicationController
  before_action :set_node, only: [:show, :update, :destroy, :append, :magic_append]
  before_action :require_full_access, only: [:create, :update, :destroy, :append, :magic_append]

  # GET /nodes
  def index
    q = search_params[:q]
    render json: q.blank? ? @current_user.nodes.all : @current_user.nodes.search_for(q), each_serializer: NodeShortSerializer
  end

  def search
    q = search_params[:q]
    render json: q.blank? ? [] : @current_user.nodes.search_for(q).limit(1), each_serializer: NodeSerializer
  end

  def full_search_with_summary
    q = search_params[:q]

    if q.blank?
      render json: { summary: "", nodes: [] }
      return
    end

    nodes = @current_user.nodes.search_for(q).limit(15)

    if nodes.empty?
      render json: { summary: "", nodes: [] }
      return
    end

    # Prepare content for summarization
    content_to_summarize = nodes.map do |node|
      "# #{node.name}\n#{node.content}"
    end.join("\n\n---\n\n")

    client = ZwikiAgent.build_client

    system_prompt = "You are a knowledge summarizer. Given multiple documents or notes, create a comprehensive yet concise summary that captures the key information, relationships, and insights across all the provided content. Focus on factual information and clear connections between ideas. Return the summary without an introduction."

    response = client.messages.create(
      model: ZwikiAgent::MODEL,
      system_: system_prompt,
      messages: [
        { role: "user", content: "Please summarize the following content:\n\n#{content_to_summarize}" }
      ],
      max_tokens: 4000
    )

    summary = response.content.select { |block| block.type == :text }.map(&:text).join("\n").strip

    render json: {
      summary: summary,
      nodes: nodes.map { |node| NodeShortSerializer.new(node) }
    }
  rescue ZwikiAgent::Error => e
    render json: { error: e.message }, status: :unprocessable_content
  rescue Anthropic::Errors::APIStatusError => e
    Rails.logger.error("Summary upstream error #{e.status} #{e.message}")
    render json: { error: "Upstream model error" }, status: :bad_gateway
  end

  # GET /nodes/1
  def show
    if @current_user.id == @node.user_id
      render json: @node
    else
      render json: @node.errors, status: :unprocessable_content
    end
  end

  # POST /nodes
  def create
    if node_params[:name].present?
      node = @current_user.nodes.find_by(name: node_params[:name])
      if node
        render json: node, location: node
        return
      end
    end

    @node = @current_user.nodes.new(node_params)
    @node.fill_default_content

    if @node.save
      render json: @node, status: :created, location: @node
    else
      render json: @node.errors, status: :unprocessable_content
    end
  end

  # PATCH/PUT /nodes/1
  def update
    if @current_user.id != @node.user_id
      render status: :forbidden
      return
    end

    @node.with_lock do
      if @node.version >= node_params[:version].to_i
        render json: { server_version: @node.version, client_version: node_params[:version] }, status: :unprocessable_content
        return
      end

      @node.assign_attributes(node_params)

      if @node.save
        render json: @node
      else
        render json: @node.errors, status: :unprocessable_content
      end
    end
  end

  def append
    if @current_user.id != @node.user_id
      render status: :forbidden
      return
    end
    text = params.permit(:text)[:text]
    @node.with_lock do
      before = @node.content
      @node.append(text)
      if @node.save
        render json: NodeSerializer.new(@node).attributes.merge(appended: @node.content != before)
      else
        render json: @node.errors, status: :unprocessable_content
      end
    end
  end

  def magic_append
    if @current_user.id != @node.user_id
      render status: :forbidden
      return
    end

    text = magic_append_params[:text]
    base_version = @node.version
    original_content = @node.content

    client = ZwikiAgent.build_client

    system_prompt = "You assist the user's personal knowledge management system. You'll be given a new journal entry and an existing knowledge entry. Update it to reflect the new information. Always include events that occurred. Filter extraneous information. Don't elaborate or extrapolate. Keep the pre-existing content intact unless it needs modification to reflect the new information. Return only the updated Markdown."

    message = "#{text}\n\n============================\n\n#{original_content}"

    response = client.messages.create(
      model: ZwikiAgent::MODEL,
      system_: system_prompt,
      messages: [
        { role: "user", content: message }
      ],
      max_tokens: 8000
    )

    ai_response = response.content.select { |block| block.type == :text }.map(&:text).join("\n").strip
    ai_response = nil if ai_response.empty?

    if ai_response
      @node.with_lock do
        if @node.version != base_version
          render json: { error: "Node changed while merging", server_version: @node.version }, status: :unprocessable_content
          return
        end

        @node.content = ai_response
        @node.version = @node.version + 1
        if @node.save
          render json: @node
        else
          render json: @node.errors, status: :unprocessable_content
        end
      end
    else
      render json: { error: "Failed to get AI response" }, status: :unprocessable_content
    end
  rescue ZwikiAgent::Error => e
    render json: { error: e.message }, status: :unprocessable_content
  rescue Anthropic::Errors::APIStatusError => e
    Rails.logger.error("Magic append upstream error #{e.status} #{e.message}")
    render json: { error: "Upstream model error" }, status: :bad_gateway
  end

  # DELETE /nodes/1
  def destroy
    if @current_user.id != @node.user_id
      render status: :forbidden
      return
    end

    @node.destroy
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_node
      @node = @current_user.nodes.find_by(short_id: params[:id])
      render json: { error: 'Node not found' }, status: :not_found unless @node
    end

    # Only allow a trusted parameter "white list" through.
    def node_params
      params.permit(:name, :content, :version, :is_private)
    end

    def search_params
      params.permit(:q)
    end

    def magic_append_params
      params.permit(:text, :id, :node)
    end
end
