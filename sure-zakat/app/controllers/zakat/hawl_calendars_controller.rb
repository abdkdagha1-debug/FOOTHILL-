class Zakat::HawlCalendarsController < Zakat::BaseController
  def update
    if Current.user.update_zakat_hawl_calendar(params[:calendar])
      redirect_to_zakat(t(".saved.#{params[:calendar]}"))
    else
      redirect_to zakat_path, alert: t(".invalid")
    end
  end
end
