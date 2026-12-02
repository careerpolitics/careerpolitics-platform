import { h } from 'preact';
import { KatexText, KatexHtml, hasMath } from './KatexRenderer';
import { useQuestionTranslation } from '../useQuestionTranslation';
import { locale } from '@utilities/locale';

const t = (key, params) => locale(`views.mock_exams.js.question.${key}`, params);

export function QuestionDisplay({
                                  question,
                                  selectedOption,
                                  onSelectOption,
                                  isReview,
                                  language,
                                  questionNumber,
                                  totalQuestions,
                                }) {
  const q = question;
  const wantsHindi = language === 'hi';
  // Hindi from the stored translations; English where there is none (usedFallback: a notice is shown).
  const {
    questionText,
    options,
    explanation,
    usedFallback,
  } = useQuestionTranslation(q, language, isReview);

  // Raw HTML is only safe for the English source; translated text comes back as
  // plain strings, so render it through KatexText instead.
  const showQuestionHtml = !wantsHindi && q.question_html && !hasMath(q.question_text);
  const showExplanationHtml = !wantsHindi && q.explanation_html && !hasMath(explanation);

  return (
    <div class="crayons-card p-6">
      {/* Question header */}
      <div class="flex items-center justify-between mb-3">
        <div class="flex items-center gap-2">
          <span class="fw-bold mock-question__number">
            {t('number', { number: questionNumber || q.position })}
          </span>
          <span class="crayons-tag crayons-tag--monochrome fs-xs">
            {q.section_name}
          </span>
        </div>
        {totalQuestions > 0 && (
          <span class="fs-xs color-secondary mock-question__position">
            {t('position', { number: questionNumber || q.position, total: totalQuestions })}
          </span>
        )}
      </div>

      {/* Question text */}
      <div class="mb-4 fs-l mock-question__text">
        {showQuestionHtml ? (
          <div dangerouslySetInnerHTML={{ __html: q.question_html }} />
        ) : (
          <KatexText text={questionText} />
        )}
      </div>

      {/* No stored Hindi for (part of) this question: the English is shown instead */}
      {usedFallback && (
        <p class="fs-xs color-secondary mb-3" role="status">
          {t('hindi_fallback')}
        </p>
      )}

      {/* Question SVG (visual reasoning) */}
      {q.question_svg && (
        <div
          class="mb-4 flex justify-center mock-question__figure"
          dangerouslySetInnerHTML={{ __html: q.question_svg }}
        />
      )}

      {/* Options */}
      <div class="flex flex-col gap-2">
        {(options || []).map((opt) => {
          const optText = opt.displayText;
          const isSelected = selectedOption === opt.key;
          const isCorrect = isReview && opt.key === q.correct_option_key;
          const isWrong = isReview && isSelected && !isCorrect;

          let state = isSelected ? ' mock-option--picked' : '';
          if (isCorrect) state += ' mock-option--correct';
          else if (isWrong) state += ' mock-option--wrong';
          else if (isSelected && !isReview) state += ' mock-option--selected';

          return (
            <button
              key={opt.key}
              type="button"
              class={`p-3 radius-default flex items-start gap-3 text-left mock-option${state}`}
              aria-pressed={isReview ? undefined : isSelected}
              onClick={() => !isReview && onSelectOption(opt.key)}
              disabled={isReview}
            >
              <span class="fw-bold flex-shrink-0 mock-option__key">{opt.key}</span>
              <div class="mock-option__body">
                {opt.svg ? (
                  <div class="flex items-center gap-3">
                    <div
                      class="mock-option__figure"
                      dangerouslySetInnerHTML={{ __html: opt.svg }}
                    />
                    {optText && <KatexText text={optText} />}
                  </div>
                ) : hasMath(optText) ? (
                  <KatexText text={optText} />
                ) : (
                  <span>{optText}</span>
                )}
              </div>
              {isReview && isCorrect && (
                <span class="mock-option__mark mock-option__mark--correct" role="img" aria-label={t('correct')}>✓</span>
              )}
              {isReview && isWrong && (
                <span class="mock-option__mark mock-option__mark--wrong" role="img" aria-label={t('wrong')}>✗</span>
              )}
            </button>
          );
        })}
      </div>

      {/* Explanation (review mode) */}
      {isReview && explanation && (
        <div
          class="mt-4 p-4 radius-default mock-question__note"
        >
          <h4 class="fw-bold mb-2">{t('explanation')}</h4>
          {showExplanationHtml ? (
            <div dangerouslySetInnerHTML={{ __html: q.explanation_html }} />
          ) : (
            <KatexText text={explanation} />
          )}
        </div>
      )}

      {/* Solution steps (review mode, maths) */}
      {isReview && q.solution_steps && (
        <div
          class="mt-3 p-4 radius-default mock-question__note"
        >
          <h4 class="fw-bold mb-2">{t('solution_steps')}</h4>
          {q.solution_steps_html && !hasMath(q.solution_steps) ? (
            <div dangerouslySetInnerHTML={{ __html: q.solution_steps_html }} />
          ) : (
            <KatexText text={q.solution_steps} />
          )}
        </div>
      )}
    </div>
  );
}
