module JobPosts
  # The public jobs list with its filters, all from URL parameters (shareable, crawlable):
  #   type             online_form / admit_card / new_update / answer_key
  #   q                search text
  #   tag              one tag (an exam, a state, a field…): jobs tagged with it
  #   state            one of JobPost::STATES
  #   qualification    one of JobPost::QUALIFICATION_LEVELS
  #   closing=soon     last date within JobPost::CLOSING_SOON_DAYS
  #   closed=1         include closed posts (expired in the last JobPost::CLOSED_LIST_DAYS)
  #   filter=following "For you": jobs in the signed-in person's followed tags ([followed_tag_names]). Per person,
  #                    so only on pages that aren't edge-cached (JobPostsController isn't).
  class ListingQuery
    FILTER_KEYS = %i[type q tag state qualification closing closed filter].freeze
    TAG_FORMAT = /\A[[:alnum:]_]+\z/

    def self.call(...)
      new(...).call
    end

    def self.filters_from(params)
      filters = params.permit(*FILTER_KEYS).to_h.symbolize_keys.compact_blank
      filters[:tag] = filters[:tag].to_s.delete_prefix("#").downcase if filters[:tag]
      filters.delete(:tag) unless filters[:tag].to_s.match?(TAG_FORMAT)
      filters.delete(:filter) unless filters[:filter] == "following"
      filters
    end

    # [ignore_type] for the tab counts: every type with the other filters applied
    def initialize(filters, ignore_type: false, followed_tag_names: [])
      @filters = filters
      @ignore_type = ignore_type
      @followed_tag_names = Array(followed_tag_names)
    end

    def call
      relation = filters[:closed].present? ? JobPost.listed : JobPost.available
      relation = relation.by_post_type(filters[:type]) if !ignore_type && JobPost::POST_TYPES.value?(filters[:type])
      relation = relation.tagged_with_any(filters[:tag]) if filters[:tag].present?
      relation = following(relation) if filters[:filter] == "following"
      relation = relation.where(state: filters[:state]) if JobPost::STATES.include?(filters[:state])
      if JobPost::QUALIFICATION_LEVELS.include?(filters[:qualification])
        relation = relation.where("? = ANY (job_posts.qualification_levels)", filters[:qualification])
      end
      relation = relation.merge(JobPost.closing_soon) if filters[:closing] == "soon"
      relation = relation.search_job_posts(filters[:q].to_s.truncate(100, omission: "")) if filters[:q].present?
      # Open posts first, then the closed ones
      relation.reorder(Arel.sql("CASE WHEN job_posts.status = 'published' THEN 0 ELSE 1 END"))
        .order(position: :asc, published_at: :desc, created_at: :desc)
        .includes(:updates) # the card's status chip (current stage)
    end

    private

    attr_reader :filters, :ignore_type, :followed_tag_names

    def following(relation)
      followed_tag_names.any? ? relation.tagged_with_any(followed_tag_names) : relation.none
    end
  end
end
