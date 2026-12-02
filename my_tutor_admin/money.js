// Round I1b (1.7): money helpers shared by the dashboard (window.DarsMoney) and the tests (node).
// Wallet amounts are kept in dollars with cents; the admin types Syrian pounds when a rate is set.
(function (root) {
  // Pounds → dollars (cents), the amount the server stores.
  function sypToUsd(syp, rate) {
    if (!(rate > 0)) return Math.round(Number(syp) * 100) / 100;
    return Math.round((Number(syp) / rate) * 100) / 100;
  }
  // Dollars → whole pounds, the same rounding as the app's sypOf(): whole cents first, then × rate,
  // halves away from zero (24.33 × 150 = 3,649.5 → 3,650 on every screen).
  function usdToSyp(usd, rate) {
    const cents = Math.round(Number(usd || 0) * 100);
    const x = (cents * rate) / 100;
    const n = Math.round(Math.abs(x) + 1e-7);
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
