/**
 * A mock-exam question's display text for the requested language.
 *
 * Hindi comes only from the stored translations (text_hi / explanation_hi / option.text_hi, filled by
 * MockExams::TranslatePoolWorker). Where a field has no translation the English text is shown and
 * `usedFallback` is set, so the UI can say so. Nothing is fetched from the browser.
 *
 * @param {object} question Mock exam question (snake_case API shape).
 * @param {string} language 'en' or 'hi'.
 * @param {boolean} includeExplanation Whether the explanation is shown (review mode).
 * @returns {{ questionText: string, options: Array, explanation: string, status: 'ready', usedFallback: boolean }}
 */
export function useQuestionTranslation(question, language, includeExplanation) {
  const wantsHindi = language === 'hi';
  const options = question.options || [];

  const missingHindi =
    wantsHindi &&
    ((Boolean(question.question_text) && !question.text_hi) ||
      options.some((opt) => Boolean(opt.text) && !opt.text_hi) ||
      (includeExplanation && Boolean(question.explanation) && !question.explanation_hi));

  return {
    questionText: wantsHindi && question.text_hi ? question.text_hi : question.question_text,
    options: options.map((opt) => ({
      ...opt,
      displayText: wantsHindi && opt.text_hi ? opt.text_hi : opt.text,
    })),
    explanation: wantsHindi && question.explanation_hi ? question.explanation_hi : question.explanation,
    status: 'ready',
    usedFallback: missingHindi,
  };
}
