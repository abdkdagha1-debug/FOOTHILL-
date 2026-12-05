class Zakat::ReceivablesController < Zakat::BaseController
  def new
    @lending = Zakat::Lending.new(user: Current.user, lent_on: Date.current, idempotency_key: SecureRandom.uuid)
  end

  def create
    @lending = Zakat::Lending.new(lending_params.merge(user: Current.user))

    if @lending.save
      redirect_to_zakat(t(".saved"))
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    def lending_params
      params.require(:zakat_lending).permit(:source_account_id, :borrower_name, :amount, :lent_on, :expected_repayment_on, :idempotency_key)
    end
end
