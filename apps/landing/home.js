(() => {
  const root = document.documentElement;
  root.classList.add('js');
  try {
    if (!new URLSearchParams(location.search).has('lang') && localStorage.getItem('ourney-lang') === 'en' && root.lang !== 'en') {
      const url=new URL(location.href);url.searchParams.set('lang','en');location.replace(url);return;
    }
  } catch (_) {}

  const $ = (id) => document.getElementById(id);
  const reduceMotionMql = matchMedia('(prefers-reduced-motion: reduce)');
  const isReducedMotion = () => reduceMotionMql.matches;
  const darkMql = matchMedia('(prefers-color-scheme: dark)');

  /* --- 1. Bilingual Copy Dictionary (vi default + en) --- */
  const COPY = {vi: {"nudge_sent":"Đã nhắc Bảo","title":"Ourney · Góp tấm hình, giữ nhịp mình · nhật ký ảnh mỗi ngày","meta_desc":"Nhật ký ảnh cho việc bạn muốn làm đều: học tiếng Anh, chạy bộ, giảm cân, du lịch, đọc sách. Mỗi lần check-in là một tấm hình, lưu riêng hoặc cùng hội bạn.","og_title":"Ourney · Góp tấm hình, giữ nhịp mình","og_image":"https://ourney.tech/assets/og/og-home-v3.png","og_image_alt":"Ourney: Góp tấm hình, giữ nhịp mình. Nhật ký ảnh mỗi ngày trên Android (bản thử nghiệm), iOS sắp có","og_url":"https://ourney.tech/","og_locale":"vi_VN","og_locale_alt":"en_US","nav_cta":"Tải APK","nav_cta_android":"Tải APK cho Android","nav_cta_ios":"Chờ bản iOS","ticket_title":"Tải APK / Chờ iOS","ticket_title_android":"Tải APK cho Android","ticket_title_ios":"Đăng ký danh sách chờ iOS","ticket_sub":"Tải APK cho Android · Đăng ký danh sách chờ iOS","ticket_sub_android":"Bản cài đặt trực tiếp (Ourney.apk)","ticket_sub_ios":"Dành cho iPhone","sample_open":"Xem thử một ngày","sample_day":"Nhật ký của Vy · Thứ Bảy, 5/12","sample_return":"Quay lại nút tải Android","sample_return_ios":"Quay lại đăng ký iOS","hero_apk_note":"Android đã có bản thử nghiệm để tải (APK). Nếu dùng iPhone, bạn có thể đăng ký danh sách chờ.","dock_cta_aria":"Tải APK cho Android hoặc đăng ký danh sách chờ iOS","dock_cta_aria_android":"Tải APK cho Android","dock_cta_aria_ios":"Đăng ký danh sách chờ iOS","dock_cta_text":"Bản thử nghiệm","dock_cta_text_android":"Bản thử nghiệm","dock_cta_text_ios":"Trên iPhone","dock_cta_btn":"Tải APK","dock_cta_btn_android":"Tải APK cho Android","dock_cta_btn_ios":"Đăng ký danh sách chờ iOS","beta_eyebrow":"tải APK Android · danh sách chờ iOS","beta_eyebrow_android":"tải APK thử nghiệm · android","beta_eyebrow_ios":"danh sách chờ bản thử nghiệm · ios","beta_ios_lead":"Bản iOS chưa có. Để lại email, mình báo ngay khi mở.","beta_ios_lead_android":"Bản iOS chưa có. Để lại email, mình báo ngay khi mở.","beta_ios_lead_ios":"Bản iOS chưa có. Để lại email, mình báo ngay khi mở.","form_err":"Email chưa đúng định dạng, bạn kiểm tra lại giúp nhé.","form_plat_err":"Bạn chọn giúp ít nhất một nền tảng (iOS hoặc Android) nhé.","form_ok":"Bạn đã vào danh sách nhận tin bản thử nghiệm.","form_ok_ios":"Bạn đã vào danh sách chờ bản thử nghiệm iOS.","form_ok_android":"Bạn đã vào danh sách nhận tin bản thử nghiệm Android.","form_ok_both":"Bạn đã vào danh sách nhận tin bản thử nghiệm iOS và Android.","form_sending":"Đang gửi…","form_fail":"Chưa gửi được, bạn thử lại sau ít phút nhé.","form_rate":"Bạn gửi hơi nhiều lần rồi, đợi một lúc rồi thử lại nhé.","footer_beta":"Tải APK / Chờ iOS","footer_beta_android":"Tải APK cho Android","footer_beta_ios":"Đăng ký danh sách chờ iOS","hero_cycle_0":"Sài Gòn ăn gì · Ngày 3/7","hero_cycle_1":"Chạy sáng · 5,4 km","hero_cycle_2":"Học tiếng Anh · Ngày 3/30","rx_clap":"Vỗ tay cho ảnh của {who} ({n})","rx_heart":"Thả tim cho ảnh của {who} ({n})","rx_laugh":"Cười với ảnh của {who} ({n})","rx_flex":"Thả cơ bắp cho ảnh của {who} ({n})","nav_lang_aria":"VI / EN: Chuyển ngôn ngữ"}, en: {}};
  try { COPY.en = JSON.parse(document.body.dataset.homeCopy || '{}'); } catch (_) {}

  /* --- 2. 6-Persona Chameleon Data (Section 2) --- */
  const JOURNEYS = [{"skin":"squad","screen":"j-ielts","no":"01","vi":{"label":"Học tiếng Anh","kind":"Rủ rê","title":"Học tiếng Anh","desc":"Ảnh buổi học nối thành lộ trình.","chips":["3 bảng màu","Cùng nhóm"],"alt":"Chi tiết giao diện Học tiếng Anh trong Ourney, bản 1.2.8"}},{"skin":"flexer","screen":"j-run","no":"02","vi":{"label":"Chạy sáng","kind":"Tập luyện","title":"Chạy sáng","desc":"Ảnh chạy kèm km và pace.","chips":["3 bảng màu","Cùng nhóm"],"alt":"Chi tiết giao diện Chạy sáng trong Ourney, bản 1.2.8"}},{"skin":"memory","screen":"j-travel","no":"03","vi":{"label":"Sài Gòn ăn gì","kind":"Kỷ niệm","title":"Sài Gòn ăn gì","desc":"Mỗi ngày một khung phim.","chips":["3 bảng màu","Cùng nhóm"],"alt":"Chi tiết giao diện Sài Gòn ăn gì trong Ourney, bản 1.2.8"}},{"skin":"quiet","screen":"j-weight","no":"04","vi":{"label":"Xu hướng cơ thể","kind":"Riêng tư","title":"Xu hướng cơ thể","desc":"Xem xu hướng, che số kg.","chips":["3 bảng màu"],"alt":"Chi tiết giao diện Xu hướng cơ thể trong Ourney, bản 1.2.8"}},{"skin":"couple","screen":"j-couple","no":"05","vi":{"label":"Chúng mình","kind":"Cặp đôi","title":"Chúng mình","desc":"Hôm nay ai đã chụp?","chips":["3 bảng màu","Cùng nhóm"],"alt":"Chi tiết giao diện Chúng mình trong Ourney, bản 1.2.8"}},{"skin":"minimal","screen":"j-minimal","no":"06","vi":{"label":"Tự đặt","kind":"Tối giản","title":"Tự đặt","desc":"Thói quen riêng, xem theo tháng.","chips":["3 bảng màu","Cùng nhóm"],"alt":"Chi tiết giao diện Tự đặt trong Ourney, bản 1.2.8"}}];
  JOURNEYS.forEach((item,i)=>{item.en=COPY.en.__journeys?.[i] || item.vi;});

  /* Resolve initial language strictly inside main.js so no-JS / failed-JS stays truthful to static VI HTML */
  let curLang = root.lang === 'en' ? 'en' : 'vi';

  const docPage = document.body ? document.body.dataset.doc || '' : '';
  const isSubPage = Boolean(document.querySelector('.notfound-stage')) || Boolean(docPage);
  let curTab = 0;
  let curHeroCycle = 0;

  /* --- 2b. Detect Platform (Android / iOS / Desktop) & Sync Platform CTAs --- */
  const detectPlatform = () => {
    const ua = navigator.userAgent || '';
    const uaPlat = (navigator.userAgentData && typeof navigator.userAgentData.platform === 'string')
      ? navigator.userAgentData.platform
      : '';
    const touchPoints = Number(navigator.maxTouchPoints || 0);
    if (/^android$/i.test(uaPlat)) return 'android';
    if (/^(ios|ipad|ipados|iphone|ipod)$/i.test(uaPlat)) return 'ios';
    if (/iPhone|iPad|iPod|FBIOS/i.test(ua) || (/Macintosh/i.test(ua) && touchPoints > 1)) {
      return 'ios';
    }
    if (
      /Android/i.test(ua) ||
      (/X11;\s*Linux/i.test(ua) && touchPoints > 1 && matchMedia('(pointer: coarse)').matches)
    ) {
      return 'android';
    }
    return 'desktop';
  };
  const platform = detectPlatform();
  root.dataset.platform = platform;

  const heroAndroidDl = $('hero-android-dl');
  function updateSampleReturn(ios, dict) {
    const link = $('sample-return');
    if (!link) return;
    const key = ios ? 'sample_return_ios' : 'sample_return';
    link.href = ios ? '#hero-ios-beta' : '#hero-android-dl';
    link.dataset.i18n = key;
    link.textContent = dict[key];
  }
  const heroIosBeta = $('hero-ios-beta');
  const heroApkNote = $('hero-apk-note') || document.querySelector('.hero-apk-note');
  const heroTicket = $('hero-ticket') || document.querySelector('.hero-ticket');
  const ticketTitle = $('ticket-title') || document.querySelector('[data-i18n^="ticket_title"]');
  const ticketSub = $('ticket-sub') || document.querySelector('[data-i18n^="ticket_sub"]');
  const navCta = $('nav-cta') || document.querySelector('.nav-cta');
  const mobileDockEl = $('mobile-dock-cta') || document.querySelector('.mobile-dock-cta');
  const dockCtaText = $('dock-cta-text') || document.querySelector('[data-i18n^="dock_cta_text"]');
  const dockCtaBtn = $('dock-cta-btn') || document.querySelector('[data-i18n^="dock_cta_btn"]');
  const footerBeta = $('footer-beta') || document.querySelector('[data-i18n^="footer_beta"]');
  const betaApkBox = $('beta-apk-box');
  const betaEyebrow = $('beta-eyebrow') || document.querySelector('[data-i18n^="beta_eyebrow"]');
  const betaIosLead = $('beta-ios-lead') || document.querySelector('.beta-ios-lead');
  const betaStubCode = $('beta-stub-code') || document.querySelector('.cta-stub-code');

  const syncPlatformCtas = () => {
    const dict = COPY[curLang];
    if (platform === 'ios') {
      if (heroAndroidDl) heroAndroidDl.hidden = true;
      updateSampleReturn(true, dict);
      if (betaApkBox) betaApkBox.hidden = false;
      if (heroIosBeta) {
        heroIosBeta.hidden = false;
        heroIosBeta.classList.remove('btn-secondary');
        heroIosBeta.classList.add('btn-primary');
      }
      if (heroTicket) {
        heroTicket.dataset.i18nAria = 'hero_ticket_aria_ios';
        heroTicket.setAttribute('aria-label', dict.hero_ticket_aria_ios);
        heroTicket.setAttribute('href', '#beta-waitlist-box');
        heroTicket.setAttribute('data-select-plat', 'ios');
      }
      if (ticketTitle) {
        ticketTitle.dataset.i18n = 'ticket_title_ios';
        ticketTitle.textContent = dict.ticket_title_ios;
      }
      if (ticketSub) {
        ticketSub.dataset.i18n = 'ticket_sub_ios';
        ticketSub.textContent = dict.ticket_sub_ios;
      }
      if (navCta) {
        navCta.dataset.i18n = 'nav_cta_ios';
        navCta.textContent = dict.nav_cta_ios;
        navCta.setAttribute('href', '#beta-waitlist-box');
        navCta.setAttribute('data-select-plat', 'ios');
      }
      if (mobileDockEl) {
        mobileDockEl.dataset.i18nAria = 'dock_cta_aria_ios';
        mobileDockEl.setAttribute('aria-label', dict.dock_cta_aria_ios);
      }
      if (dockCtaText) {
        dockCtaText.dataset.i18n = 'dock_cta_text_ios';
        dockCtaText.textContent = dict.dock_cta_text_ios;
      }
      if (dockCtaBtn) {
        dockCtaBtn.dataset.i18n = 'dock_cta_btn_ios';
        dockCtaBtn.textContent = dict.dock_cta_btn_ios;
        dockCtaBtn.setAttribute('href', '#beta-waitlist-box');
        dockCtaBtn.setAttribute('data-select-plat', 'ios');
        dockCtaBtn.removeAttribute('download');
      }
      if (footerBeta) {
        footerBeta.dataset.i18n = 'footer_beta_ios';
        footerBeta.textContent = dict.footer_beta_ios;
        footerBeta.setAttribute('href', '#beta-waitlist-box');
        footerBeta.setAttribute('data-select-plat', 'ios');
      }
      if (heroApkNote) {
        heroApkNote.dataset.i18n = 'hero_apk_note';
        heroApkNote.textContent = dict.hero_apk_note;
      }
      if (betaEyebrow) {
        betaEyebrow.dataset.i18n = 'beta_eyebrow_ios';
        betaEyebrow.textContent = dict.beta_eyebrow_ios;
      }
      if (betaIosLead) {
        betaIosLead.dataset.i18n = 'beta_ios_lead_ios';
        betaIosLead.textContent = dict.beta_ios_lead_ios;
      }
      if (betaStubCode) betaStubCode.textContent = 'IOS · BETA';
    } else if (platform === 'android') {
      if (heroAndroidDl) heroAndroidDl.hidden = false;
      updateSampleReturn(false, dict);
      if (betaApkBox) betaApkBox.hidden = false;
      if (heroIosBeta) heroIosBeta.hidden = false;
      if (heroTicket) {
        heroTicket.dataset.i18nAria = 'hero_ticket_aria_android';
        heroTicket.setAttribute('aria-label', dict.hero_ticket_aria_android);
        heroTicket.setAttribute('href', '#beta-apk-box');
        heroTicket.removeAttribute('data-select-plat');
      }
      if (ticketTitle) {
        ticketTitle.dataset.i18n = 'ticket_title_android';
        ticketTitle.textContent = dict.ticket_title_android;
      }
      if (ticketSub) {
        ticketSub.dataset.i18n = 'ticket_sub_android';
        ticketSub.textContent = dict.ticket_sub_android;
      }
      if (navCta) {
        navCta.dataset.i18n = 'nav_cta_android';
        navCta.textContent = dict.nav_cta_android;
        navCta.setAttribute('href', '#beta-apk-box');
        navCta.removeAttribute('data-select-plat');
      }
      if (mobileDockEl) {
        mobileDockEl.dataset.i18nAria = 'dock_cta_aria_android';
        mobileDockEl.setAttribute('aria-label', dict.dock_cta_aria_android);
      }
      if (dockCtaText) {
        dockCtaText.dataset.i18n = 'dock_cta_text_android';
        dockCtaText.textContent = dict.dock_cta_text_android;
      }
      if (dockCtaBtn) {
        dockCtaBtn.dataset.i18n = 'dock_cta_btn_android';
        dockCtaBtn.textContent = dict.dock_cta_btn_android;
        dockCtaBtn.setAttribute('href', '/Ourney.apk');
        dockCtaBtn.setAttribute('download', 'Ourney.apk');
        dockCtaBtn.removeAttribute('data-select-plat');
      }
      if (footerBeta) {
        footerBeta.dataset.i18n = 'footer_beta_android';
        footerBeta.textContent = dict.footer_beta_android;
        footerBeta.setAttribute('href', '#beta-apk-box');
        footerBeta.removeAttribute('data-select-plat');
      }
      if (heroApkNote) {
        heroApkNote.dataset.i18n = 'hero_apk_note';
        heroApkNote.textContent = dict.hero_apk_note;
      }
      if (betaEyebrow) {
        betaEyebrow.dataset.i18n = 'beta_eyebrow_android';
        betaEyebrow.textContent = dict.beta_eyebrow_android;
      }
      if (betaIosLead) {
        betaIosLead.dataset.i18n = 'beta_ios_lead_android';
        betaIosLead.textContent = dict.beta_ios_lead_android;
      }
      if (betaStubCode) betaStubCode.textContent = 'ANDROID · APK';
    } else {
      if (heroAndroidDl) heroAndroidDl.hidden = false;
      updateSampleReturn(false, dict);
      if (betaApkBox) betaApkBox.hidden = false;
      if (heroIosBeta) {
        heroIosBeta.hidden = false;
        heroIosBeta.classList.remove('btn-primary');
        heroIosBeta.classList.add('btn-secondary');
      }
      if (heroTicket) {
        heroTicket.dataset.i18nAria = 'hero_ticket_aria';
        heroTicket.setAttribute('aria-label', dict.hero_ticket_aria);
        heroTicket.setAttribute('href', '#beta');
        heroTicket.removeAttribute('data-select-plat');
      }
      if (ticketTitle) {
        ticketTitle.dataset.i18n = 'ticket_title';
        ticketTitle.textContent = dict.ticket_title;
      }
      if (ticketSub) {
        ticketSub.dataset.i18n = 'ticket_sub';
        ticketSub.textContent = dict.ticket_sub;
      }
      if (navCta) {
        navCta.dataset.i18n = 'nav_cta';
        navCta.textContent = dict.nav_cta;
        navCta.setAttribute('href', '/Ourney.apk');
        navCta.removeAttribute('data-select-plat');
      }
      if (mobileDockEl) {
        mobileDockEl.dataset.i18nAria = 'dock_cta_aria';
        mobileDockEl.setAttribute('aria-label', dict.dock_cta_aria);
      }
      if (dockCtaText) {
        dockCtaText.dataset.i18n = 'dock_cta_text';
        dockCtaText.textContent = dict.dock_cta_text;
      }
      if (dockCtaBtn) {
        dockCtaBtn.dataset.i18n = 'dock_cta_btn';
        dockCtaBtn.textContent = dict.dock_cta_btn;
        dockCtaBtn.setAttribute('href', '/Ourney.apk');
        dockCtaBtn.removeAttribute('download');
        dockCtaBtn.removeAttribute('data-select-plat');
      }
      if (footerBeta) {
        footerBeta.dataset.i18n = 'footer_beta';
        footerBeta.textContent = dict.footer_beta;
        footerBeta.setAttribute('href', '#beta');
        footerBeta.removeAttribute('data-select-plat');
      }
      if (heroApkNote) {
        heroApkNote.dataset.i18n = 'hero_apk_note';
        heroApkNote.textContent = dict.hero_apk_note;
      }
      if (betaEyebrow) {
        betaEyebrow.dataset.i18n = 'beta_eyebrow';
        betaEyebrow.textContent = dict.beta_eyebrow;
      }
      if (betaIosLead) {
        betaIosLead.dataset.i18n = 'beta_ios_lead';
        betaIosLead.textContent = dict.beta_ios_lead;
      }
      if (betaStubCode) betaStubCode.textContent = 'IOS · ANDROID';
    }
    if(dockCtaBtn) {
      dockCtaBtn.dataset.i18n='dock_cta_btn';
      dockCtaBtn.textContent=dict.dock_cta_btn;
      dockCtaBtn.href='/Ourney.apk';
      dockCtaBtn.setAttribute('download','Ourney.apk');
      dockCtaBtn.removeAttribute('data-select-plat');
    }
  };
  syncPlatformCtas();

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

  const settleHero = () => root.classList.add('hero-settled');
  settleHero();
  function renderHeroCycle(idx=0) {
    const photo=$('hcc-photo')?.querySelector('img'),title=$('hcc-title');
    if(!photo || !title)return;
    const names=['travel','run','study'];
    photo.src='/assets/real/'+names[idx]+'.webp';
    title.textContent=COPY[curLang]['hero_cycle_'+idx];
    $('hero-checkin-card').dataset.journey=names[idx];
    $('hero-checkin-card').querySelector('.hcc-stamp use')?.setAttribute('href', ['#i-check','#i-workout','#i-book'][idx]);
  }
  let heroVisible=false;
  const heroObserver=new IntersectionObserver(entries=>{heroVisible=entries[0].isIntersecting;});
  if($('hero'))heroObserver.observe($('hero'));
  setInterval(()=>{if(!isReducedMotion() && heroVisible && !document.hidden && !$('hero-checkin-card')?.matches(':hover, :focus-within')){curHeroCycle=(curHeroCycle+1)%3;renderHeroCycle(curHeroCycle);}},6000);
  const tape=document.querySelector('.tape');
  if(tape)new IntersectionObserver(entries=>{tape.classList.toggle('visible',entries[0].isIntersecting);}).observe(tape);

  const resetHeroTransforms = () => {};
  const nav = document.querySelector('.nav');
  const mobileDock = $('mobile-dock-cta');
  const heroCta = $('hero-cta');
  const betaSec = $('beta');
  let heroCtaVisible = true, betaVisible = false;
  const syncDock = () => { if (mobileDock) mobileDock.hidden = innerWidth >= 768 || heroCtaVisible || betaVisible; };
  if (heroCta && betaSec) {
    const dockIO = new IntersectionObserver(entries => {
      entries.forEach(e => { if(e.target === heroCta) heroCtaVisible=e.isIntersecting; else betaVisible=e.isIntersecting; });
      syncDock();
    });
    dockIO.observe(heroCta); dockIO.observe(betaSec);
    addEventListener('resize', syncDock, {passive:true});
  }
  $('nudge-bao')?.addEventListener('click', event => {
    event.currentTarget.textContent=COPY[curLang].nudge_sent;
    event.currentTarget.disabled=true;
  });

  /* --- 7. Section 2: 6-Persona Chameleon Switcher --- */
  const jStage = $('journeys-stage');
  const jTabs = $('j-tabs');
  const jPanel = $('j-panel');
  const jKind = $('j-kind');
  const jTitle = $('j-title');
  const jDesc = $('j-desc');
  const jChips = $('j-chips');
  const jNo = $('j-no');
  const phoneJ = $('phone-j');
  const jPic = $('j-pic');
  const jImg = $('j-img');
  const jSrcD = $('j-src-d');
  const jCouple = $('j-couple-screen');
  let swapTimer = null;

  const applyJourneyTab = (idx, moveFocus, animate = true) => {
    if (!jStage || !jTabs || !jPanel) return;
    const prevTab = curTab;
    curTab = idx;
    const item = JOURNEYS[idx];
    const copy = item[curLang];
    const tabBtns = [...jTabs.querySelectorAll('.j-tab')];
    tabBtns.forEach((btn, k) => {
      const active = k === idx;
      btn.setAttribute('aria-selected', String(active));
      btn.tabIndex = active ? 0 : -1;
    });
    if (moveFocus && tabBtns[idx]) {
      tabBtns[idx].focus({ preventScroll: true });
      jTabs.scrollTo({ left: jTabs.scrollLeft + tabBtns[idx].getBoundingClientRect().left - jTabs.getBoundingClientRect().left - 4, behavior: isReducedMotion() ? 'instant' : 'smooth' });
    }

    jStage.dataset.skin = item.skin;
    const palette = {squad:['#F7F1E5','#FF9F1C'],flexer:['#F3F4F6','#3DE88C'],memory:['#F4EFE6','#CC4A2F'],quiet:['#EFF3F0','#10B981'],couple:['#F9F0EE','#E15B72'],minimal:['#F5F3EE','#EA580C']}[item.skin];
    jStage.style.setProperty('--v3-skin-bg',palette[0]);
    jStage.style.setProperty('--v3-skin-accent',palette[1]);
    jPanel.setAttribute('aria-labelledby', `tab-${item.skin}`);
    if (jKind) jKind.textContent = copy.kind;
    if (jTitle) jTitle.textContent = copy.title;
    if (jDesc) jDesc.textContent = copy.desc;
    if (jNo) jNo.textContent = item.no;
    if (jChips) jChips.innerHTML = copy.chips.map((c) => `<span class="j-chip">${c}</span>`).join('');
    if (jCouple) jCouple.setAttribute('aria-label', JOURNEYS[4][curLang].alt);

    const swapScreen = () => {
      if (!jPic || !jImg || !jSrcD || !phoneJ) return;
      if (item.screen) {
        if (jCouple) jCouple.hidden = true;
        jPic.hidden = false;
        jImg.src = `/assets/screens-v3/${item.screen}.webp`;
        jSrcD.srcset = `/assets/screens-v3/${item.screen}-dark.webp`;
        jImg.alt = copy.alt;
      } else if (jCouple) {
        jPic.hidden = true;
        jCouple.hidden = false;
      }
      phoneJ.classList.remove('swapping');
    };

    clearTimeout(swapTimer);
    if (!animate || isReducedMotion() || idx === prevTab || !phoneJ) {
      swapScreen();
    } else {
      // Fade only once the next screen is decoded, so the swap never waits on the network.
      const ready = item.screen ? warmScreen(item.screen) : Promise.resolve();
      ready.then(() => {
        if (curTab !== idx) return;
        phoneJ.classList.add('swapping');
        swapTimer = setTimeout(swapScreen, 80);
      });
    }
  };

  // Warm the other skin screens (current theme) as the section approaches.
  const warmed = new Map();
  function warmScreen(screen) {
    const url = `/assets/screens-v3/${screen}${isDark() ? '-dark' : ''}.webp`;
    if (!warmed.has(url)) {
      const img = new Image();
      img.decoding = 'async';
      img.src = url;
      warmed.set(url, (img.decode ? img.decode() : Promise.resolve()).catch(() => {}));
    }
    return warmed.get(url);
  }
  if (jStage && 'IntersectionObserver' in window) {
    const warmObserver = new IntersectionObserver((entries) => {
      if (!entries.some((entry) => entry.isIntersecting)) return;
      warmObserver.disconnect();
      JOURNEYS.forEach((item) => { if (item.screen) warmScreen(item.screen); });
    }, { rootMargin: '600px 0px' });
    warmObserver.observe(jStage);
  }

  if (jTabs) {
    jTabs.addEventListener('click', (e) => {
      const btn = e.target.closest('.j-tab');
      if (!btn) return;
      const idx = Number(btn.dataset.idx);
      if (!Number.isNaN(idx)) applyJourneyTab(idx, false, true);
    });

    jTabs.addEventListener('keydown', (e) => {
      const delta = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (delta) {
        e.preventDefault();
        applyJourneyTab((curTab + delta + JOURNEYS.length) % JOURNEYS.length, true, true);
      } else if (e.key === 'Home') {
        e.preventDefault();
        applyJourneyTab(0, true, true);
      } else if (e.key === 'End') {
        e.preventDefault();
        applyJourneyTab(JOURNEYS.length - 1, true, true);
      }
    });
  }

  /* --- 9. Section 4: Interactive Squad Polaroid Wall --- */
  const reactChips = [...document.querySelectorAll('.react-chip')];
  const syncReactChipAria = (chip) => {
    const kind = chip.dataset.rxKind || 'clap';
    const who = (curLang === 'en' && chip.dataset.rxWho === 'Hà') ? 'Ha' : (chip.dataset.rxWho || '');
    const count = chip.dataset.count || '1';
    const template = COPY[curLang]['rx_'+kind] || COPY.vi.rx_clap;
    // Keep the visible count in the main accessible name, outside parenthetical text.
    chip.setAttribute('aria-label', template.replace('({n})', '{n}').replace('{who}',who).replace('{n}',count));
  };

  reactChips.forEach((chip) => {
    syncReactChipAria(chip);
    chip.addEventListener('click', () => {
      const pressed = chip.getAttribute('aria-pressed') === 'true';
      const nextPressed = !pressed;
      const base = Number(chip.dataset.count || '1');
      const numEl = chip.querySelector('.rc-num');
      chip.setAttribute('aria-pressed', String(nextPressed));
      if (numEl) {
        const nextVal = pressed ? base - 1 : base + 1;
        chip.dataset.count = String(nextVal);
        numEl.textContent = String(nextVal);
      }
      syncReactChipAria(chip);
      if (!isReducedMotion()) {
        chip.classList.remove('pop');
        void chip.offsetWidth;
        chip.classList.add('pop');
      }
    });
  });

  /* --- 9b. Section 5: Finish Line Fan-Open Observer --- */
  const finishPhones = $('finish-phones');
  if (finishPhones) {
    if (isReducedMotion()) {
      finishPhones.classList.add('in');
    } else {
      const finIO = new IntersectionObserver((entries) => {
        if (entries[0].isIntersecting) {
          finishPhones.classList.add('in');
          finIO.disconnect();
        }
      }, { threshold: 0.2 });
      finIO.observe(finishPhones);
    }
  }

  reduceMotionMql.addEventListener('change', () => {
    if (isReducedMotion()) {
      clearTimeout(swapTimer);
      settleHero();
      renderHeroCycle(curHeroCycle);
      resetHeroTransforms();
      reactChips.forEach((c) => c.classList.remove('pop'));
      if (phoneJ) phoneJ.classList.remove('swapping');
      if (finishPhones) finishPhones.classList.add('in');
    }
  });

  /* --- 10. Section 6: Hold-to-Reveal Metric & Live Share Preview Toggles --- */
  const holdBtn = $('hold-btn');
  const holdMasked = $('hold-masked');
  const holdRevealed = $('hold-revealed');
  let holdTimer = null;
  let suppressTimer = null;
  let suppressClick = false;
  let pointerDownAt = 0;

  const setHoldReveal = (show) => {
    if (!holdBtn || !holdMasked || !holdRevealed) return;
    holdBtn.setAttribute('aria-pressed', String(show));
    holdMasked.hidden = show;
    holdRevealed.hidden = !show;
  };

  if (holdBtn) {
    holdBtn.addEventListener('pointerdown', () => {
      clearTimeout(holdTimer);
      clearTimeout(suppressTimer);
      suppressClick = false;
      pointerDownAt = performance.now();
      setHoldReveal(true);
    });
    holdBtn.addEventListener('pointerup', () => {
      clearTimeout(holdTimer);
      clearTimeout(suppressTimer);
      const heldMs = pointerDownAt > 0 ? performance.now() - pointerDownAt : 0;
      pointerDownAt = 0;
      suppressClick = true;
      suppressTimer = setTimeout(() => { suppressClick = false; }, 120);
      if (heldMs >= 180) {
        setHoldReveal(false);
      } else {
        setHoldReveal(true);
        holdTimer = setTimeout(() => setHoldReveal(false), 2500);
      }
    });
    ['pointerleave', 'pointercancel'].forEach((ev) => {
      holdBtn.addEventListener(ev, () => {
        clearTimeout(holdTimer);
        clearTimeout(suppressTimer);
        pointerDownAt = 0;
        suppressClick = false;
        setHoldReveal(false);
      });
    });
    holdBtn.addEventListener('keydown', (e) => {
      if (e.key === ' ' || e.key === 'Enter') {
        e.preventDefault();
        if (e.repeat) return;
        clearTimeout(holdTimer);
        clearTimeout(suppressTimer);
        suppressClick = false;
        setHoldReveal(true);
      }
    });
    holdBtn.addEventListener('keyup', (e) => {
      if (e.key === ' ' || e.key === 'Enter') {
        e.preventDefault();
        clearTimeout(holdTimer);
        clearTimeout(suppressTimer);
        suppressClick = false;
        setHoldReveal(false);
      }
    });
    holdBtn.addEventListener('blur', () => {
      clearTimeout(holdTimer);
      clearTimeout(suppressTimer);
      pointerDownAt = 0;
      suppressClick = false;
      setHoldReveal(false);
    });
    /* Quick tap (<180ms) or virtual assistive-tech click reveals for 2.5s */
    holdBtn.addEventListener('click', () => {
      if (suppressClick) {
        clearTimeout(suppressTimer);
        suppressClick = false;
        return;
      }
      clearTimeout(holdTimer);
      setHoldReveal(true);
      holdTimer = setTimeout(() => setHoldReveal(false), 2500);
    });
  }

  const syncPrivacyPreview = () => {};

  /* --- 11. Section 8: Platform Pills, Beta Form & Focus Not Obscured Guard --- */
  const form = $('beta-form'), msg = $('form-msg'), email = $('email'), betaFollow = $('beta-follow');
  const platGroup = $('platform-group') || document.querySelector('.platform-group');
  const platPills = [...document.querySelectorAll('.plat-pill')];
  let formMsgKey = '';
  let announceRaf = 0;
  const announce = (key) => {
    formMsgKey = key;
    if (!msg) return;
    cancelAnimationFrame(announceRaf);
    msg.textContent = '';
    announceRaf = requestAnimationFrame(() => {
      msg.textContent = (formMsgKey && COPY[curLang][formMsgKey]) || '';
    });
  };

  const getSelectedPlatforms = () => ['ios'];
  const setSelectedPlatforms = () => {};

  const platSelectLinks = new Set(
    [...document.querySelectorAll('[data-select-plat]'), heroIosBeta, heroTicket, navCta, dockCtaBtn, footerBeta]
      .filter(Boolean)
  );
  platSelectLinks.forEach((link) => {
    link.addEventListener('click', () => {
      const targetPlat = link.getAttribute('data-select-plat') ||
        (platform === 'ios' && link.getAttribute('href') === '#beta-waitlist-box' ? 'ios' : '');
      if (targetPlat === 'ios' || targetPlat === 'android') {
        setSelectedPlatforms([targetPlat]);
        if (formMsgKey === 'form_plat_err') announce('');
        setTimeout(() => {
          if (email) email.focus({ preventScroll: true });
        }, 320);
      }
    });
  });

  const confirmKeyForPlatforms = (platforms) => {
    const hasIos = platforms.includes('ios');
    const hasAndroid = platforms.includes('android');
    if (hasIos && hasAndroid) return 'form_ok_both';
    if (hasIos) return 'form_ok_ios';
    if (hasAndroid) return 'form_ok_android';
    return 'form_ok';
  };

  if (form && email) {
    // Endpoint of the waitlist-signup Edge Function, set in <meta name="ourney-waitlist-endpoint">.
    const endpointMeta = document.querySelector('meta[name="ourney-waitlist-endpoint"]');
    const endpoint = endpointMeta ? endpointMeta.getAttribute('content') || '' : '';
    const submitBtn = form.querySelector('button[type="submit"]');
    const honeypot = form.querySelector('input[name="website"]');
    let sending = false;
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      if (sending) return;
      if (betaFollow) betaFollow.hidden = true;
      const platforms = getSelectedPlatforms();
      if (platforms.length === 0) {
        if (platGroup) platGroup.setAttribute('aria-invalid', 'true');
        announce('form_plat_err');
        if (platPills[0]) platPills[0].focus();
        return;
      }
      if (platGroup) platGroup.removeAttribute('aria-invalid');
      const ok = Boolean(email.value.trim()) && email.checkValidity();
      email.setAttribute('aria-invalid', ok ? 'false' : 'true');
      if (!ok) {
        announce('form_err');
        email.focus();
        return;
      }
      if (!/^https:\/\//.test(endpoint) || endpoint.includes('PROJECT_REF')) {
        announce('form_fail');
        return;
      }
      sending = true;
      if (submitBtn) submitBtn.disabled = true;
      form.setAttribute('aria-busy', 'true');
      announce('form_sending');
      let key = 'form_fail';
      try {
        const res = await fetch(endpoint, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            email: email.value.trim(),
            lang: curLang,
            platforms,
            source: 'landing',
            website: honeypot ? honeypot.value : '',
          }),
        });
        if (res.ok && (await res.json())?.ok === true) key = confirmKeyForPlatforms(platforms);
        else if (res.status === 429) key = 'form_rate';
        else if (res.status === 400) key = 'form_err';
      } catch (_) {
        key = 'form_fail';
      }
      sending = false;
      if (submitBtn) submitBtn.disabled = false;
      form.removeAttribute('aria-busy');
      announce(key);
      if (key.startsWith('form_ok')) {
        form.reset();
        if (betaFollow) betaFollow.hidden = false;
      } else {
        if (betaFollow) betaFollow.hidden = true;
        if (key === 'form_err') {
          email.setAttribute('aria-invalid', 'true');
          email.focus();
        }
      }
    });
    // Only reveal the controls once the JSON submit handler is installed.
    form.hidden = false;

    const waitlistHelp = $('beta-waitlist-help');
    if (waitlistHelp) waitlistHelp.hidden = true;
  }

  addEventListener('focusin', (e) => {
    const t = e.target;
    if (!t || !t.getBoundingClientRect || (nav && nav.contains(t)) || (mobileDock && mobileDock.contains(t))) return;
    const r = t.getBoundingClientRect();
    if (nav) {
      const nr = nav.getBoundingClientRect();
      if (r.top < nr.bottom + 8 && r.bottom > 0) {
        scrollBy({ top: r.top - nr.bottom - 12, behavior: 'instant' });
        return;
      }
    }
    if (mobileDock && !mobileDock.hidden && innerWidth < 768) {
      const dr = mobileDock.getBoundingClientRect();
      if (r.bottom > dr.top - 8 && r.top < innerHeight) {
        scrollBy({ top: r.bottom - dr.top + 16, behavior: 'instant' });
      }
    }
  });

  const langToggle = $('lang-toggle');
  if (langToggle) {
    langToggle.addEventListener('click', () => {
      const next=curLang === 'vi' ? 'en' : 'vi';
      try { localStorage.setItem('ourney-lang',next); } catch (_) {}
      const url=new URL(location.href);url.searchParams.set('lang',next);location.assign(url);
    });
  }

  /* p13-s1: native step carousel and a minimal playback gate for loops.js. */
  const howRow = $('how-steps');
  if (howRow) {
    const cards = [...howRow.querySelectorAll('.how-card')];
    const nav = document.querySelector('#how .how-nav');
    const progress = $('how-progress');
    const nextTitle = $('how-next-title');
    const mobile = matchMedia('(max-width: 767px)');
    let active = -1;
    let frame = 0;

    function syncHow() {
      frame = 0;
      const left = howRow.getBoundingClientRect().left;
      const selected = mobile.matches ? cards.reduce((best, card, i) =>
        Math.abs(card.getBoundingClientRect().left - left) < Math.abs(cards[best].getBoundingClientRect().left - left) ? i : best, 0) : 0;
      cards.forEach((card, i) => {
        card.querySelector('video').dataset.loopInactive = String(mobile.matches && i !== selected);
      });
      if (active !== selected) {
        active = selected;
        progress.textContent = `${active + 1}/${cards.length}`;
        // Titles come from server-rendered VI/EN copy; no duplicated translations.
        nextTitle.removeAttribute('data-i18n');
        nextTitle.textContent = cards[(active + 1) % cards.length].querySelector('h3 [data-i18n]').textContent;
      }
      document.dispatchEvent(new Event('ourney:how-step-change'));
    }
    function queueHow() {
      if (!frame) frame = requestAnimationFrame(syncHow);
    }
    function goHow(index) {
      const left = cards[index].getBoundingClientRect().left - howRow.getBoundingClientRect().left + howRow.scrollLeft;
      howRow.scrollTo({ left, behavior: isReducedMotion() ? 'instant' : 'smooth' });
    }
    $('how-next').addEventListener('click', () => goHow((active + 1) % cards.length));
    howRow.addEventListener('scroll', queueHow, { passive: true });
    howRow.addEventListener('keydown', event => {
      if (event.target !== howRow || !mobile.matches) return;
      let target;
      if (event.key === 'ArrowRight') target = Math.min(active + 1, cards.length - 1);
      if (event.key === 'ArrowLeft') target = Math.max(active - 1, 0);
      if (event.key === 'Home') target = 0;
      if (event.key === 'End') target = cards.length - 1;
      if (target === undefined) return;
      event.preventDefault();
      goHow(target);
    });
    mobile.addEventListener('change', queueHow);
    window.addEventListener('resize', queueHow, { passive: true });
    syncHow();
    nav.hidden = false;
  }
  /* End p13-s1. */

  applyJourneyTab(0, false, false);
  root.dataset.lang=curLang;
})();
