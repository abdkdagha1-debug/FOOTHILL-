class Zakat::PaymentsController < Zakat::BaseController
  before_action :set_hawl

  def new
    @payment = Zakat::Payment.new(user: Current.user, hawl_started_on: @hawl.started_on, amount: @hawl.zakat_due,
                                  paid_on: Date.current, idempotency_key: SecureRandom.uuid)
  end

  def create
    @payment = Zakat::Payment.new(payment_params.merge(user: Current.user, hawl_started_on: @hawl.started_on))

    if @payment.save
      flash[:notice] = t(".saved")
      target = zakat_path(hawl: @hawl.key, period: "hawl")
      respond_to do |format|
        format.html { redirect_to target }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, target) }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    # Only a completed hawl with Zakat due can be paid.
    def set_hawl
      date = Zakat::Timeline::Filter.parse_date(params[:hawl])
      @hawl = Current.user.zakat_report.hawl_starting(date)
      head :not_found unless @hawl&.completed && @hawl.status == Zakat::Report::STATUS_DUE
    end

    def payment_params
      params.require(:zakat_payment).permit(:account_id, :amount, :paid_on, :idempotency_key)
    end
end
