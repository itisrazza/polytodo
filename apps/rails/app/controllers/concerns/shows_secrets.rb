module ShowsSecrets
  private

  # Rendered rather than redirected, so that the secret is never stored anywhere.
  def show_secret(record)
    if record.save
      @secret = record.secret
      @secret_for = record.class
    end
    @user = current_user
    response.headers["Cache-Control"] = "no-store"
    render "settings/show", status: @secret ? :created : :unprocessable_content
  end
end
