describe('Runtime Banner Deep Linking', () => {
  const androidChrome = {
    onBeforeLoad: (win) => {
      Object.defineProperty(win.navigator, 'userAgent', {
        value:
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      });
      Object.defineProperty(win.navigator, 'platform', { value: 'Linux armv8l' });
    },
  };
  const iPhoneSafari = {
    onBeforeLoad: (win) => {
      Object.defineProperty(win.navigator, 'userAgent', {
        value:
          'Mozilla/5.0 (iPhone; CPU iPhone OS 14_4_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/14.0.3 Mobile/15E148 Safari/604.1',
      });
      Object.defineProperty(win.navigator, 'platform', { value: 'iPhone' });
    },
  };

  beforeEach(() => {
    cy.testSetup();
  });

  it('opens the current page in the CareerPolitics Android app', () => {
    cy.visit('/', androidChrome);
    cy.get('.runtime-banner > a')
      .should('have.attr', 'href')
      .and('contains', 'package=com.murari.careerpolitics')
      .and('contains', 'scheme=https')
      .and('contains', 'id%3Dcom.murari.careerpolitics'); // the Play Store fallback

    cy.visit('/tags', androidChrome).then(() => {
      cy.get('.runtime-banner > a')
        .should('have.attr', 'href')
        .and('match', /^intent:\/\/[^/]+\/tags#Intent;/);
    });
  });

  it('is not shown on iOS (there is no iOS app)', () => {
    cy.visit('/', iPhoneSafari);
    cy.get('.runtime-banner').should('not.exist');
  });

  it('should show a loading spinner and then the fallback page', () => {
    const deepLinkPath = '/custom_path2';
    cy.visit(`/r/mobile?deep_link=${deepLinkPath}`).then(() => {
      // The loading spinner appears with the following text
      cy.get('p').contains('Opening the mobile app...').should('be.visible');
      cy.get('p')
        .contains('Whoops! Did you get stuck trying to open the mobile app?')
        .should('be.visible');
      cy.get('a').contains('Take me back').should('be.visible');
      cy.get('a').contains('Try again').should('be.visible');
      cy.get('a').contains('Install the app').should('be.visible');

      // Also the loading text should not exist anymore
      cy.get('p').contains('Opening the mobile app...').should('not.exist');
    });
  });
});
