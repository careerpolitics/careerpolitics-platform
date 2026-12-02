// The page's translations (I18nHelper#i18n_translations_for_javascript) with the mock test strings a spec needs
// (config/locales/views/mock_exams/js_*.en.yml); any other string renders as "missing".
export function setMockExamTranslations(js) {
  document.getElementById('i18n-translations')?.remove();
  const element = document.createElement('div');
  element.id = 'i18n-translations';
  element.dataset.locale = 'en';
  element.dataset.translations = JSON.stringify({ en: { views: { mock_exams: { js } } } });
  document.body.appendChild(element);
}
