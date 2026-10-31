/* Waddle Wars analytics bridge. Fixed vocabulary, no URLs or error messages sent. */
(function (root) {
  'use strict';
  if (!root || root.WaddleAnalytics) return;
  var config = root.WADDLE_ANALYTICS_CONFIG || {};
  var gamePage = config.surface !== 'homepage';
  var storageKey = 'ww.analytics.consent.v1';
  var installKey = 'ww.analytics.install.v1';
  var consent = 'off', session = '', install = '', build = config.build || 'web-unversioned';
  var pending = [], sending = false, generation = 0, loadSent = false, consentListener = null;
  var firstMenuDuration = null, menuLoadReported = false;
  var started = root.performance.now(), sessionStarted = started, sessionClosed = false, menuReady = false;
  var sources = ['direct','google','bing','reddit','youtube','tiktok','instagram','facebook','discord','email','other'];
  var media = ['organic','social','email','referral','cpc','other'];
  var events = ['load_start','menu_ready','app_open','session_start','session_end','run_start','run_end','tutorial_start','tutorial_complete','replay','client_error','cta_click','shop_view','purchase_attempt','purchase_cancel','purchase_failure','purchase_verification_pending'];
  var fieldNames = ['mode','run_id','placement','destination','duration_ms','distance','score','fish','reason','code','product'];
  var url = new URL(root.location.href);
  var productionHosts = ['waddlewars.io','play.waddlewars.io','waddlewars.ninjaconsulting.ai'];
  var qa = productionHosts.indexOf(url.hostname) < 0 || root.navigator.webdriver === true ||
    ['qa','test','release_check','capture','headless'].some(function (key) { return url.searchParams.has(key); });
  function read(key) { try { return root.localStorage.getItem(key); } catch (_) { return null; } }
  function write(key, value) { try { if (value === null) root.localStorage.removeItem(key); else root.localStorage.setItem(key,value); } catch (_) {} }
  function uuid() { return root.crypto.randomUUID(); }
  function validID(value) { return typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(value); }
  function attribution() {
    var source = url.searchParams.get('utm_source'), medium = url.searchParams.get('utm_medium');
    if (!source) {
      var host = ''; try { host = new URL(root.document.referrer).hostname; } catch (_) {}
      source = 'direct';
      var hosts = {'google.com':'google','bing.com':'bing','reddit.com':'reddit','youtube.com':'youtube','youtu.be':'youtube','tiktok.com':'tiktok','instagram.com':'instagram','facebook.com':'facebook','discord.com':'discord'};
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
  function track(event, fields) {
    if (event === 'menu_ready' && firstMenuDuration === null) firstMenuDuration = Math.min(86400000,Math.round(root.performance.now()-started));
    if (consent === 'off' || qa || events.indexOf(event) < 0 || pending.length >= 100) return false;
    var payload = Object.assign({v:1,event:event,event_id:uuid(),session_id:session,consent:consent,platform:'web',build:build,environment:'production'},acquisition);
    if (consent === 'retention') payload.install_id = install;
    fields = fields || {};
    fieldNames.forEach(function (key) { if (Object.prototype.hasOwnProperty.call(fields,key)) payload[key] = fields[key]; });
    if (event === 'menu_ready') {
      menuReady = true;
      if (!menuLoadReported) { payload.duration_ms = firstMenuDuration; menuLoadReported = true; }
      else delete payload.duration_ms; // Consent changes are not new page loads.
    }
    pending.push({payload:payload,attempts:0}); flush(); return true;
  }
  function notifyConsent() { if (consentListener) { try { consentListener(consent); } catch (_) {} } }
  function setConsent(value) {
    if (['off','anonymous','retention'].indexOf(value) < 0) return false;
    if (value === consent) return true;
    generation++; pending = []; sending = false; consent = value;
    write(storageKey,value);
    if (value !== 'retention') { write(installKey,null); install = ''; }
    if (value === 'off' || qa) { session = ''; loadSent = false; notifyConsent(); return true; }
    session = uuid(); sessionStarted = root.performance.now(); sessionClosed = false;
    if (value === 'retention') { install = read(installKey); if (!validID(install)) { install = uuid(); write(installKey,install); } }
    if (gamePage) {
      if (!loadSent) { loadSent = true; track('load_start'); }
      track('session_start'); track('app_open');
    }
    notifyConsent();
    return true;
  }
  var loaderFailed = false;
  function loaderFailure() { if (!loaderFailed) { loaderFailed = true; track('client_error',{code:'loader'}); } }
  root.WaddleAnalytics = {
    track:track,setConsent:setConsent,loaderFailure:loaderFailure,
    onConsentChange:function (callback) { consentListener = typeof callback === 'function' ? callback : null; },
    isQA:function () { return qa; },
    setBuild:function (value) { if (typeof value === 'string' && /^[a-zA-Z0-9._-]{1,64}$/.test(value)) build=value; },
    getContext:function () { if (consent === 'off' || qa) return {consent:'off'}; var result=Object.assign({consent:consent,session_id:session},acquisition); if (install) result.install_id=install; return result; }
  };
  root.addEventListener('storage',function (event) {
    if (event.key === storageKey && ['off','anonymous','retention'].indexOf(event.newValue) >= 0) setConsent(event.newValue);
  });
  root.addEventListener('pagehide',function (event) {
    if (event && event.persisted) return; // BFCache preserves Godot and its active run.
    if (!gamePage || sessionClosed || consent === 'off' || qa) return;
    track('session_end',{duration_ms:Math.min(86400000,Math.round(root.performance.now()-sessionStarted)),reason:'background'});
    sessionClosed = true;
  });
  root.addEventListener('pageshow',function (event) {
    if (event && event.persisted) return;
    if (!gamePage || !sessionClosed || consent === 'off' || qa) return;
    session = uuid(); sessionStarted = root.performance.now(); sessionClosed = false;
    track('session_start'); track('app_open');
  });
  // Only the Godot fatal-notice observer calls loaderFailure(). A JavaScript
  // exception before menu_ready is not proof that the engine loader failed.
  root.addEventListener('error',function () { if (gamePage) track('client_error',{code:'runtime'}); });
  root.addEventListener('unhandledrejection',function () { if (gamePage) track('client_error',{code:'runtime'}); });
  root.document.addEventListener('click',function (event) {
    var link = event.target && event.target.closest ? event.target.closest('a[data-analytics-destination]') : null;
    if (!link) return;
    var destination = link.getAttribute('data-analytics-destination');
    if (['play_browser','app_store','google_play'].indexOf(destination) < 0) return;
    var placement = link.getAttribute('data-analytics-placement');
    if (['hero','footer','menu','results','shop'].indexOf(placement) < 0) placement='other';
    track('cta_click',{destination:destination,placement:placement});
    if (destination === 'play_browser' && consent !== 'off' && !qa) {
      try { var target = new URL(link.href,url.href); if (target.hostname === 'play.waddlewars.io') { target.searchParams.set('utm_source',acquisition.source); if (acquisition.medium) target.searchParams.set('utm_medium',acquisition.medium); if (acquisition.campaign) target.searchParams.set('utm_campaign',acquisition.campaign); link.href=target.href; } } catch (_) {}
    }
  });
  var saved = read(storageKey);
  if (saved === null) setConsent('anonymous');
  else if (saved === 'anonymous' || saved === 'retention') setConsent(saved);
})(typeof window === 'undefined' ? null : window);
