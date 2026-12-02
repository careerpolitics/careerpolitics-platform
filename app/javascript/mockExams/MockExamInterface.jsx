import { h, Fragment } from 'preact';
import { useState, useEffect, useCallback, useMemo, useRef } from 'preact/hooks';
import { request } from '@utilities/http';
import { locale } from '@utilities/locale';
import { Modal } from '@crayons';
import { ExamTimer } from './components/ExamTimer';
import { QuestionDisplay } from './components/QuestionDisplay';
import { QuestionPalette } from './components/QuestionPalette';
import { sectionIndexResolver } from './sections';
import { Icon } from './components/Icon';
import { ExamCalculator } from './components/ExamCalculator';
import { ExamScratchpad } from './components/ExamScratchpad';

// Answers not yet confirmed by the server, per question (survive a reload or going offline)
const pendingKey = (attemptId) => `mock_exam_pending_${attemptId}`;
// The last copy of the exam (questions, time left), so a reload while offline still opens it
const dataKey = (attemptId) => `mock_exam_data_${attemptId}`;
const LEGACY_KEY_PREFIX = 'mock_exam_responses_';
const RETRY_MS = 15000;
// Coming back to the tab or app after this long: the time and section are re-read from the server
const RESYNC_AFTER_MS = 20000;

const t = (key, params) => locale(`views.mock_exams.js.exam.${key}`, params);

function readJSON(key, fallback) {
  try {
    const value = localStorage.getItem(key);
    return value ? JSON.parse(value) : fallback;
  } catch {
    return fallback;
  }
}

function writeJSON(key, value) {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // storage full: answers still go to the server
  }
}

export function MockExamInterface({ slug, attemptId }) {
  const [examData, setExamData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [currentIndex, setCurrentIndex] = useState(0);
  const [responses, setResponses] = useState({});
  const [pendingCount, setPendingCount] = useState(0);
  const [offline, setOffline] = useState(false);
  const [notice, setNotice] = useState(null);
  const [submitting, setSubmitting] = useState(false);
  const [showCalculator, setShowCalculator] = useState(false);
  const [showScratchpad, setShowScratchpad] = useState(false);
  const [language, setLanguage] = useState('en');
  const [isFullscreen, setIsFullscreen] = useState(!!document.fullscreenElement);
  const [showPalette, setShowPalette] = useState(false);
  const [isMobile, setIsMobile] = useState(false);
  const [showSubmitConfirm, setShowSubmitConfirm] = useState(false);
  const [showSectionConfirm, setShowSectionConfirm] = useState(false);
  const [showFullscreenPrompt, setShowFullscreenPrompt] = useState(false);
  // Tracks whether the exam was in fullscreen when the submit dialog opened,
  // so we can restore that state if the user cancels.
  const wasFullscreenBeforeConfirm = useRef(false);
  const timePerQuestion = useRef({});
  const questionStartTime = useRef(Date.now());
  const questionRefs = useRef({});
  const responsesRef = useRef({});
  const pendingRef = useRef({});
  const submittingRef = useRef(false);
  const finishedRef = useRef(false);
  const hiddenAt = useRef(null);
  const nextSectionPending = useRef(false);
  const goToNextSectionRef = useRef(null);
  // Inside the Android app the test's header is the only one: it gets a ✕ that asks the app before leaving
  const inApp = typeof document !== 'undefined' && document.documentElement.classList.contains('cp-native-app')
    && !!(window.AndroidBridge && window.AndroidBridge.leaveMockTestMessage);

  responsesRef.current = responses;

  // Detect mobile viewport
  useEffect(() => {
    const mq = window.matchMedia('(max-width: 768px)');
    setIsMobile(mq.matches);
    const handler = (e) => setIsMobile(e.matches);
    mq.addEventListener('change', handler);
    return () => mq.removeEventListener('change', handler);
  }, []);

  const persistPending = useCallback(() => {
    writeJSON(pendingKey(attemptId), pendingRef.current);
    setPendingCount(Object.keys(pendingRef.current).length);
  }, [attemptId]);

  const clearLocalCopies = useCallback(() => {
    finishedRef.current = true;
    [pendingKey(attemptId), dataKey(attemptId), `${LEGACY_KEY_PREFIX}${attemptId}`, `mock_exam_scratchpad_${attemptId}`]
      .forEach((key) => localStorage.removeItem(key));
  }, [attemptId]);

  // Server answers, with the ones still waiting to be sent on top
  const applyData = useCallback((data) => {
    pendingRef.current = readJSON(pendingKey(attemptId), {});
    const merged = { ...(data.responses || {}) };
    Object.entries(pendingRef.current).forEach(([questionId, entry]) => {
      merged[questionId] = { ...merged[questionId], ...entry.state };
    });
    responsesRef.current = merged;
    setResponses(merged);
    setPendingCount(Object.keys(pendingRef.current).length);
    setExamData(data);
  }, [attemptId]);

  const load = useCallback(() =>
    request(`/mock_exams/${slug}/attempts/${attemptId}.json`)
      .then((res) => res.json())
      .then((data) => {
        if (data.redirect_to && !data.questions) {
          // Submitted or timed out (maybe on another device): show the result
          clearLocalCopies();
          // Replaces this page in the history: back from the result doesn't return to the finished test
          window.location.replace(data.redirect_to);
          return;
        }
        writeJSON(dataKey(attemptId), { ...data, cached_at: Date.now() });
        setOffline(false);
        applyData(data);
      }), [slug, attemptId, applyData, clearLocalCopies]);

  // Load exam data (from the last copy when offline) + auto-fullscreen from URL param
  useEffect(() => {
    load()
      .catch(() => {
        const cached = readJSON(dataKey(attemptId), null);
        if (!cached) return;
        const elapsed = Math.round((Date.now() - (cached.cached_at || Date.now())) / 1000);
        const less = (seconds) => (seconds == null ? seconds : Math.max(0, seconds - elapsed));
        setOffline(true);
        applyData({
          ...cached,
          time_remaining_seconds: less(cached.time_remaining_seconds),
          section_time_remaining_seconds: less(cached.section_time_remaining_seconds),
        });
      })
      .finally(() => setLoading(false));

    try {
      const wantFs = sessionStorage.getItem('mock_exam_fullscreen') === '1'
        || new URLSearchParams(window.location.search).get('fs') === '1';
      if (wantFs) {
        sessionStorage.removeItem('mock_exam_fullscreen');
        if (!document.fullscreenElement && typeof document.documentElement.requestFullscreen === 'function') {
          document.documentElement.requestFullscreen().catch(() => {
            // Browser blocked auto-fullscreen — show a prompt overlay
            setShowFullscreenPrompt(true);
          });
        }
      }
    } catch { /* ignore */ }
  }, [slug, attemptId]); // eslint-disable-line react-hooks/exhaustive-deps

  // Sends the waiting answers in turn, until none are left (answers given meanwhile go in the next round). A network
  // or server error keeps them for later; "time up" (410) re-reads the attempt (the next section, or the result).
  const runFlush = useCallback(async () => {
    let gone = false;
    try {
      // eslint-disable-next-line no-constant-condition
      while (true) {
        const entries = Object.entries(pendingRef.current);
        if (!entries.length) break;
        // eslint-disable-next-line no-restricted-syntax
        for (const [questionId, entry] of entries) {
          const payload = {
            mock_exam_response: {
              selected_option_key: entry.state.selected_option_key || null,
              marked_for_review: !!entry.state.marked_for_review,
              time_spent_seconds: timePerQuestion.current[questionId] || 0,
            },
          };
          let res;
          try {
            // eslint-disable-next-line no-await-in-loop
            res = await request(entry.responseId ? `/mock_exam_responses/${entry.responseId}` : '/mock_exam_responses', {
              method: entry.responseId ? 'PATCH' : 'POST',
              body: JSON.stringify(entry.responseId
                ? payload
                : { mock_exam_attempt_id: attemptId, mock_exam_question_id: questionId, ...payload }),
              headers: { 'Content-Type': 'application/json' },
            });
          } catch {
            setOffline(true);
            return;
          }
          const current = pendingRef.current[questionId] === entry;
          if (res.status === 410) {
            if (current) delete pendingRef.current[questionId];
            gone = true;
            break;
          }
          if (res.status === 401 || res.status === 403) {
            setOffline(true);
            setNotice(t('notices.session_ended'));
            return;
          }
          if (!res.ok) {
            // Only a validation error (422 with errors) can't be fixed by retrying; anything else (server error,
            // rate limit, an expired form token) is kept and sent again later
            let validation = false;
            if (res.status === 422) {
              // eslint-disable-next-line no-await-in-loop
              const body = await res.json().catch(() => ({}));
              validation = Array.isArray(body.errors);
            }
            if (!validation) {
              setOffline(true);
              return;
            }
            if (current) delete pendingRef.current[questionId];
            continue; // eslint-disable-line no-continue
          }
          if (current) delete pendingRef.current[questionId];
          // eslint-disable-next-line no-await-in-loop
          const saved = await res.json().catch(() => ({}));
          setResponses((prev) => {
            const next = { ...prev, [questionId]: { ...prev[questionId], id: saved.id || prev[questionId]?.id, visited: true } };
            responsesRef.current = next;
            return next;
          });
        }
        if (gone) break;
      }
      setOffline(false);
    } finally {
      persistPending();
    }
    if (gone) await load().catch(() => {});
  }, [attemptId, persistPending, load]);

  // One send at a time; callers (submit, next section) get the running one and can wait for it
  const flushPromise = useRef(null);
  const flush = useCallback(() => {
    if (finishedRef.current) return Promise.resolve();
    if (!flushPromise.current) {
      flushPromise.current = runFlush().finally(() => {
        flushPromise.current = null;
      });
    }
    return flushPromise.current;
  }, [runFlush]);

  // Retry when the connection comes back, and every few seconds while answers are waiting
  useEffect(() => {
    const onOnline = () => {
      flush();
      // A section's time ran out while offline: move on now
      if (nextSectionPending.current) goToNextSectionRef.current?.();
    };
    window.addEventListener('online', onOnline);
    const timer = setInterval(() => {
      if (Object.keys(pendingRef.current).length) flush();
    }, RETRY_MS);
    return () => {
      window.removeEventListener('online', onOnline);
      clearInterval(timer);
    };
  }, [flush]);

  // Back after a while (phone locked, app in the background): re-read time and section from the server
  useEffect(() => {
    const onVisibility = () => {
      if (document.hidden) {
        hiddenAt.current = Date.now();
      } else if (hiddenAt.current && Date.now() - hiddenAt.current > RESYNC_AFTER_MS) {
        hiddenAt.current = null;
        flush();
        load().catch(() => setOffline(true));
      }
    };
    document.addEventListener('visibilitychange', onVisibility);
    return () => document.removeEventListener('visibilitychange', onVisibility);
  }, [flush, load]);

  // Leaving the page by accident (a link, closing the tab): the browser asks first
  useEffect(() => {
    const onBeforeUnload = (e) => {
      if (finishedRef.current || submittingRef.current) return undefined;
      e.preventDefault();
      e.returnValue = '';
      return '';
    };
    window.addEventListener('beforeunload', onBeforeUnload);
    return () => window.removeEventListener('beforeunload', onBeforeUnload);
  }, []);

  // Track time on current question
  useEffect(() => {
    questionStartTime.current = Date.now();
  }, [currentIndex]);

  // Track fullscreen state changes
  useEffect(() => {
    const handleFsChange = () => setIsFullscreen(!!document.fullscreenElement);
    document.addEventListener('fullscreenchange', handleFsChange);
    return () => {
      document.removeEventListener('fullscreenchange', handleFsChange);
      if (document.fullscreenElement) {
        document.exitFullscreen().catch(() => {});
      }
    };
  }, []);

  const canFullscreen = typeof document.documentElement.requestFullscreen === 'function';

  const toggleFullscreen = useCallback(() => {
    if (document.fullscreenElement) {
      document.exitFullscreen().catch(() => {});
    } else {
      document.documentElement.requestFullscreen().catch(() => {});
    }
  }, []);

  // Stable: the Modal's focus trap restarts (and calls onClose) when its onClose changes
  const closeFullscreenPrompt = useCallback(() => setShowFullscreenPrompt(false), []);

  const recordTimeOnQuestion = useCallback(() => {
    if (!examData) return;
    const q = examData.questions[currentIndex];
    if (!q) return;
    const elapsed = Math.round((Date.now() - questionStartTime.current) / 1000);
    const prev = timePerQuestion.current[q.id] || 0;
    timePerQuestion.current[q.id] = prev + elapsed;
    questionStartTime.current = Date.now();
  }, [currentIndex, examData]);

  // ---- timed sections

  const sectionsConfig = examData?.template.sections_config;
  const sectionOf = useMemo(() => sectionIndexResolver(sectionsConfig), [sectionsConfig]);
  const sectional = !!examData?.sectional;
  const sectionIndex = examData?.section_index || 0;
  const sectionCount = (examData?.template.sections_config || []).length;
  const isLocked = useCallback(
    (question) => sectional && question && sectionOf(question.section_name) !== null
      && sectionOf(question.section_name) !== sectionIndex,
    [sectional, sectionIndex, sectionOf],
  );

  // Changes a question's answer state; it's saved right away, or queued while offline
  const updateResponse = useCallback((question, changes) => {
    if (!question || isLocked(question)) return;
    const prev = responsesRef.current[question.id] || {};
    const next = { ...prev, ...changes, visited: true };
    responsesRef.current = { ...responsesRef.current, [question.id]: next };
    setResponses(responsesRef.current);
    pendingRef.current[question.id] = {
      responseId: prev.id,
      state: { selected_option_key: next.selected_option_key || null, marked_for_review: !!next.marked_for_review, visited: true },
    };
    persistPending();
    flush();
  }, [isLocked, persistPending, flush]);

  // Opening a question counts as a visit ("Not answered" instead of "Not visited" in the palette)
  useEffect(() => {
    const question = examData?.questions?.[currentIndex];
    if (question && !responsesRef.current[question.id]?.visited && !isLocked(question)) {
      updateResponse(question, {});
    }
  }, [examData, currentIndex]); // eslint-disable-line react-hooks/exhaustive-deps

  // Timed sections: start on the current section's first question
  useEffect(() => {
    if (!sectional || !examData) return;
    const current = examData.questions[currentIndex];
    if (current && !isLocked(current)) return;
    const first = examData.questions.findIndex((q) => !isLocked(q));
    if (first >= 0) setCurrentIndex(first);
  }, [examData, sectionIndex]); // eslint-disable-line react-hooks/exhaustive-deps

  const handleSelectOption = useCallback((question, optionKey) => {
    recordTimeOnQuestion();
    updateResponse(question, { selected_option_key: optionKey });
  }, [recordTimeOnQuestion, updateResponse]);

  const handleMarkForReview = useCallback((question) => {
    const current = responsesRef.current[question.id] || {};
    updateResponse(question, { marked_for_review: !current.marked_for_review });
  }, [updateResponse]);

  const handleClearResponse = useCallback((question) => {
    updateResponse(question, { selected_option_key: null });
  }, [updateResponse]);

  // Performs the actual submission. Kept separate so it can be triggered both
  // from the confirmation dialog and automatically when the timer runs out.
  const performSubmit = useCallback(async ({ auto = false } = {}) => {
    if (submittingRef.current) return;
    submittingRef.current = true;
    setSubmitting(true);
    recordTimeOnQuestion();
    await flush();

    if (Object.keys(pendingRef.current).length && !auto) {
      submittingRef.current = false;
      setSubmitting(false);
      setNotice(t('notices.offline_submit'));
      return;
    }

    try {
      const res = await request(`/mock_exams/${slug}/attempts/${attemptId}/submit`, {
        method: 'PATCH',
        body: JSON.stringify({ time_per_question: timePerQuestion.current }),
        headers: { 'Content-Type': 'application/json' },
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok || !data.redirect_to) throw new Error(`submit failed (${res.status})`);
      clearLocalCopies();
      window.location.replace(data.redirect_to);
    } catch {
      submittingRef.current = false;
      setSubmitting(false);
      setNotice(auto ? t('notices.time_up_offline') : t('notices.submit_failed'));
    }
  }, [slug, attemptId, recordTimeOnQuestion, flush, clearLocalCopies]);

  // Opens the in-DOM confirmation modal. We use a custom modal rather than
  // window.confirm() because native dialogs force the browser to exit the
  // Fullscreen API, leaving the user stuck in windowed mode on cancel.
  const handleSubmit = useCallback(() => {
    if (submitting) return;
    wasFullscreenBeforeConfirm.current = !!document.fullscreenElement;
    setShowSubmitConfirm(true);
  }, [submitting]);

  const handleConfirmSubmit = useCallback(() => {
    wasFullscreenBeforeConfirm.current = false;
    setShowSubmitConfirm(false);
    performSubmit();
  }, [performSubmit]);

  // Restores the prior fullscreen state on cancel. requestFullscreen() must be
  // called from within this user-gesture (button click) handler or the browser
  // will reject it. The dialogs' Modal calls this again as it closes (its focus trap ends): it restores only once.
  const handleCancelSubmit = useCallback(() => {
    const restore = wasFullscreenBeforeConfirm.current;
    wasFullscreenBeforeConfirm.current = false;
    setShowSubmitConfirm(false);
    setShowSectionConfirm(false);
    if (restore && !document.fullscreenElement && canFullscreen) {
      document.documentElement.requestFullscreen().catch(() => {});
    }
  }, [canFullscreen]);

  // Timed sections: on to the next section (early, or when its time is up)
  const goToNextSection = useCallback(async () => {
    wasFullscreenBeforeConfirm.current = false;
    setShowSectionConfirm(false);
    recordTimeOnQuestion();
    await flush();
    try {
      const res = await request(`/mock_exams/${slug}/attempts/${attemptId}/next_section`, {
        method: 'PATCH',
        body: JSON.stringify({ from: sectionIndex }),
        headers: { 'Content-Type': 'application/json' },
      });
      if (!res.ok) throw new Error(`next section failed (${res.status})`);
      const data = await res.json();
      nextSectionPending.current = false;
      writeJSON(dataKey(attemptId), { ...data, cached_at: Date.now() });
      applyData(data);
    } catch {
      nextSectionPending.current = true;
      setNotice(t('notices.next_section_offline'));
    }
  }, [slug, attemptId, sectionIndex, recordTimeOnQuestion, flush, applyData]);

  goToNextSectionRef.current = goToNextSection;

  // Time up: the test is submitted (the server closes it at the end time anyway); with timed sections, the
  // next section starts
  const handleTimeUp = useCallback(() => {
    if (sectional && sectionIndex < sectionCount - 1) goToNextSection();
    else performSubmit({ auto: true });
  }, [sectional, sectionIndex, sectionCount, goToNextSection, performSubmit]);

  const handleNavigate = useCallback(
    (index) => {
      if (examData && isLocked(examData.questions[index])) return;
      recordTimeOnQuestion();
      setCurrentIndex(index);
      // In all-at-once mode, scroll the target question into view
      const el = questionRefs.current[index];
      if (el) {
        el.scrollIntoView({ behavior: 'smooth', block: 'start' });
      }
    },
    [examData, isLocked, recordTimeOnQuestion],
  );

  // Keyboard shortcuts: A/B/C/D to select options, arrow keys to navigate
  useEffect(() => {
    // Not behind an open dialog
    if (!examData?.questions?.length || showSubmitConfirm || showSectionConfirm) return;
    const handler = (e) => {
      if (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA') return;
      const key = e.key.toUpperCase();
      const q = examData.questions[currentIndex];
      if (!q) return;
      const optionKeys = (q.options || []).map((o) => o.key);
      if (optionKeys.includes(key)) {
        e.preventDefault();
        handleSelectOption(q, key);
      } else if (e.key === 'ArrowLeft' && currentIndex > 0) {
        e.preventDefault();
        handleNavigate(currentIndex - 1);
      } else if (e.key === 'ArrowRight' && currentIndex < examData.questions.length - 1) {
        e.preventDefault();
        handleNavigate(currentIndex + 1);
      }
    };
    document.addEventListener('keydown', handler);
    return () => document.removeEventListener('keydown', handler);
  }, [examData, currentIndex, handleSelectOption, handleNavigate, showSubmitConfirm, showSectionConfirm]);

  if (loading || !examData || !examData.questions?.length) {
    return (
      <div class="mock-exam mock-exam--status">
        {loading ? <div class="mock-spinner mock-exam__spinner" aria-label={t('loading')} /> : null}
        <p class="color-secondary fs-l">{loading ? t('loading') : t('offline_unsaved')}</p>
        {!loading && (
          <button class="crayons-btn crayons-btn--secondary" onClick={() => window.location.reload()}>{t('try_again')}</button>
        )}
      </div>
    );
  }

  const questions = examData.questions;
  const currentQuestion = questions[currentIndex];
  const currentResponse = responses[currentQuestion.id] || {};
  const template = examData.template;
  const isAllAtOnce = template.question_display_mode === 'all_at_once';
  const currentSectionName = sectional ? (template.sections_config[sectionIndex] || {}).name : null;
  const lastSection = !sectional || sectionIndex >= sectionCount - 1;

  const answeredCount = questions.filter(
    (q) => responses[q.id]?.selected_option_key,
  ).length;
  const markedCount = questions.filter((q) => responses[q.id]?.marked_for_review).length;
  const sectionQuestions = sectional ? questions.filter((q) => !isLocked(q)) : questions;
  const sectionAnswered = sectionQuestions.filter((q) => responses[q.id]?.selected_option_key).length;

  // Previous / next question this person can open (timed sections: within the current section)
  const step = (direction) => {
    for (let i = currentIndex + direction; i >= 0 && i < questions.length; i += direction) {
      if (!isLocked(questions[i])) return i;
    }
    return null;
  };
  const prevIndex = step(-1);
  const nextIndex = step(1);

  const waiting = t('waiting', { count: pendingCount });
  let syncLabel = t('sync.saved');
  if (offline) syncLabel = t(navigator.onLine === false ? 'sync.offline' : 'sync.not_saved', { waiting });
  else if (pendingCount > 0) syncLabel = t('sync.saving');
  const unanswered = questions.length - answeredCount;

  const actionButtons = (
    <Fragment>
      <button
        class={`crayons-btn crayons-btn--s mock-exam__action ${currentResponse.marked_for_review ? '' : 'crayons-btn--secondary'}`}
        onClick={() => handleMarkForReview(currentQuestion)}
      >
        {currentResponse.marked_for_review ? t('marked_for_review') : t('mark_for_review')}
      </button>
      <button
        class="crayons-btn crayons-btn--secondary crayons-btn--s mock-exam__action"
        onClick={() => handleClearResponse(currentQuestion)}
      >
        {t('clear')}
      </button>
    </Fragment>
  );

  return (
    <div class={`mock-exam-screen mock-exam${isMobile ? ' mock-exam--mobile' : ''}`}>
      <div class="mock-exam__topbar">
        {inApp && (
          <button
            type="button"
            class="crayons-btn crayons-btn--s crayons-btn--ghost mock-exam__leave"
            aria-label={t('leave')}
            onClick={() => window.AndroidBridge.leaveMockTestMessage()}
          >
            <Icon name="close" size={22} />
          </button>
        )}
        <div class="mock-exam__heading">
          <div class="fw-bold mock-exam__title">{template.title}</div>
          <div class="fs-xs color-secondary mock-exam__sync" role="status" aria-live="polite">
            {sectional ? `${t('section_of', { index: sectionIndex + 1, count: sectionCount })} · ` : ''}
            <span class={offline ? 'mock-exam__sync-label--offline' : undefined}>{syncLabel}</span>
          </div>
        </div>
        <div class="flex items-center gap-3">
          <div class="mock-exam__pill" title={sectional ? t('section_time_left') : t('time_left')}>
            <ExamTimer
              timeRemainingSeconds={sectional ? examData.section_time_remaining_seconds : examData.time_remaining_seconds}
              onTimeUp={handleTimeUp}
            />
          </div>
          <div class="mock-exam__pill">
            <span class="fs-xs color-secondary">{sectional ? t('section') : t('progress')}</span>
            <span class="fw-bold fs-s">
              {sectional ? sectionAnswered : answeredCount}
              <span class="color-secondary fw-normal">/{sectional ? sectionQuestions.length : questions.length}</span>
            </span>
          </div>
        </div>

        <div class="mock-exam__tools">
          {template.has_calculator && (
            <button
              className={`crayons-btn crayons-btn--s mock-exam__tool ${showCalculator ? '' : 'crayons-btn--secondary'}`}
              onClick={() => setShowCalculator(!showCalculator)}
              aria-pressed={showCalculator}
            >
              {t('calculator')}
            </button>
          )}
          {template.has_scratchpad && (
            <button
              className={`crayons-btn crayons-btn--s mock-exam__tool ${showScratchpad ? '' : 'crayons-btn--secondary'}`}
              onClick={() => setShowScratchpad(!showScratchpad)}
              aria-pressed={showScratchpad}
            >
              {t('scratchpad')}
            </button>
          )}
          <button
            className="crayons-btn crayons-btn--s crayons-btn--secondary mock-exam__tool"
            onClick={() => setLanguage(language === 'en' ? 'hi' : 'en')}
            aria-label={language === 'en' ? t('show_hindi') : t('show_english')}
          >
            {language === 'en' ? 'हिन्दी' : 'English'}
          </button>
          {canFullscreen && !isMobile && (
            <button
              className="crayons-btn crayons-btn--s crayons-btn--secondary mock-exam__tool"
              onClick={toggleFullscreen}
            >
              {isFullscreen ? t('exit_fullscreen') : t('fullscreen')}
            </button>
          )}
          {lastSection ? (
            <button
              className="crayons-btn crayons-btn--s crayons-btn--danger fw-bold mock-exam__finish"
              onClick={handleSubmit}
              disabled={submitting}
            >
              {submitting ? '...' : t('submit')}
            </button>
          ) : (
            <button
              className="crayons-btn crayons-btn--s fw-bold mock-exam__finish"
              onClick={() => {
                wasFullscreenBeforeConfirm.current = !!document.fullscreenElement;
                setShowSectionConfirm(true);
              }}
            >
              {t('next_section')}
            </button>
          )}
        </div>
      </div>

      {notice && (
        <div role="alert" class="fs-s mock-exam__notice">
          <span>{notice}</span>
          <button class="crayons-btn crayons-btn--s crayons-btn--ghost" onClick={() => setNotice(null)} aria-label={t('dismiss')}>
            <Icon name="close" />
          </button>
        </div>
      )}

      <div class="mock-exam__main">
        <div class="mock-exam__questions">
          {sectional && (
            <p class="fs-s color-secondary mb-2">
              <strong>{currentSectionName}</strong>
              {` · ${lastSection ? t('last_section') : t('next_section_hint')}`}
            </p>
          )}
          {isAllAtOnce ? (
            /* All-at-once mode: render every question in a scrollable list */
            <div class="flex flex-col gap-4">
              {questions.map((q, idx) => {
                if (isLocked(q)) return null;
                const resp = responses[q.id] || {};
                return (
                  <div
                    key={q.id}
                    ref={(el) => {
                      questionRefs.current[idx] = el;
                    }}
                  >
                    <QuestionDisplay
                      question={q}
                      selectedOption={resp.selected_option_key}
                      onSelectOption={(key) => handleSelectOption(q, key)}
                      isReview={false}
                      language={language}
                      questionNumber={idx + 1}
                      totalQuestions={questions.length}
                    />
                    <div class="flex items-center gap-2 mt-2 mock-exam__question-actions">
                      <button
                        class="crayons-btn crayons-btn--secondary crayons-btn--s mock-exam__small-action"
                        onClick={() => handleClearResponse(q)}
                      >
                        {t('clear')}
                      </button>
                      <button
                        class={`crayons-btn crayons-btn--s mock-exam__small-action ${resp.marked_for_review ? '' : 'crayons-btn--secondary'}`}
                        onClick={() => handleMarkForReview(q)}
                      >
                        {resp.marked_for_review ? t('marked') : t('review')}
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          ) : (
            <div>
              <QuestionDisplay
                question={currentQuestion}
                selectedOption={currentResponse.selected_option_key}
                onSelectOption={(key) => handleSelectOption(currentQuestion, key)}
                isReview={false}
                language={language}
                questionNumber={currentIndex + 1}
                totalQuestions={questions.length}
              />

              {/* Question navigation (desktop; phones have the bottom bar) */}
              {!isMobile && (
                <div class="flex items-center justify-between mt-3 mock-exam__nav">
                  <div class="flex gap-2">{actionButtons}</div>
                  <div class="flex gap-2">
                    <button
                      class="crayons-btn crayons-btn--secondary mock-exam__action"
                      onClick={() => prevIndex !== null && handleNavigate(prevIndex)}
                      disabled={prevIndex === null}
                    >
                      {t('prev')}
                    </button>
                    <button
                      class="crayons-btn mock-exam__action"
                      onClick={() => nextIndex !== null && handleNavigate(nextIndex)}
                      disabled={nextIndex === null}
                    >
                      {t('save_next')}
                    </button>
                  </div>
                </div>
              )}
            </div>
          )}
        </div>

        {!isMobile && (
          <div class="mock-exam__sidebar">
            <QuestionPalette
              questions={questions}
              responses={responses}
              currentIndex={currentIndex}
              onNavigate={handleNavigate}
              sectionsConfig={template.sections_config}
              isLocked={isLocked}
            />
          </div>
        )}

        {/* Phones: the question list as a bottom sheet */}
        {isMobile && showPalette && (
          <Fragment>
            <div class="mock-exam__scrim" onClick={() => setShowPalette(false)} />
            <div class="mock-exam__sheet">
              <div class="flex items-center justify-end mb-1">
                <button
                  class="crayons-btn crayons-btn--s crayons-btn--secondary mock-exam__small-action"
                  onClick={() => setShowPalette(false)}
                >
                  {t('close')}
                </button>
              </div>
              <QuestionPalette
                questions={questions}
                responses={responses}
                currentIndex={currentIndex}
                onNavigate={(i) => {
                  handleNavigate(i);
                  setShowPalette(false);
                }}
                sectionsConfig={template.sections_config}
                isLocked={isLocked}
              />
            </div>
          </Fragment>
        )}
      </div>

      {/* Phones: the actions stay at the bottom, above the app's own bar */}
      {isMobile && !isAllAtOnce && (
        <div class="mock-exam__bottombar">
          <button
            class="crayons-btn crayons-btn--secondary crayons-btn--s mock-exam__palette-toggle"
            onClick={() => setShowPalette(!showPalette)}
            aria-label={t('all_questions')}
          >
            <Icon name="grid" label={t('question_list')} />
          </button>
          {actionButtons}
          <button
            class="crayons-btn mock-exam__next"
            onClick={() => (nextIndex !== null ? handleNavigate(nextIndex) : setShowPalette(true))}
          >
            {nextIndex !== null ? t('save_next') : t('review_all')}
          </button>
        </div>
      )}

      {/* An in-page dialog, not window.confirm, which would take the browser out of fullscreen */}
      {showSubmitConfirm && (
        <Modal
          title={t('submit_dialog.title')}
          size="small"
          prompt
          className="mock-exam__dialog"
          describedBy="exam-submit-confirm-body"
          onClose={handleCancelSubmit}
        >
          <div id="exam-submit-confirm-body">
            <p class="color-secondary fs-s mb-2">
              {t('submit_dialog.answered', { answered: answeredCount, total: questions.length })}
              {markedCount > 0 ? ` ${t('submit_dialog.marked', { count: markedCount })}` : ''}
            </p>
            {unanswered > 0 && (
              <p class="fs-s mb-3 mock-exam__warning">{t('submit_dialog.unanswered', { count: unanswered })}</p>
            )}
            <p class="color-secondary fs-s mb-4">{t('submit_dialog.final')}</p>
          </div>
          <div class="mock-exam__dialog-actions">
            <button class="crayons-btn crayons-btn--secondary" onClick={handleCancelSubmit} disabled={submitting}>
              {t('submit_dialog.cancel')}
            </button>
            <button class="crayons-btn" onClick={handleConfirmSubmit} disabled={submitting}>
              {submitting ? t('submit_dialog.submitting') : t('submit')}
            </button>
          </div>
        </Modal>
      )}

      {/* Timed sections: moving on early */}
      {showSectionConfirm && (
        <Modal
          title={t('section_dialog.title')}
          size="small"
          prompt
          className="mock-exam__dialog"
          describedBy="exam-section-confirm-body"
          onClose={handleCancelSubmit}
        >
          <p id="exam-section-confirm-body" class="color-secondary fs-s mb-4">
            {t('section_dialog.body', { answered: sectionAnswered, total: sectionQuestions.length, section: currentSectionName })}
          </p>
          <div class="mock-exam__dialog-actions">
            <button class="crayons-btn crayons-btn--secondary" onClick={handleCancelSubmit}>
              {t('section_dialog.stay')}
            </button>
            <button class="crayons-btn" onClick={goToNextSection}>
              {t('next_section')}
            </button>
          </div>
        </Modal>
      )}

      {/* The browser blocked fullscreen on opening: a button press is allowed to ask again */}
      {showFullscreenPrompt && !isFullscreen && canFullscreen && (
        <Modal
          title={t('fullscreen_prompt.title')}
          size="small"
          prompt
          centered
          className="mock-exam__dialog"
          describedBy="exam-fullscreen-prompt-body"
          onClose={closeFullscreenPrompt}
        >
          <div class="mock-exam__fullscreen-icon"><Icon name="fullscreen" size={48} /></div>
          <p id="exam-fullscreen-prompt-body" class="color-secondary fs-s mb-4">{t('fullscreen_prompt.body')}</p>
          <div class="mock-exam__dialog-actions mock-exam__dialog-actions--centered">
            <button class="crayons-btn crayons-btn--secondary" onClick={closeFullscreenPrompt}>
              {t('fullscreen_prompt.skip')}
            </button>
            <button
              class="crayons-btn"
              onClick={() => {
                document.documentElement.requestFullscreen().catch(() => {});
                setShowFullscreenPrompt(false);
              }}
            >
              {t('fullscreen_prompt.enter')}
            </button>
          </div>
        </Modal>
      )}

      {/* Floating tools */}
      {template.has_calculator && (
        <ExamCalculator
          visible={showCalculator}
          onClose={() => setShowCalculator(false)}
        />
      )}
      {template.has_scratchpad && (
        <ExamScratchpad
          visible={showScratchpad}
          onClose={() => setShowScratchpad(false)}
          attemptId={attemptId}
        />
      )}
    </div>
  );
}
