import { h } from 'preact';
import { useState, useEffect } from 'preact/hooks';
import { request } from '@utilities/http';
import { locale } from '@utilities/locale';

const t = (key, params) => locale(`views.mock_exams.js.results.leaderboard.${key}`, params);

const TIME_FILTERS = ['all', 'month', 'week'];

export function ExamLeaderboard({ slug, currentUserId, currentAttemptId, sets }) {
  const [entries, setEntries] = useState([]);
  const [loading, setLoading] = useState(true);
  const [timeFilter, setTimeFilter] = useState('all');
  const [setFilter, setSetFilter] = useState('');

  useEffect(() => {
    setLoading(true);
    let url = `/mock_exams/${slug}/leaderboard.json?filter=${timeFilter}`;
    if (setFilter) url += `&set=${setFilter}`;
    request(url)
      .then((res) => res.json())
      .then((data) => {
        setEntries(data.entries || []);
        setLoading(false);
      })
      .catch(() => setLoading(false));
  }, [slug, timeFilter, setFilter]);

  if (loading) {
    return (
      <div class="crayons-card p-6 flex justify-center">
        <div class="mock-spinner" aria-label={t('loading')} />
      </div>
    );
  }

  const availableSets = sets || [];

  return (
    <div class="crayons-card p-6">
      <div class="flex items-center justify-between mb-4 flex-wrap gap-2">
        <h3 class="crayons-subtitle-2">{t('heading')}</h3>
        <div class="flex gap-2 flex-wrap">
          {availableSets.length > 0 && (
            <select
              class="crayons-select fs-s mock-leaderboard__set"
              value={setFilter}
              aria-label={t('set_filter')}
              onChange={(e) => setSetFilter(e.target.value)}
            >
              <option value="">{t('all_sets')}</option>
              {availableSets.map((s) => (
                <option key={s.set_number} value={s.set_number}>
                  {s.label || t('set', { number: s.set_number })}
                </option>
              ))}
            </select>
          )}
          <div class="flex gap-1">
            {TIME_FILTERS.map((key) => (
              <button
                key={key}
                class={`crayons-btn crayons-btn--s ${
                  timeFilter === key ? '' : 'crayons-btn--secondary'
                }`}
                aria-pressed={timeFilter === key}
                onClick={() => setTimeFilter(key)}
              >
                {t(`filters.${key}`)}
              </button>
            ))}
          </div>
        </div>
      </div>

      {entries.length === 0 ? (
        <p class="color-secondary text-center">
          {t('empty')}
        </p>
      ) : (
        <table class="crayons-table mock-leaderboard__table">
          <thead>
          <tr>
            <th class="mock-leaderboard__rank-col">#</th>
            <th>{t('columns.name')}</th>
            <th>{t('columns.set')}</th>
            <th>{t('columns.score')}</th>
            <th>{t('columns.accuracy')}</th>
            <th>{t('columns.time')}</th>
          </tr>
          </thead>
          <tbody>
          {entries.map((entry, i) => {
            const isCurrentUser = entry.user_id === currentUserId;
            return (
              <tr
                key={entry.attempt_id}
                class={isCurrentUser ? 'mock-leaderboard__row--you' : undefined}
              >
                <td><RankBadge rank={i + 1} /></td>
                <td>
                  <div class="flex items-center gap-2">
                    {entry.profile_image && (
                      <img
                        src={entry.profile_image}
                        alt=""
                        class="mock-leaderboard__avatar"
                        loading="lazy"
                      />
                    )}
                    <span>
                      {entry.name || entry.username}
                      {isCurrentUser && (
                        <span class="fs-xs color-secondary"> {t('you')}</span>
                      )}
                    </span>
                  </div>
                </td>
                <td class="fs-s">
                  {entry.set_label || (entry.pool_set ? t('set', { number: entry.pool_set }) : t('random'))}
                </td>
                <td>{entry.total_score} / {entry.max_possible_score}</td>
                <td>{entry.accuracy_percent}%</td>
                <td>{formatTime(entry.time_taken_seconds)}</td>
              </tr>
            );
          })}
          </tbody>
        </table>
      )}
    </div>
  );
}

// The top three in the brand colour, the rest plain (numbers, as on the test page)
function RankBadge({ rank }) {
  if (rank <= 3) {
    return <strong class="mock-leaderboard__top" aria-label={t('rank', { rank })}>{rank}</strong>;
  }
  return <span class="color-secondary">{rank}</span>;
}

function formatTime(seconds) {
  if (!seconds) return '—';
  const m = Math.floor(seconds / 60);
  const s = seconds % 60;
  return t('time', { minutes: m, seconds: s });
}
