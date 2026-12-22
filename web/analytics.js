/* Waddle Wars analytics bridge. Fixed vocabulary, no URLs or error messages sent. */
(function (root) {
  'use strict';
  if (!root || root.WaddleAnalytics) return;
  var config = root.WADDLE_ANALYTICS_CONFIG || {};
  var gamePage = config.surface !== 'homepage';
  var surface = gamePage ? 'web_app' : 'website';
  // Legacy consent is preserved as history, never rewritten as permission.
  var policyKey = 'ww.analytics.policy.v2';
  var installKey = 'ww.analytics.install.v1';
  var qaKey = 'ww.analytics.qa.v1';
  var consent = 'off', session = '', install = '', build = config.build || 'web-unversioned';
  var assetBuild = build; // Immutable release path; Godot may later set a different telemetry build.
  var pending = [], sending = false, generation = 0, loadSent = false, consentListener = null;
  var firstMenuDuration = null, menuLoadReported = false;
  var started = root.performance.now(), sessionStarted = started, sessionClosed = false, menuReady = false;
  var runtimeErrorCount = 0, runtimeErrorReasons = Object.create(null);
  var loaderStagesSeen = Object.create(null), appOpenSent = false;
  var loaderReasons = ['loader_missing_webgl2','loader_missing_feature','loader_download','loader_wasm','loader_fs','loader_start','loader_unknown'];
  var loaderStages = ['loader_p25','loader_p50','loader_p75','loader_download_done','loader_engine_start','loader_stall','loader_download_stall','loader_engine_stall'];
  var sources = ['direct','google','bing','duckduckgo','reddit','youtube','tiktok','instagram','facebook','discord','x','threads','pinterest','hackernews','producthunt','itch','crazygames','poki','minireview','appraven','email','share','other'];
  var media = ['organic','social','email','referral','cpc','other'];
  var events = ['website_visit','load_start','loader_stage','menu_ready','app_open','session_start','session_end','run_start','run_end','tutorial_start','tutorial_complete','replay','client_error','cta_click','shop_view','purchase_attempt','purchase_cancel','purchase_failure','purchase_verification_pending'];
  var fieldNames = ['mode','run_id','placement','destination','duration_ms','distance','score','fish','reason','code','product'];
  var url = new URL(root.location.href);
  // A single navigation token links one website click to this game page. It is
  // never an installation, session, or account identifier.
  var referral = gamePage && validID(url.searchParams.get('ww_ref')) ? url.searchParams.get('ww_ref') : null;
  if (gamePage && url.searchParams.has('ww_ref') && root.history && root.history.replaceState) {
    try { var cleaned = new URL(url.href); cleaned.searchParams.delete('ww_ref'); root.history.replaceState(root.history.state, '', cleaned.href); } catch (_) {}
  }
  function read(key) { try { return root.localStorage.getItem(key); } catch (_) { return null; } }
  function write(key, value) { try { if (value === null) root.localStorage.removeItem(key); else root.localStorage.setItem(key,value); } catch (_) {} }
  var qaPersist = url.searchParams.get('qa_persist');
  if (qaPersist === '1') write(qaKey, '1');
  else if (qaPersist === '0') write(qaKey, null);
  var productionHosts = ['waddlewars.io','play.waddlewars.io','waddlewars.ninjaconsulting.ai'];
  var qa = productionHosts.indexOf(url.hostname) < 0 || root.navigator.webdriver === true ||
    url.pathname.indexOf('/releases/') === 0 || read(qaKey) === '1' ||
    ['qa','test','release_check','capture','headless','qa_token'].some(function (key) { return url.searchParams.has(key); });
  function uuid() { return root.crypto.randomUUID(); }
  function validID(value) { return typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(value); }
  function attribution() {
    var source = url.searchParams.get('utm_source'), medium = url.searchParams.get('utm_medium');
    if (!source) {
      var host = ''; try { host = new URL(root.document.referrer).hostname; } catch (_) {}
      source = 'direct';
      var hosts = {'google.com':'google','bing.com':'bing','duckduckgo.com':'duckduckgo','reddit.com':'reddit','youtube.com':'youtube','youtu.be':'youtube','tiktok.com':'tiktok','instagram.com':'instagram','facebook.com':'facebook','discord.com':'discord','x.com':'x','t.co':'x','twitter.com':'x','threads.net':'threads','threads.com':'threads','pinterest.com':'pinterest','pin.it':'pinterest','news.ycombinator.com':'hackernews','producthunt.com':'producthunt','itch.io':'itch','itch.zone':'itch','crazygames.com':'crazygames','poki.com':'poki','minireview.io':'minireview','appraven.net':'appraven'};
      if (host && productionHosts.indexOf(host) < 0) {
        source = 'other';
        Object.keys(hosts).some(function (known) { if (host === known || host.endsWith('.'+known)) { source = hosts[known]; return true; } return false; });
      }
    }
    var value = {source:sources.indexOf(source) >= 0 ? source : 'other'};
    if (media.indexOf(medium) >= 0) value.medium = medium;
    var campaign = url.searchParams.get('utm_campaign');
    if (Array.isArray(config.campaigns) && config.campaigns.indexOf(campaign) >= 0 && /^[a-z0-9_-]{1,48}$/.test(campaign)) value.campaign = campaign;
    return value;
  }
  var acquisition = attribution();
  function flush() {
    if (sending || !pending.length || consent === 'off' || qa) return;
    sending = true;
    var item = pending[0], current = generation;
    root.fetch('https://waddlewars.io/api/telemetry', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(item.payload),keepalive:true,credentials:'omit'})
      .then(function (response) { if (!response.ok && (response.status === 429 || response.status >= 500)) throw new Error('retry'); })
      .then(function () { if (current !== generation) return; pending.shift(); sending = false; flush(); })
      .catch(function () {
        if (current !== generation) return;
        sending = false; item.attempts++;
        if (item.attempts >= 3) { pending.shift(); flush(); }
        else root.setTimeout(flush, 500 * Math.pow(2,item.attempts));
      });
  }
  function track(event, fields, immediate) {
    if (event === 'menu_ready' && firstMenuDuration === null) firstMenuDuration = Math.min(86400000,Math.round(root.performance.now()-started));
    if (consent === 'off' || qa || events.indexOf(event) < 0 || (!immediate && pending.length >= 100)) return false;
    var payload = Object.assign({v:1,event:event,event_id:uuid(),session_id:session,consent:consent,platform:'web',surface:surface,build:build,environment:'production'},acquisition);
    if (consent === 'required') payload.install_id = install;
    fields = fields || {};
    fieldNames.forEach(function (key) { if (Object.prototype.hasOwnProperty.call(fields,key)) payload[key] = fields[key]; });
    if (event === 'cta_click' && surface === 'website' && fields.destination === 'play_browser' && validID(fields.referral_id)) payload.referral_id = fields.referral_id;
    if (gamePage && referral && (event === 'session_start' || event === 'run_start')) payload.referral_id = referral;
    if (event === 'menu_ready') {
      menuReady = true;
      if (!menuLoadReported) { payload.duration_ms = firstMenuDuration; menuLoadReported = true; }
      else delete payload.duration_ms; // Consent changes are not new page loads.
    }
    // Immediate keepalive bypasses queued requests so clicks or pre-menu
    // unloads are not lost behind an in-flight POST during navigation.
    if (immediate === true && ((event === 'cta_click' && surface === 'website') || (event === 'session_end' && gamePage))) {
      try { return root.fetch('https://waddlewars.io/api/telemetry', {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload),keepalive:true,credentials:'omit'})
        .then(function (response) { return response.ok; }).catch(function () { return false; }); }
      catch (_) { return Promise.resolve(false); }
    }
    pending.push({payload:payload,attempts:0}); flush(); return true;
  }
  function finishOutboundNavigation(event, link, delivery) {
    if (!delivery || typeof delivery.then !== 'function' || !event || typeof event.preventDefault !== 'function' ||
        event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey ||
        (link.target && link.target !== '_self') || (link.hasAttribute && link.hasAttribute('download'))) return;
    var next = link.href, navigated = false;
    event.preventDefault();
    function go() { if (navigated) return; navigated = true; root.location.assign(next); }
    delivery.then(go,go);
    root.setTimeout(go,750); // Never trap the player behind an analytics request.
  }
  function notifyConsent() { if (consentListener) { try { consentListener(consent); } catch (_) {} } }
  // Compatibility entrypoint: callers cannot change required collection policy.
  function setConsent(value) { return value === 'required'; }
  function initializeRequiredPolicy() {
    if (qa) return;
    consent = 'required';
    install = read(installKey);
    if (!validID(install)) { install = uuid(); write(installKey,install); }
    write(policyKey,'required-v2');
    session = uuid(); sessionStarted = root.performance.now(); sessionClosed = false;
    if (gamePage) {
      loadSent = true; track('load_start'); track('session_start');
    } else track('website_visit');
    notifyConsent();
  }
  function markAppOpen() {
    if (!gamePage || appOpenSent) return false;
    appOpenSent = true;
    return track('app_open');
  }
  function loaderStage(stage) {
    if (!gamePage || typeof stage !== 'string' || loaderStages.indexOf(stage) < 0 || loaderStagesSeen[stage]) return false;
    loaderStagesSeen[stage] = true;
    var elapsed = Math.min(86400000, Math.max(0, Math.round(root.performance.now() - started)));
    return track('loader_stage', { reason: stage, duration_ms: elapsed });
  }
  var loaderFailed = false;
  function loaderFailure(reason) {
    if (loaderFailed) return;
    loaderFailed = true;
    var category = typeof reason === 'string' && loaderReasons.indexOf(reason) >= 0 ? reason : 'loader_unknown';
    var elapsed = Math.min(86400000, Math.max(0, Math.round(root.performance.now() - started)));
    track('client_error',{code:'loader',reason:category,duration_ms:elapsed});
  }
  function runtimeBucket(event) {
    if (!event || typeof event.filename !== 'string' || !event.filename) return 'unknown';
    try {
      var source = new URL(event.filename, url.href);
      if (source.pathname === '/analytics.js' && (source.origin === url.origin || source.hostname === 'waddlewars.io')) return 'analytics';
      if (source.origin !== url.origin) return 'third_party';
      if (source.pathname === '/index.js' || source.pathname === '/index.html' || source.pathname === '/' ||
          source.pathname === '/releases/' + assetBuild + '/index.js') return 'game';
    } catch (_) {}
    return 'unknown';
  }
  function runtimeFailure(kind, event) {
    if (!gamePage || runtimeErrorCount >= 3) return;
    // Only fixed local categories leave the browser. Never read exception text,
    // rejection value, stack, raw URL or filename into the event payload.
    var reason = 'runtime_' + kind + '_' + (menuReady ? 'post_menu' : 'pre_menu') + '_' +
      (kind === 'exception' ? runtimeBucket(event) : 'unknown');
    if (runtimeErrorReasons[reason]) return;
    if (track('client_error',{code:'runtime',reason:reason})) {
      runtimeErrorReasons[reason] = true;
      runtimeErrorCount++;
    }
  }
  root.WaddleAnalytics = {
    track:track,setConsent:setConsent,loaderFailure:loaderFailure,loaderStage:loaderStage,markAppOpen:markAppOpen,
    onConsentChange:function (callback) { consentListener = typeof callback === 'function' ? callback : null; },
    isQA:function () { return qa; },
    setBuild:function (value) { if (typeof value === 'string' && /^[a-zA-Z0-9._-]{1,64}$/.test(value)) build=value; },
    getContext:function () { if (consent === 'off' || qa) return {consent:'off'}; var result=Object.assign({consent:consent,session_id:session},acquisition); if (install) result.install_id=install; return result; }
  };
  root.addEventListener('pagehide',function (event) {
    // BFCache preserves Godot once the menu is running, but abandoning before
    // menu_ready (e.g. mobile back button during download) must still record exit.
    if (event && event.persisted && menuReady) return;
    if (!gamePage || sessionClosed || consent === 'off' || qa) return;
    track('session_end',{duration_ms:Math.min(86400000,Math.round(root.performance.now()-sessionStarted)),reason:'background'}, !menuReady);
    sessionClosed = true;
    referral = null; // A later BFCache session is not another conversion from this click.
  });
  root.addEventListener('pageshow',function (event) {
    if (event && event.persisted && !sessionClosed) return;
    if (!gamePage || !sessionClosed || consent === 'off' || qa) return;
    session = uuid(); sessionStarted = root.performance.now(); sessionClosed = false;
    runtimeErrorCount = 0; runtimeErrorReasons = Object.create(null);
    loaderStagesSeen = Object.create(null); appOpenSent = false;
    track('session_start');
    if (menuReady) markAppOpen();
  });
  // Only the Godot fatal-notice observer calls loaderFailure(). A JavaScript
  // exception before menu_ready is not proof that the engine loader failed.
  root.addEventListener('error',function (event) { runtimeFailure('exception',event); });
  root.addEventListener('unhandledrejection',function (event) { runtimeFailure('rejection',event); });
  root.document.addEventListener('click',function (event) {
    var link = event.target && event.target.closest ? event.target.closest('a[data-analytics-destination]') : null;
    if (!link) return;
    var destination = link.getAttribute('data-analytics-destination');
    if (['play_browser','app_store','google_play'].indexOf(destination) < 0) return;
    var placement = link.getAttribute('data-analytics-placement');
    if (['hero','footer','menu','results','shop'].indexOf(placement) < 0) placement='other';
    if (destination === 'play_browser' && consent !== 'off' && !qa) {
      try { var target = new URL(link.href,url.href); if (target.hostname === 'play.waddlewars.io') {
        var clickReferral = uuid();
        var delivery = track('cta_click',{destination:destination,placement:placement,referral_id:clickReferral},true);
        if (delivery) {
          target.searchParams.set('ww_ref',clickReferral);
          target.searchParams.set('utm_source',acquisition.source);
          if (acquisition.medium) target.searchParams.set('utm_medium',acquisition.medium);
          if (acquisition.campaign) target.searchParams.set('utm_campaign',acquisition.campaign);
          link.href=target.href;
          finishOutboundNavigation(event,link,delivery);
        }
        return;
      } } catch (_) {}
    }
    finishOutboundNavigation(event,link,track('cta_click',{destination:destination,placement:placement},true));
  });
  initializeRequiredPolicy();
})(typeof window === 'undefined' ? null : window);
