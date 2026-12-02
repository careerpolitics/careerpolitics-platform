var DARK_COLOR_SCHEME_QUERY = '(prefers-color-scheme: dark)';

function prefersDarkColorScheme() {
  return Boolean(
    window.matchMedia && window.matchMedia(DARK_COLOR_SCHEME_QUERY).matches,
  );
}

function darkColorModeEnabled(bodyClass) {
  if (!bodyClass) {
    return false;
  }

  if (bodyClass.includes('system-theme')) {
    return prefersDarkColorScheme();
  }

  return bodyClass.includes('dark-theme');
}

// The user's setting rather than its result: 'system' must stay 'system' (the result changes with the device).
function colorModePreference(bodyClass) {
  if (!bodyClass) {
    return 'light';
  }

  if (bodyClass.includes('system-theme')) {
    return 'system';
  }

  return bodyClass.includes('dark-theme') ? 'dark' : 'light';
}

function applyColorMode(bodyClass) {
  var isDark = darkColorModeEnabled(bodyClass);
  var styleSource = document.getElementById(
    isDark ? 'dark-mode-style' : 'light-mode-style',
  );
  var styleTarget = document.getElementById('body-styles');

  // ten-x-hacker-theme is the marker the iOS app uses for its dark shell.
  document.body.classList.toggle('dark-theme', isDark);
  document.body.classList.toggle('ten-x-hacker-theme', isDark);

  if (styleSource && styleTarget) {
    styleTarget.innerHTML = '<style>' + styleSource.innerHTML + '</style>';
  }

  if (window.ReactNativeWebView) {
    window.ReactNativeWebView.postMessage(
      JSON.stringify({
        action: 'update_color_mode',
        value: isDark ? 'dark' : 'light',
        // Native apps follow the setting itself, so their own UI matches before the next page loads
        preference: colorModePreference(bodyClass),
      }),
    );
  }

  return isDark;
}

// Signed-out visitors have no theme setting: follow the device, like the "system" setting.
function applySignedOutColorMode() {
  document.body.classList.add('system-theme');
  return applyColorMode(document.body.className);
}

function watchColorModeChanges() {
  if (!window.matchMedia || window.colorModeWatcherStarted) {
    return;
  }

  var query = window.matchMedia(DARK_COLOR_SCHEME_QUERY);
  var handler = function reapplyColorMode() {
    applyColorMode(document.body.className);
  };

  if (query.addEventListener) {
    query.addEventListener('change', handler);
  } else if (query.addListener) {
    query.addListener(handler);
  }

  window.colorModeWatcherStarted = true;
}

if (typeof globalThis !== 'undefined') {
  globalThis.darkColorModeEnabled = darkColorModeEnabled; // eslint-disable-line no-undef
  globalThis.colorModePreference = colorModePreference; // eslint-disable-line no-undef
  globalThis.applyColorMode = applyColorMode; // eslint-disable-line no-undef
  globalThis.applySignedOutColorMode = applySignedOutColorMode; // eslint-disable-line no-undef
  globalThis.watchColorModeChanges = watchColorModeChanges; // eslint-disable-line no-undef
}
