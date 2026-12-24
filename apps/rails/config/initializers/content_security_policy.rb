Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :none
    policy.script_src  :self
    policy.style_src   :self
    policy.img_src     :self
    policy.connect_src :self
    policy.form_action :self
    policy.base_uri    :none
    policy.frame_ancestors :none
  end

  # The import map is an inline script, so it needs a nonce. Turbo's progress bar style
  # needs one as well.
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src style-src]
end
