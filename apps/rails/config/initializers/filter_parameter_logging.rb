# Credentials, email addresses and to-do text must not reach the logs.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp,
  :title, :description, :name, :draft
]
