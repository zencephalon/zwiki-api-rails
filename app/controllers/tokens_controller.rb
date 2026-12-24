class TokensController < ApplicationController
  before_action :require_full_access

  # GET /tokens
  def index
    tokens = @current_user.api_tokens.order(created_at: :desc)
    render json: tokens.map { |t| token_response(t, include_secret: false) }
  end

  # POST /tokens/read_only
  def create_read_only
    token = @current_user.create_read_only_token(label: params[:label].presence)
    render json: token_response(token, include_secret: true), status: :created
  end

  # POST /tokens/append_only
  def create_append_only
    token = @current_user.create_append_only_token(label: params[:label].presence)
    render json: token_response(token, include_secret: true), status: :created
  end

  # DELETE /tokens/:id
  def destroy
    token = @current_user.api_tokens.find_by(id: params[:id])

    if token.nil?
      render json: { error: 'Token not found' }, status: :not_found
      return
    end

    if token == @current_token
      render json: { error: 'Cannot revoke the token currently in use' }, status: :unprocessable_content
      return
    end

    token.destroy
    head :no_content
  end

  private

  def token_response(token, include_secret:)
    payload = {
      id: token.id,
      token_prefix: token.token[0, 8],
      label: token.label,
      token_type: token.token_type,
      expires_at: token.expires_at,
      last_used_at: token.last_used_at,
      created_at: token.created_at
    }
    payload[:token] = token.token if include_secret
    payload
  end
end
