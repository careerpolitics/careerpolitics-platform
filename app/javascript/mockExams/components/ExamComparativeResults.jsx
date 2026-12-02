import { h } from 'preact';
import { locale } from '@utilities/locale';

const t = (key, params) => locale(`views.mock_exams.js.results.compare.${key}`, params);

export function ExamComparativeResults({ attempt, templateStats }) {
  if (!templateStats || !attempt) return null;

  const s = templateStats;

  return (
    <div class="flex flex-col gap-4">
      <PercentileBar
        percentile={attempt.percentile}
        rank={attempt.rank}
        totalAttempts={s.total_attempts}
      />
      <ScoreHistogram
        distribution={s.score_distribution}
        userScore={attempt.total_score}
        maxScore={attempt.max_possible_score}
      />
      <SectionComparison
        userSections={attempt.section_scores}
        avgSections={s.section_averages}
      />
      <DifficultyBreakdown
        userAccuracy={attempt.accuracy_percent}
        difficultyAccuracy={s.difficulty_accuracy}
        userResponses={attempt.difficulty_breakdown}
      />
      <TimeAnalysis
        userAvgTime={attempt.avg_time_per_question}
        communityAvgTime={s.average_time_seconds ? (s.average_time_seconds / (attempt.total_questions || 1)).toFixed(1) : 0}
      />
    </div>
  );
}

function PercentileBar({ percentile, rank, totalAttempts }) {
  const pct = parseFloat(percentile) || 0;
  let tone = 'danger';
  if (pct >= 75) tone = 'success';
  else if (pct >= 50) tone = 'brand';
  else if (pct >= 25) tone = 'warning';

  return (
    <div class="crayons-card p-6">
      <h3 class="crayons-subtitle-2 mb-3">{t('performance')}</h3>
      <p class="fs-xl fw-bold mb-2 mock-compare__headline">
        {t('better_than', { percent: pct })}
      </p>
      <p class="fs-s color-secondary mb-4">
        {t('rank', { rank, total: totalAttempts })}
      </p>

      {/* Percentile bar */}
      <div class="mock-compare__percentile">
        <div class={`mock-compare__percentile-fill mock-compare__percentile-fill--${tone}`} style={{ width: `${pct}%` }} />
        <div class="mock-compare__percentile-marker" style={{ left: `${pct}%` }} />
      </div>
      <div class="flex justify-between fs-xs color-secondary mt-1">
        <span>0%</span>
        <span>25%</span>
        <span>50%</span>
        <span>75%</span>
        <span>100%</span>
      </div>
    </div>
  );
}

function ScoreHistogram({ distribution, userScore, maxScore }) {
  if (!distribution || !distribution.length) return null;

  const maxCount = Math.max(...distribution.map((d) => d.count), 1);

  return (
    <div class="crayons-card p-6">
      <h3 class="crayons-subtitle-2 mb-3">{t('distribution')}</h3>
      <svg viewBox="0 0 400 160" width="100%" class="mock-compare__histogram">
        {distribution.map((bucket, i) => {
          const barH = (bucket.count / maxCount) * 120;
          const x = i * 40;
          const isUserBucket = userScore >= bucket.min && userScore < bucket.max;

          return (
            <g key={i}>
              <rect
                x={x + 2}
                y={140 - barH}
                width={36}
                height={barH}
                rx={3}
                fill={isUserBucket ? 'var(--accent-brand)' : 'var(--card-secondary-bg)'}
                stroke={isUserBucket ? 'var(--accent-brand)' : 'none'}
                stroke-width={isUserBucket ? 2 : 0}
              />
              <text
                x={x + 20}
                y={155}
                text-anchor="middle"
                font-size="9"
                fill="currentColor"
                opacity={0.6}
              >
                {bucket.min}
              </text>
              {bucket.count > 0 && (
                <text
                  x={x + 20}
                  y={140 - barH - 4}
                  text-anchor="middle"
                  font-size="9"
                  fill="currentColor"
                  opacity={0.7}
                >
                  {bucket.count}
                </text>
              )}
            </g>
          );
        })}
      </svg>
      <div class="flex justify-between fs-xs color-secondary mt-1">
        <span>{t('low')}</span>
        <span>
          {t('your_score')} <strong>{userScore}</strong>
        </span>
        <span>{t('high')}</span>
      </div>
    </div>
  );
}

function SectionComparison({ userSections, avgSections }) {
  if (!userSections || !avgSections) return null;

  const sections = Object.keys(userSections);
  if (!sections.length) return null;

  return (
    <div class="crayons-card p-6">
      <h3 class="crayons-subtitle-2 mb-3">{t('section_comparison')}</h3>
      <div class="flex flex-col gap-3">
        {sections.map((name) => {
          const user = userSections[name];
          const avg = avgSections[name];
          if (!user) return null;

          const userScore = user.score || 0;
          const avgScore = avg?.avg_score || 0;
          const maxWidth = Math.max(userScore, avgScore, 1);
          const isAbove = userScore >= avgScore;
          const tone = isAbove ? 'above' : 'below';

          return (
            <div key={name}>
              <div class="flex justify-between fs-s mb-1">
                <span class="fw-bold">{name}</span>
                <span class={`mock-compare__delta--${tone}`}>
                  {t(isAbove ? 'above_average' : 'below_average', { score: userScore })}
                </span>
              </div>
              {/* Your score */}
              <div class="flex items-center gap-2 mb-1">
                <span class="fs-xs mock-compare__bar-label">{t('you')}</span>
                <div class="mock-compare__track">
                  <div class={`mock-compare__track-fill mock-compare__track-fill--${tone}`} style={{ width: `${(userScore / maxWidth) * 100}%` }} />
                </div>
                <span class="fs-xs mock-compare__bar-value">{userScore}</span>
              </div>
              {/* Average */}
              <div class="flex items-center gap-2">
                <span class="fs-xs mock-compare__bar-label">{t('avg')}</span>
                <div class="mock-compare__track">
                  <div class="mock-compare__track-fill mock-compare__track-fill--avg" style={{ width: `${(avgScore / maxWidth) * 100}%` }} />
                </div>
                <span class="fs-xs mock-compare__bar-value">{avgScore}</span>
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}

function DifficultyBreakdown({ difficultyAccuracy, userResponses }) {
  if (!difficultyAccuracy) return null;

  const levels = ['easy', 'medium', 'hard'];
  const colors = {
    easy: 'var(--accent-success)',
    medium: 'var(--accent-warning)',
    hard: 'var(--accent-danger)',
  };

  return (
    <div class="crayons-card p-6">
      <h3 class="crayons-subtitle-2 mb-3">{t('difficulty_breakdown')}</h3>
      <div class="grid gap-4 mock-compare__difficulty">
        {levels.map((level) => {
          const avgAcc = difficultyAccuracy[level] || 0;
          const userAcc = userResponses?.[level] || avgAcc;

          return (
            <div key={level} class="text-center">
              <RingChart percentage={userAcc} color={colors[level]} size={80} />
              <div class="mt-2 fw-bold fs-s">{t(`difficulty.${level}`)}</div>
              <div class="fs-xs color-secondary">
                {t('difficulty_detail', { you: userAcc, avg: avgAcc })}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}

function RingChart({ percentage, color, size }) {
  const r = (size - 8) / 2;
  const circumference = 2 * Math.PI * r;
  const offset = circumference - (percentage / 100) * circumference;

  return (
    <svg width={size} height={size} class="mock-compare__ring">
      <circle
        cx={size / 2}
        cy={size / 2}
        r={r}
        fill="none"
        stroke="var(--card-secondary-bg)"
        stroke-width="6"
      />
      <circle
        cx={size / 2}
        cy={size / 2}
        r={r}
        fill="none"
        stroke={color}
        stroke-width="6"
        stroke-dasharray={circumference}
        stroke-dashoffset={offset}
        stroke-linecap="round"
        transform={`rotate(-90 ${size / 2} ${size / 2})`}
      />
      <text
        x={size / 2}
        y={size / 2 + 5}
        text-anchor="middle"
        font-size="14"
        font-weight="bold"
        fill="currentColor"
      >
        {percentage}%
      </text>
    </svg>
  );
}

function TimeAnalysis({ userAvgTime, communityAvgTime }) {
  const userT = parseFloat(userAvgTime) || 0;
  const commT = parseFloat(communityAvgTime) || 0;
  const faster = userT < commT;

  return (
    <div class="crayons-card p-6">
      <h3 class="crayons-subtitle-2 mb-3">{t('time_analysis')}</h3>
      <div class="grid gap-4 mock-compare__time">
        <div class="text-center p-3 radius-default mock-compare__time-tile">
          <div class="fs-xs color-secondary">{t('your_avg')}</div>
          <div class="fs-xl fw-bold">{t('seconds', { seconds: userT })}</div>
        </div>
        <div class="text-center p-3 radius-default mock-compare__time-tile">
          <div class="fs-xs color-secondary">{t('community_avg')}</div>
          <div class="fs-xl fw-bold">{t('seconds', { seconds: commT })}</div>
        </div>
      </div>
      <p class={`fs-s mt-3 text-center mock-compare__verdict--${faster ? 'faster' : 'slower'}`}>
        {faster
          ? t('faster', { seconds: (commT - userT).toFixed(1) })
          : t('slower', { seconds: (userT - commT).toFixed(1) })}
      </p>
    </div>
  );
}
