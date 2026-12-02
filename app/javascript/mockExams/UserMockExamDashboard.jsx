import { h } from 'preact';
import { useState, useEffect, useMemo } from 'preact/hooks';
import { request } from '@utilities/http';
import { locale } from '@utilities/locale';

const t = (key, params) => locale(`views.mock_exams.js.dashboard.${key}`, params);

// good / fair / poor for a value against [good, fair] thresholds
const level = (value, [good, fair]) => {
  if (value >= good) return 'good';
  return value >= fair ? 'fair' : 'poor';
};

export function UserMockExamDashboard() {
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [sortBy, setSortBy] = useState('newest');
  const [perfFilter, setPerfFilter] = useState('all');

  useEffect(() => {
    request('/mock_exams/dashboard.json')
      .then((res) => res.json())
      .then((d) => {
        setData(d);
        setLoading(false);
      })
      .catch(() => setLoading(false));
  }, []);

  const filteredAttempts = useMemo(() => {
    if (!data?.attempts) return [];
    let list = data.attempts;

    if (search) {
      const q = search.toLowerCase();
      list = list.filter((a) => a.template_title?.toLowerCase().includes(q));
    }
    if (perfFilter === 'high') list = list.filter((a) => a.accuracy_percent >= 70);
    if (perfFilter === 'mid') list = list.filter((a) => a.accuracy_percent >= 40 && a.accuracy_percent < 70);
    if (perfFilter === 'low') list = list.filter((a) => a.accuracy_percent < 40);

    const sorted = [...list];
    if (sortBy === 'oldest') sorted.reverse();
    if (sortBy === 'score_high') sorted.sort((a, b) => b.accuracy_percent - a.accuracy_percent);
    if (sortBy === 'score_low') sorted.sort((a, b) => a.accuracy_percent - b.accuracy_percent);
    if (sortBy === 'percentile') sorted.sort((a, b) => (b.percentile || 0) - (a.percentile || 0));
    return sorted;
  }, [data, search, sortBy, perfFilter]);

  if (loading) {
    return (
      <div class="crayons-card p-6 flex justify-center">
        <div class="mock-spinner" aria-label={t('loading')} />
      </div>
    );
  }

  if (!data) {
    return (
      <div class="crayons-card p-6 text-center">
        <p class="color-secondary">{t('load_failed')}</p>
      </div>
    );
  }

  const hasFilters = search || perfFilter !== 'all';
  const percent = (value) => (value ? t('summary.percent', { value }) : t('summary.none'));

  return (
    <div>
      <div class="flex items-center justify-between mb-4 flex-wrap gap-2">
        <h1 class="crayons-title">{t('heading')}</h1>
        <a href="/mock_exams" class="crayons-btn crayons-btn--s">
          {t('all_tests')}
        </a>
      </div>

      {/* Only once the free daily limit is reached (MockExamAttemptPolicy::FREE_DAILY_ATTEMPTS) */}
      {!data.is_premium && data.upgrade_url && data.trial_attempts_remaining === 0 && (
        <div class="mock-dashboard__upgrade">
          <div class="flex items-center justify-between flex-wrap gap-3">
            <div>
              <p class="fw-bold fs-s mock-dashboard__upgrade-title">
                {t('upgrade.title')}
              </p>
              <p class="fs-s color-secondary mt-1">
                {t('upgrade.text')}
              </p>
            </div>
            <a href={data.upgrade_url} class="crayons-btn mock-dashboard__nowrap">
              {t('upgrade.button')}
            </a>
          </div>
        </div>
      )}

      {/* Summary Cards */}
      <div class="grid gap-3 mb-6 mock-dashboard__summary">
        <SummaryCard label={t('summary.total_attempts')} value={data.total_attempts} />
        <SummaryCard label={t('summary.completed')} value={data.completed_attempts} />
        <SummaryCard label={t('summary.best_score')} value={percent(data.best_score)} accent />
        <SummaryCard label={t('summary.avg_accuracy')} value={percent(data.avg_accuracy)} />
        <SummaryCard label={t('summary.streak')} value={t('summary.streak_value', { count: data.streak_days || 0 })} />
      </div>

      {/* Your scores over time + Accuracy by section side by side on desktop */}
      <div class="grid gap-4 mb-4 mock-dashboard__charts">
        {data.trend && data.trend.length > 1 && (
          <div class="crayons-card p-6">
            <h2 class="crayons-subtitle-2 mb-3">{t('trend_heading')}</h2>
            <PerformanceTrend trend={data.trend} />
          </div>
        )}
        {data.section_accuracy && Object.keys(data.section_accuracy).length > 0 && (
          <div class="crayons-card p-6">
            <h2 class="crayons-subtitle-2 mb-3">{t('sections_heading')}</h2>
            <TopicRadar sections={data.section_accuracy} />
          </div>
        )}
      </div>

      {/* Your attempts */}
      <div class="crayons-card p-6">
        <h2 class="crayons-subtitle-2 mb-3">{t('attempts_heading')}</h2>

        {data.attempts && data.attempts.length > 0 && (
          <div class="mb-4">
            {/* Filter bar */}
            <div class="flex flex-wrap items-center gap-3 mb-3 mock-dashboard__filters">
              <div class="mock-dashboard__search">
                <input type="text" class="crayons-textfield" placeholder={t('search_placeholder')}
                       aria-label={t('search_label')}
                       value={search} onInput={(e) => setSearch(e.target.value)} />
              </div>

              <DashPillGroup label={t('performance.label')} value={perfFilter} onChange={setPerfFilter}
                             options={['all', 'high', 'mid', 'low'].map((val) => [val, t(`performance.${val}`)])} />

              <DashPillGroup label={t('sort.label')} value={sortBy} onChange={setSortBy} className="mock-dashboard__sort"
                             options={['newest', 'oldest', 'score_high', 'score_low', 'percentile'].map((val) => [val, t(`sort.${val}`)])} />
            </div>

            {hasFilters && (
              <div class="flex items-center gap-2 mb-3">
                <span class="fs-s color-secondary">
                  {t('filtered', { count: filteredAttempts.length, total: data.attempts.length })}
                </span>
                <button class="crayons-btn crayons-btn--s crayons-btn--secondary mock-dashboard__clear"
                        onClick={() => { setSearch(''); setPerfFilter('all'); }}>
                  {t('clear')}
                </button>
              </div>
            )}
          </div>
        )}

        {(!data.attempts || data.attempts.length === 0) ? (
          <p class="color-secondary text-center">
            {t('empty')} <a href="/mock_exams">{t('empty_cta')}</a>
          </p>
        ) : filteredAttempts.length === 0 ? (
          <p class="color-secondary text-center">{t('no_match')}</p>
        ) : (
          <div class="flex flex-col gap-3">
            {filteredAttempts.map((a) => (
              <AttemptCard key={a.id} attempt={a} />
            ))}
          </div>
        )}
      </div>
    </div>
  );
}

function AttemptCard({ attempt: a }) {
  const accuracy = level(a.accuracy_percent, [70, 40]);
  const percentile = { good: 'good', fair: 'brand', poor: 'fair' }[level(a.percentile, [75, 50])];

  return (
    <div class="crayons-card crayons-card--secondary p-4 mock-dashboard__attempt">
      <div class="flex items-center justify-between flex-wrap gap-2">
        <div class="mock-dashboard__attempt-title">
          <div class="fw-bold">{a.template_title}</div>
          <div class="fs-xs color-secondary mt-1">{formatDate(a.submitted_at)}</div>
        </div>

        <div class="flex items-center gap-4 flex-wrap mock-dashboard__attempt-stats">
          <div class="text-center">
            <div class="fs-xs color-secondary">{t('attempt.score')}</div>
            <div class="fw-bold">{a.total_score}/{a.max_possible_score}</div>
          </div>
          <div class="text-center">
            <div class="fs-xs color-secondary">{t('attempt.accuracy')}</div>
            <div class={`fw-bold mock-dashboard__value--${accuracy}`}>{a.accuracy_percent}%</div>
          </div>
          <div class="text-center">
            <div class="fs-xs color-secondary">{t('attempt.percentile')}</div>
            <div class={`fw-bold mock-dashboard__value--${percentile}`}>{a.percentile || 0}%</div>
          </div>
          <a href={`/mock_exams/${a.template_slug}/attempts/${a.id}/results`}
             class="crayons-btn crayons-btn--secondary crayons-btn--s mock-dashboard__review">
            {t('attempt.review')}
          </a>
        </div>
      </div>

      {/* Accuracy bar */}
      <div class="mock-dashboard__bar mock-dashboard__bar--thin">
        <div class={`mock-dashboard__bar-fill mock-dashboard__bar-fill--${accuracy}`}
             style={{ width: `${a.accuracy_percent || 0}%` }} />
      </div>
    </div>
  );
}

function DashPillGroup({ label, value, onChange, options, className = '' }) {
  return (
    <div class={`flex items-center gap-1 ${className}`} role="group" aria-label={label}>
      <span class="color-secondary fw-medium mock-dashboard__filter-label">{label}:</span>
      {options.map(([val, lbl]) => (
        <button key={val}
                class={`crayons-btn crayons-btn--s mock-dashboard__pill ${value === val ? '' : 'crayons-btn--secondary'}`}
                aria-pressed={value === val}
                onClick={() => onChange(val)}
        >{lbl}</button>
      ))}
    </div>
  );
}

function SummaryCard({ label, value, accent }) {
  return (
    <div class={`mock-dashboard__summary-card ${accent ? 'mock-dashboard__summary-card--accent' : ''}`}>
      <div class="fs-xs text-uppercase mock-dashboard__summary-label">{label}</div>
      <div class="fs-xl fw-bold mt-1">{value}</div>
    </div>
  );
}

function PerformanceTrend({ trend }) {
  if (!trend || trend.length < 2) return null;

  const scores = trend.map((p) => p.accuracy_percent || 0);
  const maxScore = Math.max(...scores, 1);
  const width = 400;
  const height = 120;
  const padding = 20;

  const points = scores.map((s, i) => {
    const x = padding + (i / (scores.length - 1)) * (width - 2 * padding);
    const y = height - padding - (s / maxScore) * (height - 2 * padding);
    return `${x},${y}`;
  });

  const polyline = points.join(' ');

  return (
    <svg viewBox={`0 0 ${width} ${height}`} width="100%" class="mock-dashboard__trend" aria-hidden="true">
      {/* Grid lines */}
      {[0, 25, 50, 75, 100].map((pct) => {
        const y = height - padding - (pct / maxScore) * (height - 2 * padding);
        return (
          <g key={pct}>
            <line x1={padding} y1={y} x2={width - padding} y2={y} stroke="var(--card-border)" stroke-dasharray="4" />
            <text x={padding - 4} y={y + 3} text-anchor="end" font-size="8" fill="currentColor" opacity={0.5}>{pct}%</text>
          </g>
        );
      })}
      <polyline
        points={polyline}
        fill="none"
        stroke="var(--accent-brand)"
        stroke-width="2"
        stroke-linejoin="round"
      />
      {scores.map((s, i) => {
        const x = padding + (i / (scores.length - 1)) * (width - 2 * padding);
        const y = height - padding - (s / maxScore) * (height - 2 * padding);
        return (
          <circle key={i} cx={x} cy={y} r="3" fill="var(--accent-brand)" />
        );
      })}
    </svg>
  );
}

function TopicRadar({ sections }) {
  const names = Object.keys(sections);
  if (!names.length) return null;

  return (
    <div class="flex flex-col gap-2">
      {names.map((name) => {
        const acc = sections[name] || 0;
        const tier = level(acc, [70, 40]);

        return (
          <div key={name}>
            <div class="flex justify-between fs-s mb-1">
              <span>{name}</span>
              <span class={`fw-bold mock-dashboard__value--${tier}`}>{acc}%</span>
            </div>
            <div class="mock-dashboard__bar">
              <div class={`mock-dashboard__bar-fill mock-dashboard__bar-fill--${tier}`} style={{ width: `${acc}%` }} />
            </div>
          </div>
        );
      })}
    </div>
  );
}

function formatDate(dateStr) {
  if (!dateStr) return t('attempt.no_date');
  const d = new Date(dateStr);
  return d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' });
}
