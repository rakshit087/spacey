try {
  const savedTheme = localStorage.getItem("spacey.theme");
  if (["auto", "day", "night"].includes(savedTheme)) {
    document.documentElement.dataset.theme = savedTheme;
  }
} catch {
  // Storage can be unavailable in hardened webviews; system appearance remains the fallback.
}
