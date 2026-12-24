class MembersController < ApplicationController
  def index
    @list = current_user.list!(params[:list_id])
    @invitation = Invitation.new(role: :editor)
  end

  def update
    list = current_user.list!(params[:list_id], :manage)
    list.memberships.find_by!(user_id: params[:user_id]).change_role!(params.expect(:role))
    redirect_to list_members_path(list), notice: "Role changed.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    redirect_to list_members_path(list), alert: "That role can't be given.", status: :see_other
  end

  def destroy
    leaving = params[:user_id] == current_user.id
    list = current_user.list!(params[:list_id], leaving ? :read : :manage)
    list.memberships.find_by!(user_id: params[:user_id]).remove!
    redirect_to leaving ? root_path : list_members_path(list), status: :see_other,
                notice: leaving ? "You left “#{list.name}”." : "Member removed."
  rescue Membership::OwnerCannotLeave
    redirect_to list_members_path(list), alert: "The owner can't leave a list.", status: :see_other
  end
end
