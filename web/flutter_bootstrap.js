{{flutter_js}}
{{flutter_build_config}}

function showStartupError(error) {
  const status = document.getElementById('startup');
  if (status) {
    status.textContent = 'Не удалось загрузить расписание. Откройте приложение заново.';
  }
  window.raspisanieTelegram?.ready(() => {});
  console.error(error);
}

_flutter.loader.load({
  onEntrypointLoaded: async (engineInitializer) => {
    try {
      const appRunner = await engineInitializer.initializeEngine({
        hostElement: document.getElementById('schedule-app'),
      });
      await appRunner.runApp();
      document.getElementById('startup')?.remove();
    } catch (error) {
      showStartupError(error);
    }
  },
}).catch(showStartupError);
