class Zakat::RepaymentsController < Zakat::BaseController
  before_action :set_receivable

  def new
    @repayment = Zakat::Repayment.new(user: Current.user, receivable_account: @receivable, repaid_on: Date.current, idempotency_key: SecureRandom.uuid)
  end

  def create
    @repayment = Zakat::Repayment.new(repayment_params.merge(user: Current.user, receivable_account: @receivable))

    if @repayment.save
      redirect_to_zakat(t(".saved"))
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    # Only a receivable the user may write to; anything else is not found.
    def set_receivable
      @receivable = Current.family.accounts.writable_by(Current.user)
        .where(accountable_type: "OtherAsset")
        .joins("INNER JOIN other_assets ON other_assets.id = accounts.accountable_id")
        .where(other_assets: { subtype: "receivable" })
        .find(params[:receivable_id])
    end

    def repayment_params
      params.require(:zakat_repayment).permit(:destination_account_id, :amount, :repaid_on, :idempotency_key)
    end
end
