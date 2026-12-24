class ApplicationController < ActionController::Base
  include Authentication

  before_action :refuse_null_bytes
  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from Forbidden do
    render "shared/forbidden", status: :forbidden
  end

  rescue_from ActiveRecord::RecordNotFound do
    render "shared/not_found", status: :not_found
  end

  private

  # Postgres can't store them, and no browser sends them.
  def refuse_null_bytes
    head :bad_request if request.query_string.include?("%00") || request.raw_post.include?("%00")
  end
end
