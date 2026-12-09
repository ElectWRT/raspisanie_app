(() => {
  let backHandler;
  let backVisible = false;
  let webApp;

  function updateInsets() {
    const root = window.document.documentElement;
    for (const edge of ['top', 'right', 'bottom', 'left']) {
      const deviceInset = webApp.safeAreaInset?.[edge] ?? 0;
      const contentInset = webApp.contentSafeAreaInset?.[edge] ?? 0;
      root.style.setProperty(`--telegram-inset-${edge}`, `${deviceInset + contentInset}px`);
    }
  }

  function updateBackVisibility() {
    if (backVisible) {
      webApp?.BackButton?.show();
    } else {
      webApp?.BackButton?.hide();
    }
  }

  function connect() {
    if (!backHandler || webApp || !window.Telegram?.WebApp) return;
    webApp = window.Telegram.WebApp;
    webApp.ready();
    webApp.expand();
    webApp.BackButton?.onClick(() => backHandler());
    webApp.onEvent('safeAreaChanged', updateInsets);
    webApp.onEvent('contentSafeAreaChanged', updateInsets);
    updateInsets();
    updateBackVisibility();
  }

  window.raspisanieTelegram = {
    ready(callback) {
      backHandler = callback;
      connect();
    },
    setBackVisible(visible) {
      backVisible = visible;
      updateBackVisibility();
    },
    downloadFile(bytes, fileName, mimeType) {
      const blob = new window.Blob([bytes], { type: mimeType });
      const url = window.URL.createObjectURL(blob);
      const link = window.document.createElement('a');
      link.href = url;
      link.download = fileName;
      window.document.body.appendChild(link);
      link.click();
      link.remove();
      window.setTimeout(() => window.URL.revokeObjectURL(url), 30_000);
    },
  };
  window.document.getElementById('telegram-sdk')?.addEventListener('load', connect);
})();
