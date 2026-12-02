import { h } from 'preact';
import { useState, useEffect, useRef, useCallback } from 'preact/hooks';
import { Icon } from './Icon';
import { locale } from '@utilities/locale';

const t = (key) => locale(`views.mock_exams.js.calculator.${key}`);

export function ExamCalculator({ visible, onClose }) {
  const [display, setDisplay] = useState('0');
  const [memory, setMemory] = useState(0);
  const [waitingForOperand, setWaitingForOperand] = useState(false);
  const [pendingOperator, setPendingOperator] = useState(null);
  const [storedValue, setStoredValue] = useState(null);
  // Starts below the app's top bar (inside the Android app) and inside the screen
  const [position, setPosition] = useState(() => startPosition(260));
  const dragging = useRef(false);
  const dragOffset = useRef({ x: 0, y: 0 });

  // Dragging
  const handleHeaderMouseDown = useCallback((e) => {
    dragging.current = true;
    dragOffset.current = {
      x: e.clientX - position.x,
      y: e.clientY - position.y,
    };
    e.preventDefault();
  }, [position]);

  useEffect(() => {
    const handleMouseMove = (e) => {
      if (dragging.current) {
        setPosition({
          x: e.clientX - dragOffset.current.x,
          y: e.clientY - dragOffset.current.y,
        });
      }
    };
    const handleMouseUp = () => { dragging.current = false; };

    window.addEventListener('pointermove', handleMouseMove);
    window.addEventListener('pointerup', handleMouseUp);
    return () => {
      window.removeEventListener('pointermove', handleMouseMove);
      window.removeEventListener('pointerup', handleMouseUp);
    };
  }, []);

  const inputDigit = (digit) => {
    if (waitingForOperand) {
      setDisplay(String(digit));
      setWaitingForOperand(false);
    } else {
      setDisplay(display === '0' ? String(digit) : display + digit);
    }
  };

  const inputDecimal = () => {
    if (waitingForOperand) {
      setDisplay('0.');
      setWaitingForOperand(false);
      return;
    }
    if (!display.includes('.')) {
      setDisplay(display + '.');
    }
  };

  const clearAll = () => {
    setDisplay('0');
    setStoredValue(null);
    setPendingOperator(null);
    setWaitingForOperand(false);
  };

  const toggleSign = () => {
    const value = parseFloat(display);
    setDisplay(String(-value));
  };

  const inputPercent = () => {
    const value = parseFloat(display);
    setDisplay(String(value / 100));
  };

  const performOperation = (nextOperator) => {
    const inputValue = parseFloat(display);

    if (storedValue === null) {
      setStoredValue(inputValue);
    } else if (pendingOperator) {
      const result = calculate(storedValue, inputValue, pendingOperator);
      setStoredValue(result);
      setDisplay(String(result));
    }

    setWaitingForOperand(true);
    setPendingOperator(nextOperator);
  };

  const calculate = (a, b, op) => {
    switch (op) {
      case '+': return a + b;
      case '-': return a - b;
      case '×': return a * b;
      case '÷': return b !== 0 ? a / b : 0;
      default: return b;
    }
  };

  const handleEquals = () => {
    if (storedValue === null || pendingOperator === null) return;
    const inputValue = parseFloat(display);
    const result = calculate(storedValue, inputValue, pendingOperator);
    setDisplay(String(result));
    setStoredValue(null);
    setPendingOperator(null);
    setWaitingForOperand(true);
  };

  const handleSqrt = () => {
    const value = parseFloat(display);
    setDisplay(String(Math.sqrt(Math.abs(value))));
    setWaitingForOperand(true);
  };

  const handlePower = () => {
    const value = parseFloat(display);
    setDisplay(String(value * value));
    setWaitingForOperand(true);
  };

  const memoryStore = () => setMemory(parseFloat(display));
  const memoryRecall = () => { setDisplay(String(memory)); setWaitingForOperand(true); };
  const memoryClear = () => setMemory(0);
  const memoryAdd = () => setMemory(memory + parseFloat(display));

  if (!visible) return null;

  return (
    <div class="mock-tool mock-calc" style={{ left: `${position.x}px`, top: `${position.y}px` }}>
      {/* Title bar */}
      <div class="flex items-center justify-between p-2 mock-tool__bar" onPointerDown={handleHeaderMouseDown}>
        <span class="fw-bold fs-s">{t('title')}</span>
        <button type="button" class="mock-tool__close" onClick={onClose} aria-label={t('close')}>
          <Icon name="close" />
        </button>
      </div>

      <div class="p-3">
        {/* Display */}
        <div class="p-3 mb-3 text-right fw-bold fs-xl radius-default mock-calc__display" aria-live="polite">
          {display}
        </div>

        {/* Memory row */}
        <div class="mock-calc__keys mb-2">
          <button class="mock-calc__key" aria-label={t('memory_clear')} onClick={memoryClear}>MC</button>
          <button class="mock-calc__key" aria-label={t('memory_recall')} onClick={memoryRecall}>MR</button>
          <button class="mock-calc__key" aria-label={t('memory_store')} onClick={memoryStore}>MS</button>
          <button class="mock-calc__key" aria-label={t('memory_add')} onClick={memoryAdd}>M+</button>
        </div>

        {/* Function row */}
        <div class="mock-calc__keys mb-2">
          <button class="mock-calc__key" aria-label={t('clear_all')} onClick={clearAll}>AC</button>
          <button class="mock-calc__key" aria-label={t('sign')} onClick={toggleSign}>±</button>
          <button class="mock-calc__key" aria-label={t('square_root')} onClick={handleSqrt}>√</button>
          <button class="mock-calc__key" aria-label={t('square')} onClick={handlePower}>x²</button>
        </div>

        {/* Number pad + operators */}
        <div class="mock-calc__keys">
          {[7,8,9].map(d => <button key={d} class="mock-calc__key" onClick={() => inputDigit(d)}>{d}</button>)}
          <button class="mock-calc__key mock-calc__key--op" onClick={() => performOperation('÷')}>÷</button>

          {[4,5,6].map(d => <button key={d} class="mock-calc__key" onClick={() => inputDigit(d)}>{d}</button>)}
          <button class="mock-calc__key mock-calc__key--op" onClick={() => performOperation('×')}>×</button>

          {[1,2,3].map(d => <button key={d} class="mock-calc__key" onClick={() => inputDigit(d)}>{d}</button>)}
          <button class="mock-calc__key mock-calc__key--op" onClick={() => performOperation('-')}>−</button>

          <button class="mock-calc__key" onClick={() => inputDigit(0)}>0</button>
          <button class="mock-calc__key" onClick={inputDecimal}>.</button>
          <button class="mock-calc__key" onClick={inputPercent}>%</button>
          <button class="mock-calc__key mock-calc__key--op" onClick={() => performOperation('+')}>+</button>
        </div>

        {/* Equals */}
        <button class="mt-2 mock-calc__key mock-calc__key--op mock-calc__equals" onClick={handleEquals}>
          =
        </button>
      </div>
    </div>
  );
}

// Top-left start for a floating tool [width] px wide: inside the screen, below the Android app's top bar
export function startPosition(width, preferredX = 20) {
  const top = typeof document !== 'undefined'
    ? parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--cp-app-top-visible')) || 0
    : 0;
  const maxX = typeof window !== 'undefined' ? Math.max(0, window.innerWidth - width - 8) : preferredX;
  return { x: Math.min(preferredX, maxX), y: top + 60 };
}
