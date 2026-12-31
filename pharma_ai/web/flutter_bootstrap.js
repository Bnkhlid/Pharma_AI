{{flutter_js}}
{{flutter_build_config}}

(function () {
  var started = false;
  function safeStatus(ar, en) {
    if (window.__pharmaLoader && window.__pharmaLoader.setStatus) {
      window.__pharmaLoader.setStatus(ar, en);
    }
  }
  function safeError(msg) {
    if (window.__pharmaLoader && window.__pharmaLoader.showError) {
      window.__pharmaLoader.showError(msg);
    }
  }
  function safeHide() {
    if (window.__pharmaLoader && window.__pharmaLoader.hide) {
      window.__pharmaLoader.hide();
    }
  }

  safeStatus('جاري تجهيز المحرك...', 'Preparing engine...');

  try {
    // Use Google's global gstatic.com CDN for CanvasKit (default in Flutter),
    // which is much faster than *.web.app hosting for large WASM files in Egypt.
    // Still omits deprecated serviceWorkerSettings to prevent iOS Safari reload loops.
    _flutter.loader.load({
      onEntrypointLoaded: function (engineInitializer) {
        if (started) return;
        started = true;
        safeStatus('جاري تشغيل التطبيق...', 'Starting app...');
        engineInitializer.initializeEngine().then(function (appRunner) {
          return appRunner.runApp();
        }).then(function () {
          safeHide();
        }).catch(function (err) {
          safeError(err && err.message ? err.message : String(err));
        });
      }
    });
  } catch (err) {
    safeError(err && err.message ? err.message : String(err));
  }
})();
