tavo.plugin.onSidebarAction('open-parameters', async () => {
  const panel = document.getElementById('roleplay-parameters');
  if (panel) {
    panel.open = true;
    panel.scrollIntoView({ behavior: 'smooth', block: 'start' });
  } else {
    await tavo.utils.toast('Parameters panel is at the bottom of the chat.');
  }
});
