class SweepJob < ApplicationJob
  def perform = Sweeper.sweep
end
