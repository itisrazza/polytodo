class Api::V1::MembersController < Api::V1::BaseController
  ORDER = Keyset.new("members", "memberships.created_at", type: "timestamp")

  def index
    list = current_user.list!(params[:list_id])
    render_page(ORDER.page(list.memberships.preload(:user), **paging)) { |membership| member_json(membership) }
  end

  def update
    membership = find_membership(:manage)
    role = input(role: :string)[:role]
    return invalid([ { field: :role, code: "required" } ]) unless role
    membership.change_role!(role)
    render json: member_json(membership)
  end

  # Anyone may remove themselves; only the owner may remove others.
  def destroy
    find_membership(params[:user_id] == current_user.id ? :read : :manage).remove!
    head :no_content
  rescue Membership::OwnerCannotLeave
    problem 409, "owner_cannot_leave"
  end

  private

  def find_membership(ability)
    current_user.list!(params[:list_id], ability).memberships.find_by!(user_id: params[:user_id])
  end
end
