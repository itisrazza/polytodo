class ApplicationMailer < ActionMailer::Base
  # Emails can hold secrets and to-do text, which don't belong in the logs.
  class DeliveryJob < ActionMailer::MailDeliveryJob
    self.log_arguments = false
    self.enqueue_after_transaction_commit = false

    retry_on StandardError, wait: :polynomially_longer, attempts: 8
    discard_on ActiveJob::DeserializationError
  end

  self.delivery_job = DeliveryJob
  default from: ENV.fetch("MAIL_FROM", "polytodo@localhost")
  layout "mailer"
end
