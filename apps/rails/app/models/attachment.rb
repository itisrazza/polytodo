class Attachment < ApplicationRecord
  MAX_SIZE = 25.megabytes
  MAX_PER_TODO = 10
  MEDIA_TYPE = %r{\A[\w.+-]+/[\w.+-]+\z}

  class TooLarge < StandardError; end
  class TooMany < StandardError; end

  belongs_to :todo
  has_one_attached :file

  delegate :byte_size, to: :file

  # Uploads first, so that storage being slow doesn't hold the list's lock. If that turns
  # out to be for nothing, the sweeper removes the file.
  def self.add!(todo, upload)
    raise TooLarge if upload.size > MAX_SIZE
    media_type = upload.content_type if upload.content_type.to_s.match?(MEDIA_TYPE)
    blob = ActiveStorage::Blob.create_and_upload!(io: upload, filename: upload.original_filename.to_s.scrub.last(255).presence || "file",
                                                  content_type: media_type || "application/octet-stream", identify: false)
    todo.list.with_lock do
      raise ActiveRecord::RecordNotFound unless Todo.live.exists?(todo.id)
      raise TooMany if where(todo:).count >= MAX_PER_TODO
      create!(todo:, file: blob).tap { todo.list.log!("attachment.added", todo.id) }
    end
  end

  def name = file.filename.to_s
  def media_type = file.content_type

  # Active Storage queues the deletion of the file.
  def remove!
    todo.list.with_lock do
      destroy!
      todo.list.log!("attachment.removed", todo_id)
    end
  end
end
