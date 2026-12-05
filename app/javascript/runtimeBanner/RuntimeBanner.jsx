import { h } from 'preact';
import { ButtonNew as Button } from '@crayons';
import { currentOS, currentContext } from '@utilities/runtime';
import CloseIcon from '@images/x.svg';

const BANNER_DISMISS_KEY = 'runtimeBannerDismissed';
// The CareerPolitics Android app (there's no iOS app, so the banner is Android-only)
const ANDROID_PACKAGE = 'com.murari.careerpolitics';
const GOOGLE_PLAY_URL = `https://play.google.com/store/apps/details?id=${ANDROID_PACKAGE}`;

function dismissBanner() {
  localStorage.setItem(BANNER_DISMISS_KEY, true);
  removeFromDOM();
}

function removeFromDOM() {
  const container = document.getElementById('runtime-banner-container');
  container?.remove();
}

/**
 * Opens [path] (path and query on this site, no #fragment) in the app: an https intent for the app's App Link filter, with
 * the package named, so it opens in the app even where Android hasn't verified the App Links. Without the app,
 * Android goes to the Play Store page.
 *
 * @param {string} path e.g. "/jobs/ssc-cgl-2026?tab=dates"
 * @returns {string} an intent:// URL
 */
export function androidAppIntent(path) {
  const target = path.startsWith('/') ? path : `/${path}`;
  return (
    `intent://${window.location.host}${target}#Intent;` +
    'scheme=https;' +
    'action=android.intent.action.VIEW;' +
    'category=android.intent.category.BROWSABLE;' +
    `package=${ANDROID_PACKAGE};` +
    `S.browser_fallback_url=${encodeURIComponent(GOOGLE_PLAY_URL)};end`
  );
}

function siteMeta(property) {
  return document.querySelector(`meta[property='${property}']`)?.content;
}

// `/r/mobile?deep_link=/path`: the app didn't open by itself; "Try again" and "Install the app" (Android only)
function handleDeepLinkFallback() {
  const installNowButton = document.getElementById('link-to-mobile-install');
  const retryButton = document.getElementById('link-to-mobile-install-retry');
  if (!installNowButton || !retryButton || currentOS() !== 'Android') {
    return;
  }

  const targetPath = new URLSearchParams(window.location.search).get('deep_link') || '/';
  const targetIntent = androidAppIntent(targetPath.startsWith('/') ? targetPath : '/');
  retryButton.href = targetIntent;
  installNowButton.href = GOOGLE_PLAY_URL;
  window.location.href = targetIntent;
}

/**
 * A banner in Android browsers that opens the current page in the CareerPolitics app (or its Play Store page). If
 * the banner is dismissed it will keep track of this in localStorage so it won't be rendered again. Never shown
 * inside the app itself (its runtime is ForemWebView, not Browser).
 */
export const RuntimeBanner = () => {
  if (localStorage.getItem(BANNER_DISMISS_KEY) || currentContext() !== 'Browser-Android') {
    removeFromDOM();
    return;
  }

  // If we land on `/r/mobile` the App Link didn't open the app and we rely on the fallback (try again / install).
  // We should never render the banner in this fallback path.
  if (window.location.pathname === '/r/mobile') {
    removeFromDOM();
    handleDeepLinkFallback();
    return;
  }

  if (navigator.userAgent.match(/Gecko\/.+Firefox\/.+$/)) {
    // This is the Firefox browser on Android and we can't display the banner
    // here because of a bug. Read more: https://github.com/mozilla-mobile/fenix/issues/23397
    return;
  }

  const name = siteMeta('forem:name') || 'CareerPolitics';
  const logo = siteMeta('forem:logo');
  // No #fragment: it would run into the intent's own "#Intent;" part
  const targetURL = androidAppIntent(`${window.location.pathname}${window.location.search}`);

  return (
    <div class="runtime-banner">
      <a href={targetURL} class="flex items-center flex-1" rel="noopener noreferrer">
        {logo && <img src={logo} alt="" width="32" height="32" class="radius-default" />}
        <div class="flex flex-col pl-3">
          <span>{name}</span>
          <span>Open in the {name} app</span>
        </div>
      </a>
      <Button
        onClick={dismissBanner}
        class="runtime-banner__dismiss color-base-inverted"
        icon={CloseIcon}
        tooltip="Dismiss banner"
      />
    </div>
  );
};
