# Fail at start-up rather than on the first request.
if Rails.env.production? && ENV["SECRET_KEY_BASE_DUMMY"].blank?
  missing = %w[DATABASE_URL SECRET_KEY_BASE].select { |name| ENV[name].blank? }
  abort "Missing required environment variables: #{missing.join(", ")}" if missing.any?
end
