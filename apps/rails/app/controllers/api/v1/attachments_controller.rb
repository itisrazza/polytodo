class Api::V1::AttachmentsController < Api::V1::BaseController
  include SendsAttachments

  rescue_from(Attachment::TooLarge) { problem 413, "too_large" }
  rescue_from(Attachment::TooMany) { problem 409, "too_many_attachments" }

  ORDER = Keyset.new("attachments", "attachments.created_at", type: "timestamp")

  def index
    attachments = current_user.todo!(params[:todo_id]).attachments.with_attached_file
    render_page(ORDER.page(attachments, **paging)) { |attachment| attachment_json(attachment) }
  end

  def create
    todo = current_user.todo!(params[:todo_id], :edit)
    upload = params[:file]
    return invalid([ { field: :file, code: "required" } ]) unless upload.is_a?(ActionDispatch::Http::UploadedFile)
    render json: attachment_json(Attachment.add!(todo, upload)), status: :created
  end

  def show = send_attachment(current_user.attachment!(params[:id]))

  def destroy
    current_user.attachment!(params[:id], :edit).remove!
    head :no_content
  end

  private

  def attachment_json(attachment)
    { id: attachment.id, todo_id: attachment.todo_id, name: attachment.name, media_type: attachment.media_type,
      size: attachment.byte_size, created_at: timestamp(attachment.created_at) }
  end
end
