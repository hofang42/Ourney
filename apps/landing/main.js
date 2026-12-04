(() => {
  const root = document.documentElement;
  root.classList.add('js');
  const $ = (id) => document.getElementById(id);
  const reduceMotionMql = matchMedia('(prefers-reduced-motion: reduce)');
  const isReducedMotion = () => reduceMotionMql.matches;
  const darkMql = matchMedia('(prefers-color-scheme: dark)');

  const COPY = {
    vi: {
      credits_lang_aria: 'VI / EN: Chuyển ngôn ngữ',
      doc_credits_title: 'ourney · nguồn ảnh và giấy phép',
      doc_credits_desc: 'Nguồn ảnh, tác giả và giấy phép của các ảnh trên trang chủ Ourney, kể cả ảnh trong màn hình app.',
      doc_credits_link: 'nguồn ảnh',
      skip: 'Bỏ qua tới nội dung chính',
      nav_lang_aria: 'VI / EN: Chuyển sang tiếng Anh',
      nav_theme_aria: 'Đổi giao diện sáng hoặc tối',
      footer_tagline: 'Góp tấm hình, giữ nhịp mình',
      footer_subline: 'Một mình thong thả, có hội rôm rả',
      nf_title: 'ourney · 404 · lạc đường một nhịp',
      nf_brand_aria: 'Ourney, về trang chủ',
      nf_eyebrow: '404 · không tìm thấy trang',
      nf_h1: 'lạc đường một nhịp',
      nf_lede: 'Trang bạn mở không tồn tại hoặc đã đổi địa chỉ. Quay về trang chủ Ourney nhé.',
      nf_cta: 'về trang chủ ourney',
      footer_legal_aria: 'Pháp lý và hỗ trợ',
      footer_privacy_policy: 'chính sách riêng tư',
      footer_terms: 'điều khoản',
      footer_support: 'hỗ trợ',
      doc_home: 'về trang chủ',
      doc_privacy_title: 'ourney · chính sách riêng tư',
      doc_privacy_desc: 'Ourney lưu dữ liệu gì, ai xem được và cách xóa tài khoản cùng dữ liệu của bạn.',
      doc_terms_title: 'ourney · điều khoản sử dụng',
      doc_terms_desc: 'Điều khoản sử dụng Ourney: nội dung không được đăng, quyền với nội dung của bạn, báo cáo và chặn.',
      doc_support_title: 'ourney · hỗ trợ',
      doc_support_desc: 'Liên hệ Ourney qua support@ourney.tech. Báo cáo nội dung được xem xét trong vòng 24 giờ.'
    },
    en: {
      credits_lang_aria: 'VI / EN: Change language',
      doc_credits_title: 'ourney · photo credits',
      doc_credits_desc: 'Authors, sources and licences for the photos on the Ourney home page, including its app screens.',
      doc_credits_link: 'photo credits',
      skip: 'Skip to main content',
      nav_lang_aria: 'VI / EN: Switch to Vietnamese',
      nav_theme_aria: 'Toggle light or dark theme',
      footer_tagline: 'One photo at a time, at your own pace',
      footer_subline: 'Easy on your own, louder with friends.',
      nf_title: 'ourney · 404 · off the trail for a beat',
      nf_brand_aria: 'Ourney, back to home',
      nf_eyebrow: '404 · page not found',
      nf_h1: 'off the trail for a beat',
      nf_lede: 'The page you opened doesn’t exist or has moved. Head back to the Ourney homepage.',
      nf_cta: 'back to ourney home',
      footer_legal_aria: 'Legal and support',
      footer_privacy_policy: 'privacy policy',
      footer_terms: 'terms',
      footer_support: 'support',
      doc_home: 'back to home',
      doc_privacy_title: 'ourney · privacy policy',
      doc_privacy_desc: 'What Ourney stores, who can see it, and how to delete your account and data.',
      doc_terms_title: 'ourney · terms of use',
      doc_terms_desc: 'Ourney terms of use: what you may not post, your rights to your content, reporting and blocking.',
      doc_support_title: 'ourney · support',
      doc_support_desc: 'Contact Ourney at support@ourney.tech. Content reports are reviewed within 24 hours.'
    }
  };
  let curLang = 'vi';
  try {
    const q = new URLSearchParams(location.search).get('lang');
    const saved = localStorage.getItem('ourney-lang');
    if (q === 'en' || q === 'vi') curLang = q;
    else if (saved === 'en' || saved === 'vi') curLang = saved;
  } catch (e) {}

  const docPage = document.body ? document.body.dataset.doc || '' : '';
  const isSubPage = Boolean(document.querySelector('.notfound-stage')) || Boolean(docPage);
  let curTab = 0;
  let curHeroCycle = 0;

  /* --- 3. Theme Resolution & <picture> Source Media Sync --- */
  const isDark = () => root.dataset.theme ? root.dataset.theme === 'dark' : darkMql.matches;
  const syncThemePictures = () => {
    const dark = isDark();
    const mediaVal = root.dataset.theme ? (dark ? 'all' : 'not all') : '(prefers-color-scheme: dark)';
    document.querySelectorAll('source.src-dark').forEach((s) => { s.media = mediaVal; });
    const metaL = $('meta-theme-light'), metaD = $('meta-theme-dark');
    if (metaL && metaD) {
      if (root.dataset.theme) {
        const hex = dark ? '#1B1916' : '#FFF8EE';
        metaL.content = hex;
        metaD.content = hex;
      } else {
        metaL.content = '#FFF8EE';
        metaD.content = '#1B1916';
      }
    }
  };
  syncThemePictures();

  const themeToggle = $('theme-toggle');
  if (themeToggle) {
    themeToggle.addEventListener('click', () => {
      const next = isDark() ? 'light' : 'dark';
      root.dataset.theme = next;
      try { localStorage.setItem('ourney-theme', next); } catch (e) {}
      syncThemePictures();
    });
  }
  darkMql.addEventListener('change', syncThemePictures);

  // Preserve the shared document navigation and focus visibility behavior.
  const nav = document.querySelector('.nav');
  let navFrame = 0;
  addEventListener('scroll', () => {
    if (!navFrame) navFrame = requestAnimationFrame(() => {
      navFrame = 0;
      if (nav) nav.classList.toggle('scrolled', scrollY > 12);
    });
  }, {passive:true});
  addEventListener('focusin', event => {
    if (!nav || nav.contains(event.target) || !event.target.getBoundingClientRect) return;
    const rect=event.target.getBoundingClientRect(), header=nav.getBoundingClientRect();
    if(rect.top<header.bottom+8 && rect.bottom>0) scrollBy({top:rect.top-header.bottom-12,behavior:'instant'});
  });

  /* --- 12. Bilingual VI / EN Switcher --- */
  const applyLanguage = (lang, persist) => {
    curLang = lang === 'en' ? 'en' : 'vi';
    const dict = COPY[curLang];
    root.lang = curLang;
    root.dataset.lang = curLang;
    const pageTitle = docPage ? dict['doc_' + docPage + '_title'] : (isSubPage && dict.nf_title);
    const pageDesc = docPage ? dict['doc_' + docPage + '_desc'] : (isSubPage && dict.nf_lede);
    document.title = pageTitle || dict.title;
    const metaDesc = document.querySelector('meta[name="description"]');
    if (metaDesc) metaDesc.content = pageDesc || dict.meta_desc;
    document.querySelectorAll('[data-i18n]').forEach((el) => {
      const k = el.dataset.i18n;
      if (dict[k]) el.textContent = dict[k];
    });
    document.querySelectorAll('[data-i18n-placeholder]').forEach((el) => {
      const k = el.dataset.i18nPlaceholder;
      if (dict[k]) el.placeholder = dict[k];
    });
    document.querySelectorAll('[data-i18n-aria]').forEach((el) => {
      const k = el.dataset.i18nAria;
      if (dict[k]) el.setAttribute('aria-label', dict[k]);
    });
    document.querySelectorAll('[data-i18n-alt]').forEach((el) => {
      const k = el.dataset.i18nAlt;
      if (dict[k]) el.alt = dict[k];
    });
    document.querySelectorAll('[data-home-link]').forEach((el) => {
      el.setAttribute('href', curLang === 'en' ? '/?lang=en' : '/');
    });
    document.querySelectorAll('[data-doc-link]').forEach((el) => {
      const base = el.getAttribute('href').split('?')[0];
      el.setAttribute('href', curLang === 'en' ? base + '?lang=en' : base);
    });

    if (persist) {
      try { localStorage.setItem('ourney-lang', curLang); } catch (e) {}
      try {
        const url = new URL(location.href);
        if (curLang === 'en') url.searchParams.set('lang', 'en');
        else url.searchParams.delete('lang');
        history.replaceState(null, '', url);
      } catch (e) {}
    }
  };

  /* Support page: copy the support address (the button stays hidden without JS) */
  document.querySelectorAll('[data-copy-email]').forEach((btn) => {
    const card = btn.closest('.doc-contact');
    const ok = card && card.querySelector('[data-copy-ok]');
    const fail = card && card.querySelector('[data-copy-fail]');
    const email = card && card.querySelector('.doc-email');
    let hideTimer = 0;
    const show = (good) => {
      clearTimeout(hideTimer);
      if (ok) ok.hidden = !good;
      if (fail) fail.hidden = good;
      if (good) hideTimer = setTimeout(() => { if (ok) ok.hidden = true; }, 4000);
    };
    btn.hidden = false;
    btn.addEventListener('click', () => {
      const text = btn.dataset.copyEmail;
      const done = () => show(true);
      const selectFallback = () => {
        try {
          if (email) getSelection().selectAllChildren(email);
        } catch (e) {}
        show(false);
      };
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, selectFallback);
      } else {
        selectFallback();
      }
    });
  });

  const langToggle = $('lang-toggle');
  if (langToggle) {
    langToggle.addEventListener('click', () => {
      applyLanguage(curLang === 'vi' ? 'en' : 'vi', true);
    });
  }

  if (curLang === 'en') applyLanguage('en', false);
})();
