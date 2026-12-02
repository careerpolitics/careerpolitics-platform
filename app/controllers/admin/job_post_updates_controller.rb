module Admin
  # Stages of a recruitment (Admin → Jobs → Edit → Stages). Adding one updates the post's current stage and
  # notifies the people who saved it (JobPostUpdate#apply_to_job_post).
  class JobPostUpdatesController < Admin::ApplicationController
    layout "admin"

    before_action :find_job_post

    def create
      update = @job_post.updates.build(update_params)
      if update.save
        notice = "Stage added."
        notice += " #{@job_post.saved_jobs.count} people who saved it are being notified." if @job_post.available?
        redirect_to edit_admin_job_post_path(@job_post, anchor: "stages"), notice: notice
      else
        redirect_to edit_admin_job_post_path(@job_post, anchor: "stages"), alert: update.errors_as_sentence
      end
    end

    # Removing a stage doesn't recalculate the post's stage or dates; correct those in the form if needed
    def destroy
      @job_post.updates.find(params[:id]).destroy
      redirect_to edit_admin_job_post_path(@job_post, anchor: "stages"), notice: "Stage removed."
    end

    private

    def find_job_post
      @job_post = JobPost.find(params[:job_post_id])
    end

    def update_params
      params.require(:job_post_update).permit(:kind, :title, :event_date, :url, :notes, :pdf_mirror)
    end
  end
end
