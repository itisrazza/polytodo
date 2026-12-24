# Who is making a change, and through what, for the activity log.
class Current < ActiveSupport::CurrentAttributes
  attribute :user, :source
end
