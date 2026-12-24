class ListMailer < ApplicationMailer
  def invitation
    @invitation = params[:invitation]
    @inviter = params[:inviter]
    @url = invitation_url(params[:secret])
    mail to: @invitation.email, subject: "#{@inviter.name} invited you to a list"
  end
end
