export const themeScript = `
  (() => {
    const media = window.matchMedia("(prefers-color-scheme: dark)")

    function applyTheme() {
      const saved = localStorage.getItem("coffeeshop-theme")

      document.documentElement.dataset.theme =
        saved === "light" || saved === "dark"
          ? saved
          : media.matches ? "dark" : "light"
    }

    try {
      applyTheme()
      media.addEventListener("change", applyTheme)
      window.addEventListener("storage", applyTheme)
    } catch {
      document.documentElement.dataset.theme = "light"
    }
  })()
`
