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

    expect(described_class.call({ type: "nonsense", state: "Atlantis", qualification: "phd" })).to eq([job])
  end

  it "counts every type for the tabs" do
    create(:job_post, post_type: "online_form")
    create(:job_post, post_type: "admit_card")

    counts = described_class.call({ type: "online_form" }, ignore_type: true).reorder(nil).group(:post_type).count

    expect(counts).to eq("online_form" => 1, "admit_card" => 1)
  end

  it "filters by one tag" do
    %w[bpsc ssc].each { |name| create(:tag, name: name) }
    bpsc = create(:job_post, tag_list: %w[bpsc])
    create(:job_post, tag_list: %w[ssc])

    expect(described_class.call({ tag: "bpsc" })).to eq([bpsc])
  end

  it "lists the jobs in the person's followed tags for For you, and none without followed tags" do
    %w[bpsc bihar ssc].each { |name| create(:tag, name: name) }
    bpsc = create(:job_post, tag_list: %w[bpsc])
    bihar = create(:job_post, tag_list: %w[bihar])
    create(:job_post, tag_list: %w[ssc])

    expect(described_class.call({ filter: "following" }, followed_tag_names: %w[bpsc bihar])).to contain_exactly(bpsc, bihar)
    expect(described_class.call({ filter: "following" })).to be_empty
  end

  describe ".filters_from" do
    it "keeps a clean tag and only the For you filter" do
      params = ActionController::Parameters.new(tag: "#BPSC", filter: "following", category: "ssc")

      expect(described_class.filters_from(params)).to eq(tag: "bpsc", filter: "following")
      expect(described_class.filters_from(ActionController::Parameters.new(tag: "a'b", filter: "x"))).to eq({})
    end
  end
end
