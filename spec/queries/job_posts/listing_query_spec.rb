require "rails_helper"

RSpec.describe JobPosts::ListingQuery do
  it "lists open posts first, then closed ones when asked" do
    closed = create(:job_post, status: "expired")
    open_post = create(:job_post)

    expect(described_class.call({})).to eq([open_post])
    expect(described_class.call({ closed: "1" }).to_a).to eq([open_post, closed])
  end

  it "ignores unknown filter values" do
    job = create(:job_post)

    expect(described_class.call({ type: "nonsense", category: "x", state: "Atlantis", qualification: "phd" })).to eq([job])
  end

  it "counts every type for the tabs" do
    create(:job_post, post_type: "online_form")
    create(:job_post, post_type: "admit_card")

    counts = described_class.call({ type: "online_form" }, ignore_type: true).reorder(nil).group(:post_type).count

    expect(counts).to eq("online_form" => 1, "admit_card" => 1)
  end
end
