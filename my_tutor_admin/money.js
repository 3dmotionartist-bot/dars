// Round I1b (1.7): money helpers shared by the dashboard (window.DarsMoney) and the tests (node).
// Wallet amounts are kept in dollars with cents; the admin types Syrian pounds when a rate is set.
(function (root) {
  // Pounds → dollars, the amount the server stores (6 decimals since Round I1c, so pounds stay exact).
  function sypToUsd(syp, rate) {
    if (!(rate > 0)) return Math.round(Number(syp) * 100) / 100;
    return Math.round((Number(syp) / rate) * 1e6) / 1e6;
  }
  // Dollars → whole pounds, the same rounding as the app's sypOf(): × rate, then to hundredths of a pound
  // (absorbs float noise and the 6th-decimal remainder), then halves away from zero.
  // 24.33 × 150 = 3,649.5 → 3,650; 27.663333 × 150 = 4,149.49995 → 4,150 on every screen.
  function usdToSyp(usd, rate) {
    const x = Math.round(Number(usd || 0) * rate * 100) / 100;
    const n = Math.round(Math.abs(x) + 1e-9);
    return x < 0 ? -n : n;
  }
  // An adjustment this big (in dollars) needs a second, explicit confirm.
  const LARGE_ADJUST_USD = 100;
  function isLargeAdjust(usd) {
    return Math.abs(Number(usd)) > LARGE_ADJUST_USD;
  }
  const api = { sypToUsd, usdToSyp, isLargeAdjust, LARGE_ADJUST_USD };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else root.DarsMoney = api;
})(typeof window !== "undefined" ? window : globalThis);
