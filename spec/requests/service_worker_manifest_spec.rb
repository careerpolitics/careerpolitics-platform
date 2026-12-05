require "rails_helper"

RSpec.describe "Web app manifest" do
  it "names the site and its Android app" do
    get "/manifest"

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("application/manifest+json")
    manifest = response.parsed_body
    expect(manifest["name"]).to eq(Settings::Community.community_name)
    expect(manifest["start_url"]).to eq("/")
    expect(manifest["icons"].pluck("sizes")).to eq(%w[192x192 512x512])
    expect(manifest["related_applications"]).to eq(
      [{ "platform" => "play", "url" => "https://play.google.com/store/apps/details?id=com.murari.careerpolitics",
         "id" => "com.murari.careerpolitics" }],
    )
    expect(manifest["prefer_related_applications"]).to be(true)
  end

  it "is linked from the pages" do
    get "/"

    expect(response.body).to include('rel="manifest"')
  end
end
