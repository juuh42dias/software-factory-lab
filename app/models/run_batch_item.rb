class RunBatchItem < ApplicationRecord
  STATUSES = %w[waiting dispatched skipped].freeze

  belongs_to :run_batch
  belongs_to :task
  belongs_to :agent
  belongs_to :run, optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :waiting, -> { where(status: "waiting") }

  def waiting? = status == "waiting"
  def dispatched? = status == "dispatched"
  def skipped? = status == "skipped"
end
