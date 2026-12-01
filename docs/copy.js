if (navigator.clipboard) {
  for (const button of document.querySelectorAll('[data-copy]')) {
    button.hidden = false;
    button.addEventListener('click', async () => {
      const command = document.getElementById(button.dataset.copy).textContent;
      try {
        await navigator.clipboard.writeText(command);
        button.textContent = button.dataset.copied;
      } catch {
        button.textContent = button.dataset.manual;
      }
    });
  }
}
