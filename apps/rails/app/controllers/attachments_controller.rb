class AttachmentsController < ApplicationController
  include SendsAttachments

  def create
    @todo = current_user.todo!(params[:todo_id], :edit)
    upload = params[:file]
    return redirect(alert: "Choose a file to attach.") unless upload.is_a?(ActionDispatch::Http::UploadedFile)

    attachment = Attachment.add!(@todo, upload)
    redirect notice: "Attached “#{attachment.name}”."
  rescue Attachment::TooLarge
    redirect alert: "Files can be up to 25 MB."
  rescue Attachment::TooMany
    redirect alert: "A to-do can have up to 10 files."
  end

  def show = send_attachment(current_user.attachment!(params[:id]))

  def destroy
    attachment = current_user.attachment!(params[:id], :edit)
    @todo = attachment.todo
    attachment.remove!
    redirect notice: "Deleted “#{attachment.name}”."
  end

  private

  def redirect(**flash) = redirect_to(edit_todo_path(@todo), status: :see_other, **flash)
end
