/* From Tokens to Torque | Quarto / BabelQuarto
 * Usage: <div class="torque-demo" data-demo="/contents/files/examples/from-tokens-to-torque/distribution-shift.html"></div>
 * The demo reads ?lang=ko|en, uses prefers-color-scheme and wraps its UI in <main>.
 */
(() => {
  'use strict';

  function start() {
    const boxes = document.querySelectorAll('.torque-demo[data-demo]');
    if (!boxes.length) return;

    const root = document.documentElement;
    const body = document.body;
    const system = window.matchMedia('(prefers-color-scheme: dark)');
    const list = [];

    function language() {
      const tag = root.lang || (location.pathname.startsWith('/ko/') ? 'ko' : 'en');
      return /^ko(?:-|$)/i.test(tag) ? 'ko' : 'en';
    }

    function scheme() {
      if (body.classList.contains('quarto-dark')) return 'dark';
      if (body.classList.contains('quarto-light')) return 'light';
      return system.matches ? 'dark' : 'light';
    }

    function mount(box) {
      if (box.dataset.torqueReady || !box.dataset.demo.trim()) return;
      let url;
      try {
        url = new URL(box.dataset.demo, document.baseURI);
      } catch {
        return;
      }
      if (!['https:', 'http:'].includes(url.protocol)) return;
      box.dataset.torqueReady = '1';

      const frame = document.createElement('iframe');
      const link = document.createElement('a');
      frame.loading = 'lazy';
      frame.height = '800';
      frame.style.cssText = 'display:block;width:100%;border:0;border-radius:12px';
      link.target = '_blank';
      link.rel = 'noopener noreferrer';
      link.style.cssText = 'display:inline-block;margin:.4rem 0 1rem;font-size:.9em';
      let observer;

      function setLanguage() {
        const lang = language();
        url.searchParams.set('lang', lang);
        const ko = lang === 'ko';
        frame.title = box.dataset.title || (ko ? '인터랙티브 데모' : 'Interactive demo');
        link.textContent = ko ? '데모를 새 탭에서 열기 ↗' : 'Open demo in a new tab ↗';
        link.href = url.href;
        if (frame.src !== url.href) frame.src = url.href;
      }

      // A theme switch must not navigate the iframe or reset the student's inputs.
      function setTheme() {
        const mode = scheme();
        frame.style.colorScheme = mode;
        const doc = frame.contentDocument;
        if (!doc?.querySelector('main')) return;
        const page = getComputedStyle(body);
        const css = doc.documentElement.style;
        css.colorScheme = mode;
        css.setProperty('--ink', page.color);
        const bg = page.getPropertyValue('--bs-body-bg').trim() || page.backgroundColor;
        if (bg && bg !== 'rgba(0, 0, 0, 0)' && bg !== 'transparent') {
          css.setProperty('--paper', bg);
          css.setProperty('--bg', bg);
        }
        doc.body.style.fontFamily = page.fontFamily;
      }

      frame.addEventListener('load', () => {
        observer?.disconnect();
        // Cross-origin content has no readable contentDocument. Keep native scrolling.
        const main = frame.contentDocument?.querySelector('main');
        if (!main) return;
        setTheme();
        const fit = () => {
          const height = Math.ceil(main.getBoundingClientRect().height);
          if (height > 0) frame.height = String(height + 2);
        };
        fit();
        if (window.ResizeObserver) {
          observer = new ResizeObserver(fit);
          observer.observe(main);
        }
      });

      frame.style.colorScheme = scheme();
      setLanguage();
      box.replaceChildren(frame, link);
      list.push({setLanguage, setTheme});
    }

    boxes.forEach(mount);
    if (!list.length) return;
    const syncTheme = () => list.forEach(item => item.setTheme());
    const syncLanguage = () => list.forEach(item => item.setLanguage());
    new MutationObserver(syncLanguage).observe(root, {attributeFilter:['lang']});
    new MutationObserver(syncTheme).observe(body, {attributeFilter:['class']});
    system.addEventListener?.('change', syncTheme);
    window.addEventListener('load', syncTheme);
    // Quarto can activate a different Bootstrap stylesheet after the class change.
    document.querySelectorAll('link.quarto-color-scheme').forEach(el => {
      el.addEventListener('load', syncTheme);
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start, {once:true});
  } else {
    start();
  }
})();
