module Admin
  # Stages of a recruitment (Admin → Jobs → Edit → Stages): add them as they're announced, edit them (a postponed
  # exam is a new date, or "date to be announced", and a note) or delete them (mistakes). Each change works the post
  # out again from its stages; "Announce to tag followers" sends one opt-in push (JobPostUpdate#announce).
  class JobPostUpdatesController < Admin::ApplicationController
    layout "admin"

    before_action :find_job_post
    before_action :find_update, only: %i[edit update destroy]

    def create
      update = @job_post.updates.build(update_params)
      if update.save
        redirect_to stages_path, notice: notice_for(update, "Stage added.")
      else
        redirect_to stages_path, alert: update.errors_as_sentence
      end
    end

    def edit; end

    def update
      if @update.update(update_params)
        redirect_to stages_path, notice: notice_for(@update, "Stage saved.")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      @update.destroy
      redirect_to stages_path, notice: "Stage deleted. The post was worked out again from the remaining stages."
    end

    private

    def find_job_post
      @job_post = JobPost.find_by_param!(params[:job_post_id])
    end

    def find_update
      @update = @job_post.updates.find(params[:id])
    end

    def stages_path
      edit_admin_job_post_path(@job_post, anchor: "stages")
    end

    def notice_for(update, text)
      return text unless update.announce && @job_post.available?

      "#{text} Announced to the followers of #{@job_post.tag_names.map { |name| "##{name}" }.to_sentence} " \
        "who turned job alerts on."
    end

    # "Date to be announced" clears the dates (an exam or admit card stage then keeps the post open)
    def update_params
      permitted = params.require(:job_post_update).permit(:kind, :title, :starts_on, :event_date, :url, :notes, :pdf_mirror,
                                                          :remove_pdf_mirror, :announce)
      if params.dig(:job_post_update, :date_to_be_announced) == "1"
        permitted[:event_date] = nil
        permitted[:starts_on] = nil
      end
      permitted
    end
  end
end
