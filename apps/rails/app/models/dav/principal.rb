class Dav::Principal < Dav::Resource
  def href = principal_path

  def properties
    super.merge(
      [ DAV, "resourcetype" ] => -> { [ [ DAV, "collection" ], [ DAV, "principal" ] ] },
      [ DAV, "displayname" ] => -> { [ user.name ] },
      [ DAV, "principal-URL" ] => -> { [ link(principal_path) ] },
      [ CALDAV, "calendar-home-set" ] => -> { [ link(home_path) ] },
      [ CALDAV, "calendar-user-address-set" ] => -> { [ link("mailto:#{user.email}") ] }
    )
  end
end
