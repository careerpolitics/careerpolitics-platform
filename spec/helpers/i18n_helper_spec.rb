require "rails_helper"

RSpec.describe I18nHelper do
  describe "#i18n_translations_for_javascript" do
    it "includes the mock test screens' strings on the test page" do
      allow(helper).to receive_messages(controller_name: "mock_exam_attempts", action_name: "show")

      translations = helper.i18n_translations_for_javascript[:en]

      expect(translations.dig(:views, :mock_exams, :js, :exam, :submit)).to eq("Submit")
    end

    it "leaves them out on other pages" do
      allow(helper).to receive_messages(controller_name: "articles", action_name: "show")

      expect(helper.i18n_translations_for_javascript[:en]).not_to have_key(:views)
    end
  end
end
