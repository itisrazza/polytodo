class Dav::Home < Dav::Resource
  def href = home_path

  def properties
    super.merge(
      [ DAV, "displayname" ] => -> { [ "Lists" ] },
      [ DAV, "owner" ] => -> { [ link(principal_path) ] }
    )
  end

  def children
    user.lists.live.preload(:memberships).order(:created_at, :id).map { |list| Dav::Collection.new(user, list) }
  end
end
