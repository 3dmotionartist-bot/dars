// 20 Dec 2026 (item 11): CSV files for the accountant, shared by the dashboard (window.DarsCsv) and the tests (node).
(function (root) {
  // A cell that starts with = + - @ (or a tab / return) could run as a formula in Excel: it gets a leading '.
  function cell(v) {
    if (v === null || v === undefined) return "";
    let s = typeof v === "object" ? JSON.stringify(v) : String(v);
    if (/^[=+\-@\t\r]/.test(s) && !/^-?\d+(\.\d+)?$/.test(s)) s = "'" + s;
    return /[",\r\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
  }
  // Columns: every key of every row, in first-seen order. With a pound rate, each *_usd column gets a *_syp twin
  // (at that rate) and a usd_to_syp column says which rate was used. A BOM first, so Excel reads Arabic names.
  function toCsv(rows, rate) {
    const cols = [];
    for (const r of rows || []) for (const k of Object.keys(r)) if (!cols.includes(k)) cols.push(k);
    const out = [];
    const head = [];
    for (const c of cols) { head.push(c); if (rate > 0 && /_usd$/.test(c)) head.push(c.replace(/_usd$/, "_syp")); }
    if (rate > 0) head.push("usd_to_syp");
    out.push(head.map(cell).join(","));
    for (const r of rows || []) {
      const line = [];
      for (const c of cols) {
        line.push(cell(r[c]));
        if (rate > 0 && /_usd$/.test(c)) line.push(r[c] === null || r[c] === undefined || r[c] === "" ? "" : String(Math.round(Number(r[c]) * rate)));
      }
      if (rate > 0) line.push(String(rate));
      out.push(line.join(","));
    }
    return "\ufeff" + out.join("\r\n") + "\r\n";
  }
  function fileName(kind, month) { return "dars-" + kind + "-" + String(month).slice(0, 7) + ".csv"; }
  const api = { toCsv, fileName, cell };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else root.DarsCsv = api;
})(typeof window !== "undefined" ? window : globalThis);
