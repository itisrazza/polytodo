class Membership < ApplicationRecord
  belongs_to :list
  belongs_to :user

  enum :role, { owner: "owner", editor: "editor", viewer: "viewer" }
end
