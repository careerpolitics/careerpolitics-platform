/**
 * Which section (index in sections_config) a question belongs to: by the section's name or one of its topics,
 * as MockExamTemplate#section_index_for does on the server.
 *
 * @param {Array<{name: string, topics?: string[]}>} sectionsConfig
 * @returns {(sectionName: string) => number | null}
 */
export function sectionIndexResolver(sectionsConfig) {
  const lookup = new Map();
  (sectionsConfig || []).forEach((section, index) => {
    if (!lookup.has(section.name)) lookup.set(section.name, index);
    (section.topics || []).forEach((topic) => {
      if (!lookup.has(topic)) lookup.set(topic, index);
    });
  });
  return (sectionName) => (lookup.has(sectionName) ? lookup.get(sectionName) : null);
}
