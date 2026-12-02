import { h } from 'preact';
import { useState, useEffect, useRef } from 'preact/hooks';
import { locale } from '@utilities/locale';

// Counts down to an end time worked out once (now + timeRemainingSeconds), rather than subtracting a second per
// tick, so it stays right after the tab or app was in the background. The server has the real end time.
export function ExamTimer({ timeRemainingSeconds, onTimeUp }) {
  const [remaining, setRemaining] = useState(timeRemainingSeconds);
  const onTimeUpRef = useRef(onTimeUp);

  // Keep the callback ref current without re-triggering the interval
  useEffect(() => {
    onTimeUpRef.current = onTimeUp;
  }, [onTimeUp]);

  useEffect(() => {
    const endsAt = Date.now() + (timeRemainingSeconds || 0) * 1000;
    let done = false;
    setRemaining(timeRemainingSeconds || 0);

    let interval = null;
    const tick = () => {
      const left = Math.max(0, Math.round((endsAt - Date.now()) / 1000));
      setRemaining(left);
      if (left === 0 && !done) {
        done = true;
        clearInterval(interval);
        onTimeUpRef.current?.();
      }
    };
    interval = setInterval(tick, 1000);
    document.addEventListener('visibilitychange', tick);

    return () => {
      clearInterval(interval);
      document.removeEventListener('visibilitychange', tick);
    };
  }, [timeRemainingSeconds]);

  const hours = Math.floor(remaining / 3600);
  const minutes = Math.floor((remaining % 3600) / 60);
  const seconds = remaining % 60;

  const pad = (n) => String(n).padStart(2, '0');

  let level = '';
  if (remaining < 60) level = ' mock-timer--critical';
  else if (remaining < 300) level = ' mock-timer--low';

  return (
    <div
      class={`fw-bold fs-l mock-timer${level}`}
      role="timer"
      aria-label={locale('views.mock_exams.js.timer.left', { count: minutes + hours * 60 })}
    >
      {hours > 0 && `${pad(hours)}:`}
      {pad(minutes)}:{pad(seconds)}
    </div>
  );
}
