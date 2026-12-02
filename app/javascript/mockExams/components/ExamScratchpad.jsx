import { h } from 'preact';
import { useState, useEffect, useRef, useCallback } from 'preact/hooks';
import { Icon } from './Icon';
import { startPosition } from './ExamCalculator';
import { locale } from '@utilities/locale';

const t = (key) => locale(`views.mock_exams.js.scratchpad.${key}`);

const STORAGE_KEY_PREFIX = 'mock_exam_scratchpad_';

export function ExamScratchpad({ visible, onClose, attemptId }) {
  const [text, setText] = useState('');
  const [position, setPosition] = useState(() => startPosition(320, 340));
  const [size, setSize] = useState({ w: 360, h: 300 });
  const dragging = useRef(false);
  const resizing = useRef(false);
  const dragOffset = useRef({ x: 0, y: 0 });
  const textareaRef = useRef(null);

  // Load from localStorage
  useEffect(() => {
    try {
      const stored = localStorage.getItem(`${STORAGE_KEY_PREFIX}${attemptId}`);
      if (stored) setText(stored);
    } catch {
      // ignore
    }
  }, [attemptId]);

  // Save to localStorage on change
  const handleChange = useCallback(
    (e) => {
      const value = e.target.value;
      setText(value);
      try {
        localStorage.setItem(`${STORAGE_KEY_PREFIX}${attemptId}`, value);
      } catch {
        // quota exceeded
      }
    },
    [attemptId],
  );

  // Dragging
  const handleHeaderMouseDown = useCallback((e) => {
    dragging.current = true;
    dragOffset.current = {
      x: e.clientX - position.x,
      y: e.clientY - position.y,
    };
    e.preventDefault();
  }, [position]);

  // Resizing
  const handleResizeMouseDown = useCallback((e) => {
    resizing.current = true;
    dragOffset.current = {
      x: e.clientX,
      y: e.clientY,
      w: size.w,
      h: size.h,
    };
    e.preventDefault();
    e.stopPropagation();
  }, [size]);

  useEffect(() => {
    const handleMouseMove = (e) => {
      if (dragging.current) {
        setPosition({
          x: e.clientX - dragOffset.current.x,
          y: e.clientY - dragOffset.current.y,
        });
      } else if (resizing.current) {
        setSize({
          w: Math.max(240, dragOffset.current.w + (e.clientX - dragOffset.current.x)),
          h: Math.max(200, dragOffset.current.h + (e.clientY - dragOffset.current.y)),
        });
      }
    };
    const handleMouseUp = () => {
      dragging.current = false;
      resizing.current = false;
    };

    window.addEventListener('pointermove', handleMouseMove);
    window.addEventListener('pointerup', handleMouseUp);
    return () => {
      window.removeEventListener('pointermove', handleMouseMove);
      window.removeEventListener('pointerup', handleMouseUp);
    };
  }, []);

  // Focus textarea when opened
  useEffect(() => {
    if (visible && textareaRef.current) {
      textareaRef.current.focus();
    }
  }, [visible]);

  if (!visible) return null;

  return (
    <div
      class="mock-tool mock-scratchpad"
      style={{ left: `${position.x}px`, top: `${position.y}px`, width: `${size.w}px`, height: `${size.h}px` }}
    >
      {/* Title bar */}
      <div class="flex items-center justify-between p-2 mock-tool__bar" onPointerDown={handleHeaderMouseDown}>
        <span class="fw-bold fs-s">{t('title')}</span>
        <div class="flex items-center gap-2">
          <button
            type="button"
            class="mock-tool__text-button"
            onClick={() => { setText(''); try { localStorage.removeItem(`${STORAGE_KEY_PREFIX}${attemptId}`); } catch {} }}
          >
            {t('clear')}
          </button>
          <button type="button" class="mock-tool__close" onClick={onClose} aria-label={t('close')}>
            <Icon name="close" />
          </button>
        </div>
      </div>

      <textarea
        ref={textareaRef}
        class="mock-scratchpad__text"
        value={text}
        onInput={handleChange}
        placeholder={t('placeholder')}
        aria-label={t('title')}
      />

      <div class="mock-scratchpad__resize" onPointerDown={handleResizeMouseDown} aria-hidden="true">
        ⟋
      </div>
    </div>
  );
}
