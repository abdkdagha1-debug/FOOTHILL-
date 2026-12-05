class Zakat::BaseController < ApplicationController
  include ZakatLocalizable

  before_action :require_preview_features!

  private
    # The forms submit from a modal; a stream redirect reloads the whole Zakat
    # page so the result reflects the change.
    def redirect_to_zakat(notice)
      flash[:notice] = notice
      respond_to do |format|
        format.html { redirect_to zakat_path }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, zakat_path) }
      end
    end
end
