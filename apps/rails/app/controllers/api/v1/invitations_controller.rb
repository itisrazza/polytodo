class Api::V1::InvitationsController < Api::V1::BaseController
  ORDER = Keyset.new("invitations", "invitations.created_at", type: "timestamp")

  def index
    list = current_user.list!(params[:list_id], :manage)
    render_page(ORDER.page(list.invitations.pending, **paging)) { |invitation| invitation_json(invitation) }
  end

  def create
    list = current_user.list!(params[:list_id], :manage)
    fields = input(email: :string, role: :string)
    idempotently { render json: invitation_json(list.invitations.create!(fields)), status: :created }
  end

  def destroy
    current_user.list!(params[:list_id], :manage).invitations.pending.find(params[:id]).revoke!
    head :no_content
  end

  def accept
    invitation = Invitation.find_pending!(params[:token])
    invitation.accept!(current_user)
    list = current_user.list!(invitation.list_id)
    render_versioned list, list_json(list)
  rescue Invitation::WrongAccount
    problem 403, "wrong_account"
  end
end
