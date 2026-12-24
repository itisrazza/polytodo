# Fail at start-up rather than on the first request.
if Rails.env.production? && ENV["SECRET_KEY_BASE_DUMMY"].blank?
  missing = %w[APP_URL DATABASE_URL MAIL_FROM S3_BUCKET SECRET_KEY_BASE SMTP_URL].select { |name| ENV[name].blank? }
  missing << "OIDC_CLIENT_ID" if ENV["OIDC_ISSUER"].present? && ENV["OIDC_CLIENT_ID"].blank?
  abort "Missing required environment variables: #{missing.join(", ")}" if missing.any?
end
