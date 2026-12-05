class Zakat::ProfilesController < Zakat::BaseController
  def edit
    @profile = Current.user.zakat_profile_or_default
  end

  def update
    @profile = Current.user.zakat_profile_or_default
    if @profile.update(params.require(:zakat_profile).permit(:known_hawl_started_on))
      redirect_to_zakat(t(".saved"))
    else
      render :edit, status: :unprocessable_entity
    end
  end
end
