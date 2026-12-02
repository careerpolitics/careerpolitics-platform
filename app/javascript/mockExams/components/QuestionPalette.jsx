import { h } from 'preact';
import { locale } from '@utilities/locale';

const t = (key, params) => locale(`views.mock_exams.js.palette.${key}`, params);

// The legend's order; the colours are mock-palette__dot--<status> (mock_exams/_exam.scss)
const STATUSES = ['answered', 'review', 'not_answered', 'not_visited', 'answered_review'];

function getStatus(question, responses) {
  const resp = responses[question.id];
  // Every question has a (blank) response from the start; "visited" says whether it was opened
  if (!resp || (!resp.visited && !resp.selected_option_key && !resp.marked_for_review)) return 'not_visited';
  if (resp.marked_for_review && resp.selected_option_key) return 'answered_review';
  if (resp.marked_for_review) return 'review';
  if (resp.selected_option_key) return 'answered';
  return 'not_answered';
}

// isLocked(question): timed sections — questions of other sections can't be opened
export function QuestionPalette({ questions, responses, currentIndex, onNavigate, sectionsConfig, isLocked = () => false }) {
  const counts = {};
  questions.forEach((q) => {
    const s = getStatus(q, responses);
    counts[s] = (counts[s] || 0) + 1;
  });

  // Group questions by section
  const sections = [];
  const sectionMap = new Map();

  if (sectionsConfig && sectionsConfig.length > 0) {
    // Build lookup: map both section names and topic names → config section name
    const toSection = new Map();
    sectionsConfig.forEach((sc) => {
      toSection.set(sc.name, sc.name);
      (sc.topics || []).forEach((topic) => toSection.set(topic, sc.name));
    });

    // Initialise sections from config so order is preserved
    sectionsConfig.forEach((sc) => {
      const entry = { name: sc.name, items: [] };
      sectionMap.set(sc.name, entry);
      sections.push(entry);
    });

    // Assign each question to its section
    questions.forEach((q, i) => {
      const resolved = toSection.get(q.section_name) || q.section_name;
      if (!sectionMap.has(resolved)) {
        const entry = { name: resolved, items: [] };
        sectionMap.set(resolved, entry);
        sections.push(entry);
      }
      sectionMap.get(resolved).items.push({ question: q, index: i });
    });
  } else {
    // Fallback: group by section_name
    questions.forEach((q, i) => {
      const name = q.section_name || t('questions');
      if (!sectionMap.has(name)) {
        const entry = { name, items: [] };
        sectionMap.set(name, entry);
        sections.push(entry);
      }
      sectionMap.get(name).items.push({ question: q, index: i });
    });
  }

  // Filter out empty sections
  const activeSections = sections.filter((s) => s.items.length > 0);

  return (
    <div>
      <h4 class="fw-bold mb-3 fs-s">{t('heading')}</h4>

      {/* Section-grouped dots */}
      {activeSections.map((sec, secIdx) => {
        const answered = sec.items.filter(
          (it) => getStatus(it.question, responses) === 'answered' || getStatus(it.question, responses) === 'answered_review',
        ).length;

        return (
          <div key={sec.name} class="mock-palette__section">
            <div class="flex items-center justify-between mb-1">
              <span class="fs-xs fw-bold">{t('section', { index: secIdx + 1, name: sec.name })}</span>
              <span class="fs-xs color-secondary">{answered}/{sec.items.length}</span>
            </div>
            <div class="flex flex-wrap">
              {sec.items.map(({ question: q, index: i }) => {
                const status = getStatus(q, responses);
                const isCurrent = i === currentIndex;
                const locked = isLocked(q);
                const label = t(locked ? 'question_closed' : 'question', { number: i + 1, status: t(`status.${status}`) });
                return (
                  <button
                    key={q.id}
                    type="button"
                    class={`mock-palette__dot mock-palette__dot--${status}${isCurrent ? ' mock-palette__dot--current' : ''}`}
                    onClick={() => onNavigate(i)}
                    disabled={locked}
                    aria-label={label}
                    aria-current={isCurrent ? 'step' : undefined}
                    title={label}
                  >
                    {i + 1}
                  </button>
                );
              })}
            </div>
          </div>
        );
      })}

      {/* Legend */}
      <div class="mock-palette__legend">
        <div class="fs-xs color-secondary mb-1">{t('legend')}</div>
        <div class="flex flex-col gap-1">
          {STATUSES.map((key) => (
            <div key={key} class="flex items-center gap-2 fs-xs">
              <div class={`mock-palette__swatch mock-palette__dot--${key}`} />
              <span>{t('legend_item', { status: t(`status.${key}`), count: counts[key] || 0 })}</span>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
