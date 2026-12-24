class InvitationsController < ApplicationController
  before_action :set_invitation, only: %i[show accept]

  def show; end

  def create
    @list = current_user.list!(params[:list_id], :manage)
    @invitation = Invitation.new(list: @list, **params.expect(invitation: %i[email role]))
    if @invitation.save
      redirect_to list_members_path(@list), notice: "Invitation sent to #{@invitation.email}.", status: :see_other
    else
      render "members/index", status: :unprocessable_content
    end
  end

  def destroy
    list = current_user.list!(params[:list_id], :manage)
    list.invitations.pending.find(params[:id]).revoke!
    redirect_to list_members_path(list), notice: "Invitation revoked.", status: :see_other
  end

  def accept
    @invitation.accept!(current_user)
    redirect_to @invitation.list, notice: "You joined “#{@invitation.list.name}”.", status: :see_other
  rescue Invitation::WrongAccount
    render :show, status: :forbidden
  end

  private

  def set_invitation = @invitation = Invitation.find_pending!(params[:token])
end
