# Tags typed or picked in a form or sent by an importer: "#BPSC, bihar,, psc" or ["bpsc", "#Bihar"] become
# ["bpsc", "bihar", "psc"] (the models check they exist and that there are at most four).
module TagListParam
  private

  def parse_tag_list(value)
    names = value.is_a?(String) ? value.split(",") : Array(value)
    names.map { |name| name.to_s.strip.delete_prefix("#").downcase }.compact_blank.uniq
  end
end
