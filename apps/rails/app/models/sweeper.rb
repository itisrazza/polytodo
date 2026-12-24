# Permanently removes what's no longer needed. Every step can be repeated, so an
# interrupted sweep is finished by the next.
class Sweeper
  BATCH = 500

  EXPIRED = { Session => Session::LIFETIME, Invitation => Invitation::LIFETIME, IdempotencyKey => IdempotencyKey::LIFETIME,
              SignInAttempt => SignInAttempt::WINDOW, Recommendation => Recommendation::RETENTION,
              AiUsage => AiUsage::LIFETIME }.freeze

  def self.sweep = new.sweep

  def sweep
    purge_lists
    purge_todos
    purge_unused_files
    EXPIRED.each { |model, lifetime| model.where(created_at: ..lifetime.ago).in_batches(of: BATCH).delete_all }
  end

  private

  # Files that were uploaded, but never attached to a to-do. One whose deletion was missed
  # ends up here too.
  def purge_unused_files
    ActiveStorage::Blob.unattached.where(created_at: ..24.hours.ago).find_each(&:purge)
  end

  def expired(scope) = scope.where(deleted_at: ..SoftDeletable::RETENTION.ago)

  def purge_lists
    expired(List).find_each do |list|
      loop { break if purge(list.todos.limit(BATCH)) < BATCH }
      list.delete
    end
  end

  # The list's lock keeps CalDAV clients from seeing the to-dos gone before purged_through
  # says so, which is how they know to start again.
  def purge_todos
    List.where(id: expired(Todo).select(:list_id)).find_each do |list|
      loop do
        purged = list.with_lock do
          batch = expired(list.todos).order(:change_seq).limit(BATCH)
          last = batch.pluck(:change_seq).last
          list.update_columns(purged_through: [ list.purged_through, last ].max) if last
          purge(batch)
        end
        break if purged < BATCH
      end
    end
  end

  def purge(todos)
    ids = todos.ids
    Attachment.where(todo_id: ids).find_each(&:destroy!)
    Activity.where(subject_id: ids).delete_all
    Todo.where(id: ids).delete_all
  end
end
