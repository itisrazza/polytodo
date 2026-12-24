class ListsController < ApplicationController
  before_action(only: :show) { @list = current_user.list!(params[:id]) }
  before_action(only: %i[edit update]) { @list = current_user.list!(params[:id], :edit) }
  before_action(only: :destroy) { @list = current_user.list!(params[:id], :manage) }

  def index
    @lists = current_user.lists.live.order(:created_at, :id)
    @list = List.new
    @today = Recommendation.today(current_user).current_items
  end

  def show
    @todo = Todo.new
    @query = params.permit(:status, :priority, :assignee_id, :sort).compact_blank
    @todos, @next_cursor = TodoQuery.new(@list.todos.live.preload(:assignee), @query).page(cursor: params[:cursor].presence, limit: 50)
  rescue TodoQuery::Invalid, Keyset::InvalidCursor
    redirect_to @list
  end

  def create
    @list = List.create_for!(current_user, list_params)
    redirect_to @list, status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    @list = error.record
    @lists = current_user.lists.live.order(:created_at, :id)
    render :index, status: :unprocessable_content
  end

  def edit; end

  def update
    if @list.update(list_params)
      redirect_to @list, notice: "List saved.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  rescue ActiveRecord::StaleObjectError
    @current = List.find(@list.id)
    render :edit, status: :conflict
  end

  def destroy
    @list.soft_delete!
    redirect_to root_path, status: :see_other, notice: "Deleted “#{@list.name}”.", flash: { undo: restore_list_path(@list) }
  end

  def restore
    list = current_user.restorable_list!(params[:id])
    list.restore!
    redirect_to list, notice: "Restored “#{list.name}”.", status: :see_other
  end

  private

  def list_params = params.expect(list: %i[name colour version])
end
