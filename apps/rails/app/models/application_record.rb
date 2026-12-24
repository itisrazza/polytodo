class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  attribute :id, :uuid, default: -> { SecureRandom.uuid_v7 }
end
