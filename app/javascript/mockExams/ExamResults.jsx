import { h } from 'preact';
import { useState, useEffect } from 'preact/hooks';
import { request } from '@utilities/http';
import { locale } from '@utilities/locale';
import { QuestionDisplay } from './components/QuestionDisplay';
import { ExamComparativeResults } from './components/ExamComparativeResults';
import { ExamLeaderboard } from './components/ExamLeaderboard';

const t = (key, params) => locale(`views.mock_exams.js.results.${key}`, params);

export function ExamResults({ slug, attemptId }) {
  const [results, setResults] = useState(null);
  const [loading, setLoading] = useState(true);
  const [reviewMode, setReviewMode] = useState(false);
  const [currentIndex, setCurrentIndex] = useState(0);
  const [language, setLanguage] = useState('en');
  const [filterSection, setFilterSection] = useState('all');
  const [filterStatus, setFilterStatus] = useState('all');
  const [templateStats, setTemplateStats] = useState(null);
  const [sets, setSets] = useState([]);

  useEffect(() => {
    request(`/mock_exams/${slug}/attempts/${attemptId}/results.json`)
      .then((res) => res.json())
      .then((data) => {
        setResults(data);
        setLoading(false);
      })
      .catch(() => setLoading(false));

    request(`/mock_exams/${slug}/stats.json`)
      .then((res) => res.json())
      .then((data) => {
        if (!data.error) setTemplateStats(data);
      })
      .catch(() => {});

    request(`/mock_exams/${slug}/sets.json`)
      .then((res) => res.json())
      .then((data) => setSets(data.sets || []))
      .catch(() => {});
  }, [slug, attemptId]);

  if (loading) {
    return (
      <div class="crayons-card p-6 flex justify-center">
        <div class="mock-spinner" aria-label={t('loading')} />
      </div>
    );
  }

  if (!results) {
    return (
      <div class="crayons-card p-6">
        <p class="color-accent-danger">{t('not_available')}</p>
      </div>
    );
  }

  const r = results;

  // Filter questions for review mode
  const filteredQuestions = (r.questions || []).filter((q) => {
    if (filterSection !== 'all' && q.section_name !== filterSection) return false;
    if (filterStatus === 'correct' && !q.is_correct) return false;
    if (filterStatus === 'incorrect' && (q.is_correct !== false || !q.selected_option_key)) return false;
    if (filterStatus === 'unanswered' && q.selected_option_key) return false;
    return true;
  });

  const sections = [...new Set((r.questions || []).map((q) => q.section_name))];

  if (reviewMode) {
    return (
      <div>
        <div class="flex items-center justify-between mb-4 flex-wrap gap-2">
          <div class="flex items-center gap-3">
            <button class="crayons-btn crayons-btn--secondary" onClick={() => setReviewMode(false)}>
              {t('back_to_results')}
            </button>
            <span class="color-secondary fs-s">
              {t('showing', { shown: filteredQuestions.length, total: (r.questions || []).length })}
            </span>
          </div>
          <div class="flex gap-2 flex-wrap">
            <select
              class="crayons-select fs-s"
              value={filterSection}
              aria-label={t('filter_section')}
              onChange={(e) => { setFilterSection(e.target.value); }}
            >
              <option value="all">{t('all_sections')}</option>
              {sections.map((s) => (
                <option key={s} value={s}>{s}</option>
              ))}
            </select>
            <select
              class="crayons-select fs-s"
              value={filterStatus}
              aria-label={t('filter_status')}
              onChange={(e) => { setFilterStatus(e.target.value); }}
            >
              <option value="all">{t('status.all')}</option>
              <option value="correct">{t('status.correct')}</option>
              <option value="incorrect">{t('status.incorrect')}</option>
              <option value="unanswered">{t('status.unanswered')}</option>
            </select>
            <button
              class="crayons-btn crayons-btn--secondary crayons-btn--s"
              onClick={() => setLanguage(language === 'en' ? 'hi' : 'en')}
            >
              {language === 'en' ? 'हिंदी' : 'English'}
            </button>
          </div>
        </div>

        {filteredQuestions.length > 0 ? (
          <div>
            {filteredQuestions.map((q) => (
              <div key={q.id} class="mb-4">
                <QuestionDisplay
                  question={q}
                  selectedOption={q.selected_option_key}
                  onSelectOption={() => {}}
                  isReview={true}
                  language={language}
                  questionNumber={q.position}
                  totalQuestions={(r.questions || []).length}
                />
              </div>
            ))}
          </div>
        ) : (
          <div class="crayons-card p-6 text-center color-secondary">
            {t('no_match')}
          </div>
        )}
      </div>
    );
  }

  const accPct = r.accuracy_percent || 0;
  const scorePct = r.max_possible_score > 0 ? Math.round((r.total_score / r.max_possible_score) * 100) : 0;
  let percentileTone = 'warning';
  if (r.percentile >= 75) percentileTone = 'success';
  else if (r.percentile >= 50) percentileTone = 'brand';

  return (
    <div>
      {/* Header with actions */}
      <div class="flex items-center justify-between mb-4 flex-wrap gap-2">
        <h1 class="crayons-title">{t('heading')}</h1>
        <div class="flex gap-2">
          <button class="crayons-btn mock-results__action" onClick={() => setReviewMode(true)}>
            {t('review_all')}
          </button>
          <a href={`/mock_exams/${slug}`} class="crayons-btn crayons-btn--secondary mock-results__action">
            {t('back_to_test')}
          </a>
        </div>
      </div>

      {/* Score Hero — ring + key stats */}
      <div class="crayons-card p-6 mb-4">
        <div class="flex flex-wrap gap-6 items-center justify-center">
          {/* Score Ring */}
          <div class="mock-results__ring">
            <svg viewBox="0 0 120 120" width="140" height="140">
              <circle cx="60" cy="60" r="52" fill="none" stroke="var(--card-border)" stroke-width="10" />
              <circle cx="60" cy="60" r="52" fill="none" class="mock-results__ring-progress"
                      stroke={scorePct >= 70 ? 'var(--accent-success)' : scorePct >= 40 ? 'var(--accent-warning)' : 'var(--accent-danger)'}
                      stroke-width="10" stroke-linecap="round"
                      stroke-dasharray={`${(scorePct / 100) * 327} 327`}
                      transform="rotate(-90 60 60)"
              />
            </svg>
            <div class="mock-results__ring-label">
              <span class="mock-results__ring-value">{scorePct}%</span>
              <span class="fs-xs color-secondary">{r.total_score}/{r.max_possible_score}</span>
            </div>
          </div>

          {/* Key stats grid */}
          <div class="grid gap-3 mock-results__stats">
            <ScoreItem label={t('stats.accuracy')} value={`${accPct}%`} />
            <ScoreItem label={t('stats.correct')} value={r.correct_count} tone="success" />
            <ScoreItem label={t('stats.incorrect')} value={r.incorrect_count} tone="danger" />
            <ScoreItem label={t('stats.unanswered')} value={r.unanswered_count} />
            <ScoreItem label={t('stats.percentile')} value={`${r.percentile || 0}%`} tone={percentileTone} />
            <ScoreItem label={t('stats.rank')} value={`#${r.rank || '—'}`} />
            <ScoreItem label={t('stats.avg_time')} value={t('seconds', { count: r.avg_time_per_question || 0 })} />
            <ScoreItem label={t('stats.questions')} value={r.total_questions} />
          </div>
        </div>
      </div>

      {/* Sections — progress bars */}
      {r.section_scores && Object.keys(r.section_scores).length > 0 && (
        <div class="crayons-card p-6 mb-4">
          <h2 class="crayons-subtitle-2 mb-3">{t('sections')}</h2>
          <div class="flex flex-col gap-4">
            {Object.entries(r.section_scores).map(([name, data]) => {
              const total = (data.correct || 0) + (data.incorrect || 0) + (data.unanswered || 0);
              return (
                <div key={name}>
                  <div class="flex justify-between items-center mb-1">
                    <span class="fw-bold fs-s">{name}</span>
                    <div class="flex gap-3 fs-xs color-secondary">
                      <span class="mock-results__correct">{t('section.correct', { count: data.correct })}</span>
                      <span class="mock-results__wrong">{t('section.wrong', { count: data.incorrect })}</span>
                      <span>{t('section.unanswered', { count: data.unanswered })}</span>
                      <span class="fw-bold">{t('section.points', { count: data.score })}</span>
                    </div>
                  </div>
                  <div class="mock-results__bar">
                    <div
                      class="mock-results__bar-fill mock-results__bar-fill--correct"
                      style={{ width: `${total > 0 ? (data.correct / total) * 100 : 0}%` }}
                    />
                    <div
                      class="mock-results__bar-fill mock-results__bar-fill--wrong"
                      style={{ width: `${total > 0 ? (data.incorrect / total) * 100 : 0}%` }}
                    />
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      )}

      {/* Comparative Analytics */}
      <ExamComparativeResults attempt={r} templateStats={templateStats} />

      {/* Leaderboard */}
      <div class="mt-4 mb-4">
        <ExamLeaderboard slug={slug} currentUserId={r.user_id} currentAttemptId={r.id} sets={sets} />
      </div>

      {/* Actions */}
      <div class="flex gap-3 flex-wrap mb-4">
        <a href="/mock_exams" class="crayons-btn crayons-btn--secondary mock-results__action">
          {t('all_mock_tests')}
        </a>
      </div>
    </div>
  );
}

function ScoreItem({ label, value, tone }) {
  return (
    <div class={`p-3 radius-default text-center mock-results__stat${tone ? ` mock-results__stat--${tone}` : ''}`}>
      <div class="fs-xs text-uppercase mock-results__stat-label">
        {label}
      </div>
      <div class="fw-bold fs-xl">{value}</div>
    </div>
  );
}
