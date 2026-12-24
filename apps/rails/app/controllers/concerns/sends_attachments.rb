module SendsAttachments
  private

  # Passed through the app rather than linked to in storage, so that access is checked on
  # every download. Read in pieces, so that large files don't fill the memory.
  def send_attachment(attachment)
    blob = attachment.file.blob
    response.headers["Content-Length"] = blob.byte_size.to_s
    response.headers["Content-Type"] = attachment.media_type
    response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: blob.filename.sanitized)
    response.headers["Cache-Control"] = "private, no-store"
    self.response_body = blob.byte_size.zero? ? [ "" ] : Enumerator.new { |body| blob.download { |piece| body << piece } }
  end
end
