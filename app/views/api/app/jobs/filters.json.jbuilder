# The jobs filter sheet's choices (the web list's sidebar form), with how many open jobs each has
json.version Api::App::BaseController::VERSION
json.types JobPost::POST_TYPES.values do |type|
  json.value type
  json.label job_post_type_label(type)
end
json.tags @tag_counts do |(name, count)|
  json.name name
  json.count count
end
json.states JobPost::STATES.select { |state| @state_counts[state].to_i.positive? } do |state|
  json.name state
  json.count @state_counts[state]
end
json.qualifications JobPost::QUALIFICATION_LEVELS do |level|
  json.value level
  json.label job_post_qualification_label(level)
end
