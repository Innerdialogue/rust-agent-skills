# Standalone HTML Architecture Report Spec

Write the architectural review to a **single self-contained HTML file inside the OS temp directory** so no generated artifact pollutes the repository.

- **Path:** `${TMPDIR:-/tmp}/rust-arch-review-<crate-or-repo>-<YYYYMMDD-HHMMSS>.html` (use `%TEMP%` on Windows).
- **Offline-safe by default:** Inline `<style>` and inline `<svg>` diagrams require no CDN, internet access, or build step. Optional Mermaid CDN markup is listed at the end if the user explicitly wants Mermaid rendering.
- **No app JS, no secrets, no internal credentials.** Keep the HTML static, crisp, and editorial.

## Required Sections

1. **Header:**
   - Crate/workspace name, date, scope analysed (e.g. git hot-spot window or user-selected path), and toolchain note.
   - Compact visual legend: solid box = module, dashed line = seam, red arrow = leakage (`pub` leak / `RefCell` / lock / dependency cycle), dark thick-bordered box = deep module.
2. **Hot-Spot Summary (optional, max 3 lines):**
   - Only if git history was available: top 3–5 churning files/crates or co-change pairs explaining *why* these candidates were chosen.
3. **Candidate Cards** (one `<article>` per candidate):
   - **Title:** Actionable deepening name (e.g. *"Collapse the invoice parsing and pricing pipeline"*).
   - **Badges:**
     - Strength: `Strong` (emerald), `Worth exploring` (amber), or `Speculative` (slate).
     - Dependency category: `in-process`, `local-substitutable`, `ports & adapters`, or `external mock`.
   - **Files / Crates:** Monospaced list of exact paths or crate names.
   - **Before / After Diagram:** Side-by-side two-column SVG or CSS schematic showing the shallowness/leakage and the deepened shape.
   - **Problem:** 1 sentence (what hurts right now).
   - **Solution:** 1 sentence (the deepening move — no final Rust signatures yet).
   - **Wins:** 2–4 short bullets (≤7 words each), grounded in glossary terms (*"locality: invariants stay in one module"*, *"eliminates leaked RefCell borrow panics"*).
   - **ADR Callout (only if load-bearing):** One amber-tinted line noting the conflicting ADR and why friction justifies revisiting it.
4. **Top Recommendation Card:**
   - Single highlighted card naming the #1 candidate to tackle first, one sentence on why (churn × risk × seam clarity), and an anchor link (`#candidate-1`) to its card.

## Minimal Self-Contained HTML Scaffold

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Rust Architecture Review — {{TARGET}}</title>
  <style>
    :root {
      --bg: #f8fafc;
      --card: #ffffff;
      --ink: #0f172a;
      --muted: #475569;
      --border: #cbd5e1;
      --deep: #0f172a;
      --deep-ink: #f8fafc;
      --leak: #dc2626;
      --strong-bg: #dcfce7;
      --strong-ink: #166534;
      --explore-bg: #fef3c7;
      --explore-ink: #92400e;
      --spec-bg: #e2e8f0;
      --spec-ink: #334155;
      --accent: #0f766e;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: ui-sans-serif, system-ui, -apple-system, sans-serif;
      background: var(--bg);
      color: var(--ink);
      line-height: 1.5;
    }
    main { max-width: 1080px; margin: 0 auto; padding: 32px 20px 64px; }
    header { margin-bottom: 28px; border-bottom: 1px solid var(--border); padding-bottom: 16px; }
    h1 { margin: 0 0 6px; font-size: 1.75rem; letter-spacing: -0.02em; }
    .meta { color: var(--muted); font-size: 0.9rem; margin: 0 0 12px; }
    .legend { display: flex; flex-wrap: wrap; gap: 16px; font-size: 0.8rem; color: var(--muted); }
    .legend span { display: inline-flex; align-items: center; gap: 6px; }
    .swatch { display: inline-block; width: 16px; height: 12px; border: 1.5px solid #334155; background: #fff; }
    .swatch.deep { background: var(--deep); border-width: 2px; border-color: var(--deep); }
    .swatch.seam { border-style: dashed; background: transparent; }
    .swatch.leak { width: 18px; height: 0; border: 0; border-top: 2px solid var(--leak); }
    .card {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 20px;
      margin-bottom: 22px;
    }
    .card h2 { margin: 0 0 10px; font-size: 1.2rem; }
    .badges { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 10px; }
    .badge {
      font-size: 0.72rem;
      font-weight: 600;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      padding: 3px 8px;
      border-radius: 999px;
    }
    .badge.strong { background: var(--strong-bg); color: var(--strong-ink); }
    .badge.worth-exploring { background: var(--explore-bg); color: var(--explore-ink); }
    .badge.speculative { background: var(--spec-bg); color: var(--spec-ink); }
    .badge.dep { background: #f1f5f9; color: #334155; border: 1px solid var(--border); }
    .files { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.82rem; color: var(--muted); margin: 0 0 14px; }
    .diagrams { display: grid; grid-template-columns: repeat(auto-fit, minmax(290px, 1fr)); gap: 14px; margin-bottom: 14px; }
    .diag-box { border: 1px solid var(--border); border-radius: 8px; padding: 10px; background: #fcfdff; }
    .diag-label { font-size: 0.72rem; font-weight: 700; text-transform: uppercase; letter-spacing: 0.06em; color: var(--muted); margin: 0 0 6px; }
    .diag-box svg { width: 100%; height: auto; display: block; }
    .summary p { margin: 4px 0; font-size: 0.94rem; }
    .wins { margin: 8px 0 0; padding-left: 18px; font-size: 0.9rem; }
    .adr { margin-top: 12px; padding: 8px 12px; border-left: 3px solid #d97706; background: #fffbeb; color: #92400e; font-size: 0.86rem; }
    .top-rec { border: 2px solid var(--accent); background: #f0fdfa; }
    .top-rec a { color: var(--accent); font-weight: 600; text-decoration: none; }
    .top-rec a:hover { text-decoration: underline; }
    code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.86em; }
  </style>
</head>
<body>
  <main>
    <header>
      <h1>Rust Architecture Review — {{TARGET}}</h1>
      <p class="meta">Date: {{DATE}} · Scope: {{SCOPE}} · Toolchain: {{TOOLCHAIN}}</p>
      <div class="legend">
        <span><i class="swatch"></i> Module / crate</span>
        <span><i class="swatch seam"></i> Seam</span>
        <span><i class="swatch leak"></i> Leakage / coupling</span>
        <span><i class="swatch deep"></i> Deep module</span>
      </div>
    </header>

    <!-- Optional hot-spot note (keep <= 3 lines) -->
    <!-- Candidate cards go here -->
    <article class="card" id="candidate-1">
      <div class="badges">
        <span class="badge strong">Strong</span>
        <span class="badge dep">in-process</span>
      </div>
      <h2>{{CANDIDATE_TITLE}}</h2>
      <p class="files">{{FILES_OR_CRATES}}</p>
      <div class="diagrams">
        <div class="diag-box">
          <p class="diag-label">Before</p>
          <svg viewBox="0 0 360 190" role="img" aria-label="Before architecture">
            <!-- Place inline SVG pattern here -->
          </svg>
        </div>
        <div class="diag-box">
          <p class="diag-label">After (proposed)</p>
          <svg viewBox="0 0 360 190" role="img" aria-label="After architecture">
            <!-- Place inline SVG pattern here -->
          </svg>
        </div>
      </div>
      <div class="summary">
        <p><strong>Problem:</strong> {{ONE_SENTENCE_PROBLEM}}</p>
        <p><strong>Solution:</strong> {{ONE_SENTENCE_SOLUTION}}</p>
      </div>
      <ul class="wins">
        <li>{{GLOSSARY_WIN_1}}</li>
        <li>{{GLOSSARY_WIN_2}}</li>
      </ul>
      <!-- Optional: <div class="adr"><strong>ADR conflict:</strong> {{ADR_REASON}}</div> -->
    </article>

    <section class="card top-rec">
      <h2>Top recommendation</h2>
      <p>Start with <a href="#candidate-1">{{TOP_CANDIDATE_TITLE}}</a> — {{ONE_SENTENCE_WHY}}</p>
    </section>
  </main>
</body>
</html>
```

## Inline SVG Diagram Patterns

Vary the pattern to fit the friction rather than drawing identical boxes everywhere:

### 1. Mass Diagram (Shallow Interface vs. Deep Module)
Two stacked rectangles: top bar = public interface surface; bottom box = hidden implementation.
- **Before:** Tall top bar with many `pub` methods/types, thin bottom box.
- **After:** Narrow top bar (`1–2` entry points), thick dark implementation box hiding private submodules.

```svg
<svg viewBox="0 0 360 170" role="img" aria-label="Deep module mass diagram">
  <rect x="30" y="20" width="300" height="34" rx="4" fill="#e2e8f0" stroke="#0f172a" stroke-width="2"/>
  <text x="180" y="42" text-anchor="middle" font-size="11" font-weight="700" fill="#0f172a">SMALL INTERFACE (1–2 pub fns)</text>
  <rect x="30" y="54" width="300" height="96" rx="4" fill="#0f172a"/>
  <text x="180" y="92" text-anchor="middle" font-size="12" font-weight="700" fill="#f8fafc">DEEP IMPLEMENTATION</text>
  <text x="180" y="116" text-anchor="middle" font-size="10" fill="#cbd5e1">private parse · validate · compute · format</text>
</svg>
```

### 2. Leakage Collapse (`Rc<RefCell<_>>` / `MutexGuard` / Exposed Internals)
- **Before:** Caller arrows pass straight through a dashed seam in red into internal state (`RefCell<HashMap<..>>` or raw fields).
- **After:** Caller arrows terminate at a solid dark interface bar; red leakage arrows disappear; state lives privately behind `&self` / `&mut self`.

```svg
<svg viewBox="0 0 360 170" role="img" aria-label="State leakage before">
  <rect x="16" y="60" width="90" height="50" rx="4" fill="#fff" stroke="#334155" stroke-width="1.5"/>
  <text x="61" y="89" text-anchor="middle" font-size="11" fill="#0f172a">CALLER</text>
  <line x1="150" y1="16" x2="150" y2="154" stroke="#64748b" stroke-dasharray="4 4" stroke-width="1.5"/>
  <rect x="182" y="28" width="156" height="44" rx="4" fill="#fff" stroke="#334155" stroke-width="1.5"/>
  <text x="260" y="54" text-anchor="middle" font-size="10" fill="#0f172a">trait Storage (1 impl)</text>
  <rect x="182" y="96" width="156" height="50" rx="4" fill="#fef2f2" stroke="#dc2626" stroke-width="1.5"/>
  <text x="260" y="125" text-anchor="middle" font-size="10" fill="#991b1b">pub Rc&lt;RefCell&lt;Map&gt;&gt;</text>
  <line x1="106" y1="76" x2="180" y2="50" stroke="#334155" stroke-width="1.5"/>
  <line x1="106" y1="96" x2="180" y2="120" stroke="#dc2626" stroke-width="2"/>
  <text x="148" y="138" text-anchor="middle" font-size="9" font-weight="700" fill="#dc2626">LEAK</text>
</svg>
```

### 3. Cross-Section (Layered Pass-Through Collapse)
- **Before:** 4 thin horizontal bands (`handler` → `service` → `adapter` → `repo`) each forwarding fields unchanged.
- **After:** 1 thick dark band containing the real rules and invariants.

### 4. Optional Mermaid Snippet (Only If Viewer Supports CDN/Mermaid)
If the user explicitly asks for Mermaid graphs instead of inline SVG, wrap a `flowchart LR` block using `classDef leak stroke:#dc2626,stroke-width:2px;` and `classDef deep fill:#0f172a,color:#f8fafc,stroke:#0f172a;`. Keep inline SVG as the default so the file renders identically with zero network access.

## Style Check Before Delivering

- Zero external network dependencies required by default.
- Every diagram is readable side-by-side without horizontal scrolling.
- No final Rust function signatures proposed yet.
- Exact glossary terms used (**module**, **interface**, **implementation**, **depth**, **shallow**, **seam**, **adapter**, **leverage**, **locality**).
- File saved under OS temp dir, not inside the user's repository.
