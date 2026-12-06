// Admin → Payments, Admin → Payment links, and the money card on a video
// course's details. Ported from the MedBank app (2026-12-06):
//   - Payments: lib/features/course_terms (end-of-course reports, InstaPay
//     settings, payments in full or in part, discounts, screenshots).
//   - Payment links: lib/features/admin/presentation/payment_links and
//     data/models/admin_payment_links.dart (the insight rules, unchanged).
//   - Course card: sales mode, price per used coupon, End of course.
// Server: migrations 20261204150000_course_end_of_term,
// 20261204170000_instapay_username_and_qr, 20261204200000_course_term_payment_proofs,
// 20261205090000_end_course_back_to_draft, 20261206120000_course_orders and
// 20261206210000_admin_payment_links_overview (all applied from the app repo).
// Every write is an admin-only RPC or an RLS-guarded table write that the
// database re-checks; nothing here decides access.
//
// Loaded before main.js as a support script. Top-level code only defines
// things: every call into main.js (escapeHtml, toast, getSupabaseAuthClient,
// renderAdminPageHeader, appEl) happens at run time, after main.js has loaded.
/* global escapeHtml, toast, getSupabaseAuthClient, renderAdminPageHeader, renderAdminIconButton, appEl */

const PAYMENT_PROOF_BUCKET = "payment-proofs";
const COURSE_ORDER_REVIEW_WINDOW_MS = 72 * 3600 * 1000;
const TERM_REPORT_COLUMNS = "id,course_id,owner_id,term_number,course_name,term_started_at,"
  + "ended_at,stats,coupons_used,coupon_price,currency,amount_due,"
  + "amount_received,instapay_link,instapay_username,instapay_qr,"
  + "payment_status,discount_amount,discount_kind,discount_value,discount_note,"
  + "payments:course_term_payments(id,report_id,amount,note,recorded_at),"
  + "proofs:course_term_payment_proofs(id,report_id,amount,image_path,note,status,submitted_at,review_note,reviewed_at)";
const TERM_REPORT_ADMIN_COLUMNS = `${TERM_REPORT_COLUMNS},owner:profiles!course_term_reports_owner_id_fkey(full_name)`;

// ── Small shared helpers ────────────────────────────────────────────────────

function apEsc(value) {
  return escapeHtml(String(value ?? ""));
}

function apNum(value) {
  const n = Number(value);
  return Number.isFinite(n) ? n : 0;
}

// "1,250 EGP", or "1,250.50 EGP" when there are piastres.
function apMoney(amount, currency = "EGP") {
  const value = apNum(amount);
  const whole = Math.abs(value - Math.round(value)) < 0.005;
  const text = new Intl.NumberFormat("en", {
    minimumFractionDigits: whole ? 0 : 2,
    maximumFractionDigits: whole ? 0 : 2,
  }).format(value);
  return `${text} ${currency || "EGP"}`;
}

function apDate(value, withTime = false) {
  const date = value ? new Date(value) : null;
  if (!date || Number.isNaN(date.getTime())) return "—";
  return date.toLocaleString("en-GB", withTime
    ? { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }
    : { day: "numeric", month: "short", year: "numeric" });
}

// "45 min", "6 h", "2 d", as the app shows a duration.
function apDuration(ms) {
  if (ms === null || ms === undefined || !Number.isFinite(ms)) return "—";
  const minutes = Math.max(0, Math.round(ms / 60000));
  if (minutes < 60) return `${minutes} min`;
  const hours = Math.round(minutes / 60);
  if (hours < 48) return `${hours} h`;
  return `${Math.round(hours / 24)} d`;
}

function apPlural(count, one, many) {
  return count === 1 ? one : many.replace("{count}", String(count));
}

// Parses a typed price ("50", "50.5", "1,000"); null if it is not a
// non-negative number. Same rule as the app's parsePrice.
function apParsePrice(raw) {
  const text = String(raw ?? "").trim().replace(/,/g, "");
  if (!text) return null;
  const value = Number(text);
  if (!Number.isFinite(value) || value < 0) return null;
  return Math.round(value * 100) / 100;
}

function apErrorText(error, fallback = "Something went wrong.") {
  const message = String(error?.message || "").trim();
  const known = {
    UNAUTHORIZED: "Your admin account does not include the area needed for this.",
    AMOUNT_TOO_LARGE: "That is more than what is still owed.",
    NOTHING_OWED: "Nothing is owed on this report.",
    REPORT_NOT_FOUND: "This report isn't available.",
    PROOF_NOT_PENDING: "This screenshot was already handled.",
    REASON_REQUIRED: "Write a reason the lecturer can read.",
  };
  for (const [code, text] of Object.entries(known)) {
    if (message.includes(code)) return text;
  }
  if (String(error?.code || "") === "42501") return known.UNAUTHORIZED;
  return message || fallback;
}

function apStatusPill(status) {
  const labels = { unpaid: "Unpaid", partial: "Partly paid", paid: "Paid", underReview: "Under review" };
  return `<span class="ap-pill is-${apEsc(status)}">${apEsc(labels[status] || status)}</span>`;
}

// ── A small modal, so a form never re-renders the page behind it ───────────

// Opens a <dialog>. `body` is HTML; `actions` are [{ label, value, kind }].
// Resolves with { value, form } (value null when closed). `validate(value,
// form)` may return an error string, which keeps the dialog open.
function apModal({ title, subtitle = "", body = "", actions = [], validate = null, wide = false, onOpen = null }) {
  return new Promise((resolve) => {
    const dialog = document.createElement("dialog");
    dialog.className = `ap-modal${wide ? " is-wide" : ""}`;
    dialog.innerHTML = `
      <form method="dialog" class="ap-modal-form" novalidate>
        <header class="ap-modal-head">
          <div>
            <h3>${apEsc(title)}</h3>
            ${subtitle ? `<p class="subtle">${apEsc(subtitle)}</p>` : ""}
          </div>
          <button type="button" class="ap-modal-x" data-ap-close aria-label="Close">×</button>
        </header>
        <div class="ap-modal-body">${body}</div>
        <p class="form-error ap-modal-error" hidden></p>
        ${actions.length ? `<footer class="ap-modal-actions">${actions.map((action) => `
          <button type="submit" class="btn ${action.kind === "primary" ? "primary" : action.kind === "danger" ? "danger" : "ghost"}" value="${apEsc(action.value)}">${apEsc(action.label)}</button>
        `).join("")}</footer>` : ""}
      </form>
    `;
    document.body.appendChild(dialog);
    const form = dialog.querySelector("form");
    const errorEl = dialog.querySelector(".ap-modal-error");
    let settled = false;
    const finish = (value) => {
      if (settled) return;
      settled = true;
      dialog.close();
      dialog.remove();
      resolve({ value, form });
    };
    dialog.querySelector("[data-ap-close]").addEventListener("click", () => finish(null));
    dialog.addEventListener("cancel", (event) => {
      event.preventDefault();
      finish(null);
    });
    dialog.addEventListener("click", (event) => {
      if (event.target === dialog) finish(null);
    });
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const value = event.submitter?.value ?? null;
      if (value && value !== "cancel" && typeof validate === "function") {
        const problem = validate(value, form);
        if (problem) {
          errorEl.textContent = problem;
          errorEl.hidden = false;
          return;
        }
      }
      finish(value === "cancel" ? null : value);
    });
    dialog.showModal();
    if (typeof onOpen === "function") onOpen(dialog, form);
  });
}

async function apConfirm(title, message, confirmLabel, danger = false) {
  const { value } = await apModal({
    title,
    body: `<p>${apEsc(message)}</p>`,
    actions: [
      { label: "Cancel", value: "cancel" },
      { label: confirmLabel, value: "ok", kind: danger ? "danger" : "primary" },
    ],
  });
  return value === "ok";
}

async function apShowScreenshot(path) {
  const client = getSupabaseAuthClient();
  if (!client || !path) return;
  const { data, error } = await client.storage.from(PAYMENT_PROOF_BUCKET).createSignedUrl(path, 60 * 30);
  if (error || !data?.signedUrl) {
    toast(apErrorText(error, "Could not open the screenshot."));
    return;
  }
  await apModal({
    title: "Payment screenshot",
    wide: true,
    body: `<a href="${apEsc(data.signedUrl)}" target="_blank" rel="noopener"><img class="ap-proof-image" src="${apEsc(data.signedUrl)}" alt="Payment screenshot" /></a>
      <p class="subtle">Opens full size in a new tab when clicked.</p>`,
  });
}

// ── Reports: what the app's CourseTermReport works out ──────────────────────

function apReport(row) {
  const report = { ...row };
  report.amountDue = apNum(row.amount_due);
  report.amountReceived = apNum(row.amount_received);
  report.discountAmount = apNum(row.discount_amount);
  report.currency = row.currency || "EGP";
  report.amountOwed = Math.max(0, report.amountDue - report.discountAmount);
  report.amountRemaining = Math.max(0, report.amountOwed - report.amountReceived);
  report.status = row.payment_status || "unpaid";
  report.isSettled = report.status === "paid";
  report.stats = row.stats && typeof row.stats === "object" ? row.stats : {};
  report.payments = [...(row.payments || [])].sort((a, b) => String(b.recorded_at).localeCompare(String(a.recorded_at)));
  report.proofs = [...(row.proofs || [])].sort((a, b) => String(b.submitted_at).localeCompare(String(a.submitted_at)));
  report.pendingProof = report.proofs.find((proof) => proof.status === "pending") || null;
  report.ownerName = String(row.owner?.full_name || "").trim();
  return report;
}

// "12 used coupons × 50 EGP", with link payments when there are any.
function apBreakdown(report) {
  const used = apNum(report.coupons_used);
  const payments = apNum(report.stats?.orders_approved);
  const price = apMoney(report.coupon_price, report.currency);
  return payments > 0
    ? `${used} used coupons + ${payments} approved payments × ${price}`
    : `${used} used coupons × ${price}`;
}

// ── Payments page ───────────────────────────────────────────────────────────

const adminPaymentsPage = {
  reports: null,
  proofs: [],
  settings: null,
  error: "",
  loading: false,
  loadedAt: 0,
  busy: false,
  status: "",
};

function renderAdminPaymentsSection() {
  const header = renderAdminPageHeader({
    id: "payments",
    title: "Payments",
    actions: renderAdminIconButton({ icon: "settings", label: "Payment settings", attrs: `data-ap-act="payments-settings"` })
      + renderAdminIconButton({ icon: "refresh", label: "Refresh", attrs: `data-ap-act="payments-refresh"` }),
    notes: [
      "Every time a course is ended for the term, its report lands here with the amount the lecturer owes (used coupons × price per coupon).",
      "Open a report to mark the money as received, in full or in part, or to give a discount.",
      "Lecturers who paid with InstaPay send a screenshot: check the transfer in your InstaPay app, then confirm it or send it back.",
      "Set the default price per used coupon and the InstaPay details with the gear. A course can have its own price on its details. Changes apply to new reports only.",
    ],
  });
  return `
    <section class="card admin-section" id="admin-payments-section">
      ${header}
      <p class="subtle">End-of-course reports and what each lecturer has paid.</p>
      <div data-ap-payments-body aria-live="polite">${renderAdminPaymentsBody()}</div>
    </section>
  `;
}

function renderAdminPaymentsBody() {
  const page = adminPaymentsPage;
  if (page.error && !page.reports) {
    return `<p class="subtle">${apEsc(page.error)}</p><button class="btn ghost admin-btn-sm" type="button" data-ap-act="payments-refresh">Try again</button>`;
  }
  if (!page.reports) {
    return `<p class="subtle">Loading…</p>`;
  }
  const all = page.reports;
  const shown = page.status ? all.filter((report) => report.status === page.status) : all;
  let totals = "";
  if (all.length) {
    // Reports differ in currency only if it changed between terms; the totals
    // use the newest report's, like the app.
    const currency = all[0].currency;
    const same = all.filter((report) => report.currency === currency);
    const outstanding = same.reduce((sum, report) => sum + report.amountRemaining, 0);
    const received = same.reduce((sum, report) => sum + report.amountReceived, 0);
    const waiting = all.filter((report) => !report.isSettled).length;
    totals = `<div class="ap-tiles">
      <div class="ap-tile is-danger"><b>${apEsc(apMoney(outstanding, currency))}</b><span>Outstanding</span></div>
      <div class="ap-tile is-success"><b>${apEsc(apMoney(received, currency))}</b><span>Received</span></div>
      <div class="ap-tile"><b>${waiting}</b><span>Awaiting payment</span></div>
    </div>`;
  }
  const proofs = page.proofs.length ? `
    <section class="ap-block">
      <h4>${apPlural(page.proofs.length, "1 screenshot to confirm", "{count} screenshots to confirm")}</h4>
      <p class="subtle">Lecturers sent these after paying with InstaPay. Check each transfer in your InstaPay app, then confirm it.</p>
      ${page.proofs.map((proof) => renderApProofCard(proof, true)).join("")}
    </section>` : "";
  const chips = [["", "All"], ["unpaid", "Unpaid"], ["partial", "Partly paid"], ["paid", "Paid"]]
    .map(([value, label]) => `<button type="button" class="ap-chip${page.status === value ? " is-active" : ""}" data-ap-act="payments-filter" data-status="${value}">${label}</button>`)
    .join("");
  const rows = shown.length
    ? shown.map((report) => `
      <button type="button" class="ap-row" data-ap-act="payments-open" data-report-id="${apEsc(report.id)}">
        <span class="ap-row-main">
          <b>${apEsc(report.course_name)}</b>
          <small class="subtle">Term ${apNum(report.term_number) || 1} · ended ${apEsc(apDate(report.ended_at))}${report.ownerName ? ` · ${apEsc(report.ownerName)}` : ""}</small>
        </span>
        <span class="ap-row-side">
          ${report.pendingProof && !report.isSettled ? apStatusPill("underReview") : apStatusPill(report.status)}
          <small>${report.isSettled ? apEsc(apMoney(report.amountReceived, report.currency)) : `${apEsc(apMoney(report.amountRemaining, report.currency))} to pay`}</small>
        </span>
      </button>`).join("")
    : `<div class="ap-empty"><b>No reports yet</b><p class="subtle">Reports appear here when a course is ended from its details (Video Courses → a course → Details → End of course).</p></div>`;
  return `${totals}${proofs}<div class="ap-chips">${chips}</div><div class="ap-list">${rows}</div>`;
}

function renderApProofCard(proof, showCourse) {
  const report = proof.report ? apReport(proof.report) : null;
  const currency = report?.currency || "EGP";
  return `
    <div class="ap-proof" data-proof-id="${apEsc(proof.id)}">
      <div class="ap-proof-text">
        ${showCourse && report ? `<b>${apEsc(report.course_name)} · Term ${apNum(report.term_number) || 1}</b>` : ""}
        ${report?.ownerName ? `<small class="subtle">Lecturer: ${apEsc(report.ownerName)}</small>` : ""}
        <span>${apEsc(apMoney(proof.amount, currency))} · Sent ${apEsc(apDate(proof.submitted_at, true))}</span>
        ${proof.note ? `<small>“${apEsc(proof.note)}”</small>` : ""}
      </div>
      <div class="ap-proof-actions">
        <button type="button" class="btn ghost admin-btn-sm" data-ap-act="proof-view" data-path="${apEsc(proof.image_path)}">View screenshot</button>
        ${showCourse && report ? `<button type="button" class="btn ghost admin-btn-sm" data-ap-act="payments-open" data-report-id="${apEsc(report.id)}">Open report</button>` : ""}
        <button type="button" class="btn ghost admin-btn-sm" data-ap-act="proof-reject" data-proof-id="${apEsc(proof.id)}">Send back</button>
        <button type="button" class="btn primary admin-btn-sm" data-ap-act="proof-confirm" data-proof-id="${apEsc(proof.id)}">Confirm ${apEsc(apMoney(proof.amount, currency))}</button>
      </div>
    </div>
  `;
}

function paintAdminPayments() {
  const body = appEl?.querySelector("[data-ap-payments-body]");
  if (body) body.innerHTML = renderAdminPaymentsBody();
}

async function loadAdminPayments() {
  const page = adminPaymentsPage;
  const client = getSupabaseAuthClient();
  if (page.loading) return;
  if (!client) {
    page.error = "Supabase is not connected.";
    paintAdminPayments();
    return;
  }
  page.loading = true;
  try {
    const [reports, proofs, settings] = await Promise.all([
      client.from("course_term_reports").select(TERM_REPORT_ADMIN_COLUMNS).order("ended_at", { ascending: false }).limit(500),
      client.from("course_term_payment_proofs")
        .select(`id,report_id,amount,image_path,note,status,submitted_at,review_note,reviewed_at,report:course_term_reports(${TERM_REPORT_ADMIN_COLUMNS})`)
        .eq("status", "pending").order("submitted_at").limit(200),
      client.from("course_billing_settings").select("default_coupon_price,currency,instapay_link,instapay_username,instapay_qr").maybeSingle(),
    ]);
    const failed = [reports, proofs, settings].find((result) => result.error);
    if (failed) throw failed.error;
    page.reports = (reports.data || []).map(apReport);
    page.proofs = proofs.data || [];
    page.settings = settings.data || { default_coupon_price: 0, currency: "EGP" };
    page.error = "";
    page.loadedAt = Date.now();
  } catch (error) {
    page.error = apErrorText(error, "Could not load the payments.");
  } finally {
    page.loading = false;
  }
  paintAdminPayments();
}

// Runs one write, shows the result, and re-reads the page.
async function apRun(action, success) {
  const page = adminPaymentsPage;
  if (page.busy) return false;
  page.busy = true;
  let ok = true;
  try {
    const result = await action(getSupabaseAuthClient());
    if (result?.error) throw result.error;
    toast(success);
  } catch (error) {
    ok = false;
    toast(apErrorText(error));
  } finally {
    page.busy = false;
  }
  page.loadedAt = 0;
  await loadAdminPayments();
  return ok;
}

// Discount fields, shared by Mark as paid, Discount and Confirm screenshot.
function renderApDiscountFields(report) {
  const kind = report.discount_kind || "none";
  const value = report.discount_value ?? "";
  return `
    <fieldset class="ap-fieldset" data-ap-discount data-due="${report.amountDue}" data-received="${report.amountReceived}" data-currency="${apEsc(report.currency)}">
      <legend>Discount</legend>
      <div class="ap-chips">
        <label class="ap-chip-radio"><input type="radio" name="discount_kind" value="none" ${kind === "none" ? "checked" : ""}/> None</label>
        <label class="ap-chip-radio"><input type="radio" name="discount_kind" value="amount" ${kind === "amount" ? "checked" : ""}/> Amount</label>
        <label class="ap-chip-radio"><input type="radio" name="discount_kind" value="percent" ${kind === "percent" ? "checked" : ""}/> Percent</label>
      </div>
      <label data-ap-discount-value ${kind === "none" ? "hidden" : ""}>
        <span data-ap-discount-label>${kind === "percent" ? "Discount percent" : "Discount amount"}</span>
        <input name="discount_value" inputmode="decimal" value="${apEsc(value)}" />
      </label>
      <label data-ap-discount-note ${kind === "none" ? "hidden" : ""}>Reason for the discount (optional)
        <input name="discount_note" value="${apEsc(report.discount_note || "")}" maxlength="300" />
      </label>
      <p class="ap-discount-sum" data-ap-discount-sum></p>
    </fieldset>
  `;
}

function apReadDiscount(form, report) {
  const kind = form.querySelector("input[name='discount_kind']:checked")?.value || "none";
  if (kind === "none") return { kind: "none", value: null, note: null, amount: 0 };
  const value = apParsePrice(form.elements.discount_value?.value);
  const note = String(form.elements.discount_note?.value || "").trim() || null;
  if (value === null) return { error: kind === "percent" ? "Enter a percent from 0 to 100." : `Enter an amount up to ${apMoney(report.amountDue, report.currency)}.` };
  if (kind === "percent" && value > 100) return { error: "Enter a percent from 0 to 100." };
  if (kind === "amount" && value > report.amountDue) return { error: `Enter an amount up to ${apMoney(report.amountDue, report.currency)}.` };
  const amount = kind === "percent" ? Math.round(report.amountDue * value) / 100 : value;
  return { kind, value, note, amount };
}

function apWireDiscount(dialog, form, report) {
  const update = () => {
    const kind = form.querySelector("input[name='discount_kind']:checked")?.value || "none";
    dialog.querySelector("[data-ap-discount-value]").hidden = kind === "none";
    dialog.querySelector("[data-ap-discount-note]").hidden = kind === "none";
    dialog.querySelector("[data-ap-discount-label]").textContent = kind === "percent" ? "Discount percent" : "Discount amount";
    const discount = apReadDiscount(form, report);
    const sum = dialog.querySelector("[data-ap-discount-sum]");
    if (discount.error) {
      sum.textContent = "";
      return;
    }
    const owed = Math.max(0, report.amountDue - discount.amount);
    const still = Math.max(0, owed - report.amountReceived);
    sum.innerHTML = `Still to pay: <b>${apEsc(apMoney(still, report.currency))}</b>`;
  };
  form.addEventListener("input", update);
  form.addEventListener("change", update);
  update();
}

function apDiscountParams(discount) {
  return {
    p_discount_kind: discount.kind,
    p_discount_value: discount.kind === "none" ? null : discount.value,
    p_discount_note: discount.kind === "none" ? null : discount.note,
  };
}

async function apMarkPaid(report) {
  const { value, form } = await apModal({
    title: "Mark as paid",
    subtitle: `${report.course_name} · Term ${apNum(report.term_number) || 1}`,
    body: `${renderApDiscountFields(report)}
      <label>Note (optional)<input name="note" maxlength="300" /></label>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Mark as paid", value: "ok", kind: "primary" }],
    validate: (_value, f) => apReadDiscount(f, report).error || "",
    onOpen: (dialog, f) => apWireDiscount(dialog, f, report),
  });
  if (value !== "ok") return;
  const discount = apReadDiscount(form, report);
  const note = String(form.elements.note.value || "").trim() || null;
  await apRun((client) => client.rpc("admin_record_course_term_payment", {
    p_report_id: report.id, p_amount: null, p_note: note, ...apDiscountParams(discount),
  }), "Payment recorded. The lecturer was notified.");
}

async function apSetDiscount(report) {
  const { value, form } = await apModal({
    title: "Discount",
    subtitle: `${report.course_name} · Term ${apNum(report.term_number) || 1}`,
    body: renderApDiscountFields(report),
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Save discount", value: "ok", kind: "primary" }],
    validate: (_value, f) => apReadDiscount(f, report).error || "",
    onOpen: (dialog, f) => apWireDiscount(dialog, f, report),
  });
  if (value !== "ok") return;
  const discount = apReadDiscount(form, report);
  await apRun((client) => client.rpc("admin_set_course_term_discount", {
    p_report_id: report.id,
    p_kind: discount.kind,
    p_value: discount.kind === "none" ? null : discount.value,
    p_note: discount.kind === "none" ? null : discount.note,
  }), "Discount saved. The lecturer sees it on the report.");
}

async function apRecordPart(report) {
  const { value, form } = await apModal({
    title: "Part received",
    subtitle: `Up to ${apMoney(report.amountRemaining, report.currency)}`,
    body: `<label>Amount received<input name="amount" inputmode="decimal" required /></label>
      <label>Note (optional)<input name="note" maxlength="300" /></label>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Record", value: "ok", kind: "primary" }],
    validate: (_value, f) => {
      const amount = apParsePrice(f.elements.amount.value);
      return amount === null || amount <= 0 || amount > report.amountRemaining
        ? "Enter an amount above 0 and no more than what is owed." : "";
    },
  });
  if (value !== "ok") return;
  const amount = apParsePrice(form.elements.amount.value);
  const note = String(form.elements.note.value || "").trim() || null;
  await apRun((client) => client.rpc("admin_record_course_term_payment", {
    p_report_id: report.id, p_amount: amount, p_note: note,
  }), "Payment recorded. The lecturer was notified.");
}

async function apDeletePayment(paymentId) {
  const ok = await apConfirm("Remove payment", "Remove this payment? What was received goes down by its amount.", "Remove payment", true);
  if (!ok) return;
  await apRun((client) => client.rpc("admin_delete_course_term_payment", { p_payment_id: paymentId }), "Payment removed.");
}

function apFindProof(proofId) {
  const fromQueue = adminPaymentsPage.proofs.find((proof) => proof.id === proofId);
  if (fromQueue) return fromQueue;
  for (const report of adminPaymentsPage.reports || []) {
    const proof = report.proofs.find((entry) => entry.id === proofId);
    if (proof) return { ...proof, report };
  }
  return null;
}

async function apConfirmProof(proofId) {
  const proof = apFindProof(proofId);
  if (!proof?.report) return;
  const report = apReport(proof.report);
  const { value, form } = await apModal({
    title: "Confirm this payment",
    subtitle: `${report.course_name} · Term ${apNum(report.term_number) || 1}`,
    body: `<p>Amount due: <b>${apEsc(apMoney(report.amountOwed, report.currency))}</b> · Received: <b>${apEsc(apMoney(report.amountReceived, report.currency))}</b></p>
      <label>Amount received<input name="amount" inputmode="decimal" value="${apEsc(apNum(proof.amount))}" required /></label>
      ${renderApDiscountFields(report)}
      <label>Note (optional)<input name="note" maxlength="300" /></label>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Confirm", value: "ok", kind: "primary" }],
    validate: (_value, f) => {
      const amount = apParsePrice(f.elements.amount.value);
      if (amount === null || amount <= 0) return "Enter an amount above 0 and no more than what is owed.";
      return apReadDiscount(f, report).error || "";
    },
    onOpen: (dialog, f) => apWireDiscount(dialog, f, report),
  });
  if (value !== "ok") return;
  const discount = apReadDiscount(form, report);
  await apRun((client) => client.rpc("admin_review_course_term_payment_proof", {
    p_proof_id: proof.id,
    p_approve: true,
    p_amount: apParsePrice(form.elements.amount.value),
    p_note: String(form.elements.note.value || "").trim() || null,
    ...apDiscountParams(discount),
  }), "Payment confirmed. The lecturer was notified.");
}

async function apRejectProof(proofId) {
  const { value, form } = await apModal({
    title: "Send this screenshot back?",
    body: `<label>Reason (the lecturer sees it)<textarea name="reason" rows="3" maxlength="500" required></textarea></label>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Send back", value: "ok", kind: "danger" }],
    validate: (_value, f) => (String(f.elements.reason.value || "").trim() ? "" : "Write a reason the lecturer can read."),
  });
  if (value !== "ok") return;
  await apRun((client) => client.rpc("admin_review_course_term_payment_proof", {
    p_proof_id: proofId,
    p_approve: false,
    p_note: String(form.elements.reason.value || "").trim(),
  }), "Sent back. The lecturer was notified.");
}

function renderApReportDetail(report) {
  const s = report.stats || {};
  const stat = (value, label) => `<div class="ap-tile"><b>${apEsc(value)}</b><span>${apEsc(label)}</span></div>`;
  const hours = apNum(s.watched_seconds) / 3600;
  const ordersApproved = apNum(s.orders_approved);
  const payments = report.payments.length
    ? report.payments.map((payment) => `
      <li class="ap-payment">
        <span><b>${apEsc(apMoney(payment.amount, report.currency))}</b> · ${apEsc(apDate(payment.recorded_at, true))}${payment.note ? ` · ${apEsc(payment.note)}` : ""}</span>
        <button type="button" class="btn ghost admin-btn-sm" data-ap-act="payment-delete" data-payment-id="${apEsc(payment.id)}">Remove payment</button>
      </li>`).join("")
    : `<li class="subtle">No payments recorded yet.</li>`;
  const students = apNum(s.students_removed || s.students);
  const stopped = apNum(s.coupons_stopped);
  const draft = s.back_to_draft === true;
  return `
    ${report.pendingProof && !report.isSettled ? `<section class="ap-block"><h4>Screenshot to confirm</h4>${renderApProofCard({ ...report.pendingProof, report }, false)}</section>` : ""}
    <div class="ap-report-head">${report.pendingProof && !report.isSettled ? apStatusPill("underReview") : apStatusPill(report.status)}
      <span class="subtle">Term ${apNum(report.term_number) || 1} · ended ${apEsc(apDate(report.ended_at))}${report.ownerName ? ` · Lecturer: ${apEsc(report.ownerName)}` : ""}</span></div>
    <section class="ap-block">
      <h4>This term's numbers</h4>
      <div class="ap-tiles">
        ${stat(apNum(s.students), "Students")}
        ${stat(apNum(report.coupons_used), "Coupons used")}
        ${stat(apNum(s.coupons_generated), "Coupons made")}
        ${stat(stopped, "Unused coupons stopped")}
        ${ordersApproved ? stat(ordersApproved, "Payments approved") : ""}
        ${stat(hours.toFixed(hours < 10 ? 1 : 0), "Hours watched")}
        ${stat(apNum(s.lessons_completed), "Lessons completed")}
      </div>
    </section>
    <section class="ap-block">
      <h4>Amount due</h4>
      <dl class="ap-facts">
        <dt>${apEsc(apBreakdown(report))}</dt><dd>${apEsc(apMoney(report.amountDue, report.currency))}</dd>
        ${report.discountAmount > 0 ? `<dt>${report.discount_kind === "percent" ? `Discount (${apEsc(apNum(report.discount_value))}%)` : "Discount"}${report.discount_note ? ` · ${apEsc(report.discount_note)}` : ""}</dt><dd>− ${apEsc(apMoney(report.discountAmount, report.currency))}</dd>` : ""}
        <dt>Received</dt><dd>${apEsc(apMoney(report.amountReceived, report.currency))}</dd>
        <dt><b>Still to pay</b></dt><dd><b>${apEsc(apMoney(report.amountRemaining, report.currency))}</b></dd>
      </dl>
      ${report.isSettled
        ? `<p class="ap-settled">✓ Paid in full.</p>`
        : `<div class="ap-actions">
            <button type="button" class="btn primary" data-ap-act="report-paid">Mark as paid</button>
            <button type="button" class="btn ghost" data-ap-act="report-part">Record a part</button>
            <button type="button" class="btn ghost" data-ap-act="report-discount">Discount</button>
          </div>`}
    </section>
    <section class="ap-block">
      <h4>Payments</h4>
      <ul class="ap-payments">${payments}</ul>
    </section>
    <section class="ap-block">
      <h4>What ending the course did</h4>
      <ul class="ap-done">
        <li>${draft ? "The course is a draft again" : "The course was unpublished"}</li>
        <li>${students === 0 ? "No students had access" : apPlural(students, "1 student no longer has access", "{count} students no longer have access")}</li>
        <li>${stopped === 0 ? "No unused coupons to stop" : apPlural(stopped, "1 unused coupon was stopped", "{count} unused coupons were stopped")}</li>
      </ul>
    </section>
    <div class="ap-actions"><button type="button" class="btn ghost" data-ap-act="report-pdf">Download PDF: statistics and bill</button></div>
  `;
}

// One report in a dialog. Every action closes it, writes, and opens it again
// with fresh numbers.
async function apOpenReport(reportId) {
  for (;;) {
    const report = (adminPaymentsPage.reports || []).find((entry) => entry.id === reportId);
    if (!report) {
      toast("This report isn't available.");
      return;
    }
    let chosen = null;
    await apModal({
      title: report.course_name,
      wide: true,
      body: renderApReportDetail(report),
      onOpen: (dialog) => {
        dialog.addEventListener("click", (event) => {
          const button = event.target.closest("[data-ap-act]");
          if (!button) return;
          chosen = { act: button.getAttribute("data-ap-act"), button };
          if (chosen.act === "proof-view") {
            chosen = null;
            apShowScreenshot(button.getAttribute("data-path"));
            return;
          }
          if (chosen.act === "report-pdf") {
            chosen = null;
            apPrintReport(report);
            return;
          }
          dialog.querySelector("[data-ap-close]").click();
        });
      },
    });
    if (!chosen) return;
    const { act, button } = chosen;
    if (act === "report-paid") await apMarkPaid(report);
    else if (act === "report-part") await apRecordPart(report);
    else if (act === "report-discount") await apSetDiscount(report);
    else if (act === "payment-delete") await apDeletePayment(button.getAttribute("data-payment-id"));
    else if (act === "proof-confirm") await apConfirmProof(button.getAttribute("data-proof-id"));
    else if (act === "proof-reject") await apRejectProof(button.getAttribute("data-proof-id"));
    else return;
  }
}

// The report as a printable page: the statistics, then the bill. The browser's
// own "Save as PDF" makes the file, so Arabic text is joined correctly.
function apPrintReport(report) {
  const win = window.open("", "_blank");
  if (!win) {
    toast("Allow pop-ups for this site to download the PDF.");
    return;
  }
  const s = report.stats || {};
  const row = (label, value) => `<tr><td>${apEsc(label)}</td><td>${apEsc(value)}</td></tr>`;
  const payments = report.payments.map((p) => row(apDate(p.recorded_at), apMoney(p.amount, report.currency))).join("")
    || `<tr><td colspan="2">No payments recorded yet.</td></tr>`;
  const payTo = [
    report.instapay_username ? `InstaPay: ${/^\+?[0-9]{8,15}$/.test(report.instapay_username) ? report.instapay_username : `${report.instapay_username}@instapay`}` : "",
    report.instapay_link ? `Link: ${report.instapay_link}` : "",
  ].filter(Boolean).map((line) => `<p>${apEsc(line)}</p>`).join("");
  win.document.write(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>${apEsc(report.course_name)} · Term ${apNum(report.term_number) || 1}</title>
    <style>
      body{font-family:Figtree,system-ui,sans-serif;color:#102a43;margin:32px;}
      h1{color:#177e89;margin:0 0 4px;} h2{margin-top:28px;border-bottom:2px solid #cdeaed;padding-bottom:4px;}
      table{width:100%;border-collapse:collapse;} td{padding:6px 4px;border-bottom:1px solid #d5dee5;} td:last-child{text-align:right;font-weight:600;}
      .total td{font-size:1.15em;color:#177e89;} .page{page-break-after:always;} .muted{color:#486581;}
    </style></head><body>
    <div class="page">
      <h1>${apEsc(report.course_name)}</h1>
      <p class="muted">Term ${apNum(report.term_number) || 1} · ended ${apEsc(apDate(report.ended_at))}${report.ownerName ? ` · ${apEsc(report.ownerName)}` : ""}</p>
      <h2>This term's numbers</h2>
      <table>
        ${row("Students", apNum(s.students))}
        ${row("Coupons made", apNum(s.coupons_generated))}
        ${row("Coupons used", apNum(report.coupons_used))}
        ${row("Unused coupons stopped", apNum(s.coupons_stopped))}
        ${apNum(s.orders_approved) ? row("Payments approved", apNum(s.orders_approved)) : ""}
        ${row("Hours watched", (apNum(s.watched_seconds) / 3600).toFixed(1))}
        ${row("Lessons completed", apNum(s.lessons_completed))}
      </table>
    </div>
    <div>
      <h1>Bill</h1>
      <p class="muted">${apEsc(report.id.slice(0, 8).toUpperCase())} · ${apEsc(report.status === "paid" ? "Paid" : report.status === "partial" ? "Partly paid" : "Unpaid")}</p>
      <table>
        ${row(apBreakdown(report), apMoney(report.amountDue, report.currency))}
        ${report.discountAmount > 0 ? row("Discount", `− ${apMoney(report.discountAmount, report.currency)}`) : ""}
        ${row("Received", apMoney(report.amountReceived, report.currency))}
        <tr class="total"><td>Still to pay</td><td>${apEsc(apMoney(report.amountRemaining, report.currency))}</td></tr>
      </table>
      <h2>Payments</h2><table>${payments}</table>
      ${payTo ? `<h2>Pay with InstaPay</h2>${payTo}` : ""}
    </div>
    <script>window.onload=function(){window.print();};<\/script>
    </body></html>`);
  win.document.close();
}

async function apEditSettings() {
  const settings = adminPaymentsPage.settings || {};
  const { value, form } = await apModal({
    title: "Payment settings",
    subtitle: "Copied into each report when a course is ended, so a change applies to new reports only.",
    body: `
      <label>Default price per used coupon<input name="price" inputmode="decimal" value="${apEsc(apNum(settings.default_coupon_price))}" required /></label>
      <label>Currency<input name="currency" maxlength="3" value="${apEsc(settings.currency || "EGP")}" required /></label>
      <label>InstaPay link<input name="link" type="url" placeholder="https://ipn.eg/…" value="${apEsc(settings.instapay_link || "")}" /></label>
      <label>InstaPay username<input name="username" placeholder="youssef25nn" value="${apEsc(settings.instapay_username || "")}" /></label>
      <label>InstaPay QR code text (optional)<textarea name="qr" rows="2">${apEsc(settings.instapay_qr || "")}</textarea>
        <small class="subtle">The link inside your InstaPay QR. Left empty, a QR of the payment link is drawn.</small></label>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Save", value: "ok", kind: "primary" }],
    validate: (_value, f) => {
      if (apParsePrice(f.elements.price.value) === null) return "Enter a price of 0 or more.";
      if (!/^[A-Za-z]{3}$/.test(String(f.elements.currency.value || "").trim())) return "Three letters, e.g. EGP";
      const link = String(f.elements.link.value || "").trim();
      if (link && !/^https?:\/\/[^\s/]+\S*$/i.test(link)) return "Enter a link that starts with https://";
      const user = String(f.elements.username.value || "").trim();
      if (user && !/^[A-Za-z0-9._@-]{2,80}$/.test(user)) return "Letters, numbers, dots or dashes, e.g. youssef25nn";
      return "";
    },
  });
  if (value !== "ok") return;
  let username = String(form.elements.username.value || "").trim() || null;
  if (username && username.endsWith("@instapay")) username = username.slice(0, -"@instapay".length);
  const client = getSupabaseAuthClient();
  const { data: auth } = await client.auth.getUser();
  await apRun((c) => c.from("course_billing_settings").update({
    default_coupon_price: apParsePrice(form.elements.price.value),
    currency: String(form.elements.currency.value).trim().toUpperCase(),
    instapay_link: String(form.elements.link.value || "").trim() || null,
    instapay_username: username,
    instapay_qr: String(form.elements.qr.value || "").trim() || null,
    updated_at: new Date().toISOString(),
    updated_by: auth?.user?.id || null,
  }).eq("id", true), "Saved.");
}

function wireAdminPayments() {
  const section = appEl?.querySelector("#admin-payments-section");
  if (!section) return;
  if (!section.dataset.apWired) {
    section.dataset.apWired = "1";
    section.addEventListener("click", (event) => {
      const button = event.target.closest("[data-ap-act]");
      if (!button) return;
      const act = button.getAttribute("data-ap-act");
      if (act === "payments-refresh") {
        adminPaymentsPage.loadedAt = 0;
        loadAdminPayments();
      } else if (act === "payments-settings") {
        apEditSettings();
      } else if (act === "payments-filter") {
        adminPaymentsPage.status = button.getAttribute("data-status") || "";
        paintAdminPayments();
      } else if (act === "payments-open") {
        apOpenReport(button.getAttribute("data-report-id"));
      } else if (act === "proof-view") {
        apShowScreenshot(button.getAttribute("data-path"));
      } else if (act === "proof-confirm") {
        apConfirmProof(button.getAttribute("data-proof-id"));
      } else if (act === "proof-reject") {
        apRejectProof(button.getAttribute("data-proof-id"));
      }
    });
  }
  if (!adminPaymentsPage.loading && Date.now() - adminPaymentsPage.loadedAt > 5000) {
    loadAdminPayments();
  }
}

// ── Payment links: the app's PaymentLinksOverview, rule for rule ───────────

const PAYMENT_LINK_RULES = {
  expiringWithinMs: 24 * 3600 * 1000,
  slowReviewMs: 24 * 3600 * 1000,
  slowReviewMinimum: 2,
  repeatRejections: 2,
};
const UNKNOWN_LECTURER_ID = "unknown";

function apBlank(value) {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  return trimmed || null;
}

function apMedian(values) {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[mid] : Math.floor((sorted[mid - 1] + sorted[mid]) / 2);
}

function apOrder(row, sharedHashes, sharedReferences) {
  const submittedAt = new Date(row.submitted_at || Date.now());
  const reviewedAt = row.reviewed_at ? new Date(row.reviewed_at) : null;
  const status = ["pending", "approved", "rejected", "expired"].includes(row.status) ? row.status : "pending";
  const hash = apBlank(row.proof_hash);
  const reference = apBlank(row.reference_key);
  const closedByCourseEnd = row.review_note === "COURSE_ENDED";
  const order = {
    id: row.id,
    courseId: row.course_id,
    courseName: row.course_name || "",
    ownerId: apBlank(row.owner_id),
    studentId: row.student_id || "",
    studentName: row.student_name || "",
    studentEmail: apBlank(row.student_email),
    studentPhone: apBlank(row.student_phone),
    studentMedbankId: row.student_medbank_id ?? null,
    chapters: Array.isArray(row.chapters) ? row.chapters : [],
    credit: apNum(row.credit),
    amount: apNum(row.amount),
    currency: row.currency || "EGP",
    method: row.method || "instapay",
    senderName: row.sender_name || "",
    senderPhone: apBlank(row.sender_phone),
    reference: apBlank(row.reference),
    proofPath: row.proof_path || "",
    proofHash: hash,
    referenceKey: reference,
    status,
    submittedAt,
    reviewedAt,
    reviewerName: apBlank(row.reviewer_name),
    reviewNote: closedByCourseEnd ? null : apBlank(row.review_note),
    closedByCourseEnd,
    sameScreenshot: Boolean(hash && sharedHashes.has(hash)),
    sameReference: Boolean(reference && sharedReferences.has(reference)),
  };
  order.isPending = status === "pending";
  order.lapsed = status === "expired" && !closedByCourseEnd;
  order.expiresAt = new Date(submittedAt.getTime() + COURSE_ORDER_REVIEW_WINDOW_MS);
  order.reviewTime = reviewedAt && (status === "approved" || status === "rejected")
    ? Math.max(0, reviewedAt - submittedAt) : null;
  return order;
}

function apStats(orders, now) {
  const stats = {
    orderCount: 0, approvedCount: 0, rejectedCount: 0, lapsedCount: 0, pendingCount: 0,
    approvedTotal: 0, thisMonthTotal: 0, pendingTotal: 0, medianReview: null, reviewedCount: 0, currency: null,
  };
  const times = [];
  for (const o of orders) {
    stats.orderCount += 1;
    stats.currency = stats.currency || o.currency;
    if (o.status === "approved") {
      stats.approvedCount += 1;
      stats.approvedTotal += o.amount;
      const at = o.reviewedAt || o.submittedAt;
      if (at.getFullYear() === now.getFullYear() && at.getMonth() === now.getMonth()) stats.thisMonthTotal += o.amount;
    } else if (o.status === "rejected") {
      stats.rejectedCount += 1;
    } else if (o.status === "expired") {
      if (o.lapsed) stats.lapsedCount += 1;
    } else {
      stats.pendingCount += 1;
      stats.pendingTotal += o.amount;
    }
    if (o.reviewTime !== null) times.push(o.reviewTime);
  }
  stats.medianReview = apMedian(times);
  stats.reviewedCount = times.length;
  stats.currency = stats.currency || "EGP";
  const decided = stats.approvedCount + stats.rejectedCount + stats.lapsedCount;
  stats.approvalRate = decided ? stats.approvedCount / decided : null;
  return stats;
}

function apBuildOverview(json, now = new Date()) {
  const rows = Array.isArray(json?.orders) ? json.orders : [];
  const shared = (key) => {
    const seen = new Set();
    const twice = new Set();
    for (const row of rows) {
      const value = apBlank(row[key]);
      if (value && seen.has(value)) twice.add(value);
      if (value) seen.add(value);
    }
    return twice;
  };
  const hashes = shared("proof_hash");
  const references = shared("reference_key");
  const orders = rows.map((row) => apOrder(row, hashes, references)).sort((a, b) => b.submittedAt - a.submittedAt);
  const courses = (json?.courses || []).map((c) => ({
    id: c.course_id,
    name: c.course_name || "",
    ownerId: apBlank(c.owner_id),
    salesMode: ["payment_link", "both"].includes(c.sales_mode) ? c.sales_mode : "coupons",
    fullPrice: c.full_price === null || c.full_price === undefined ? null : apNum(c.full_price),
    pricedChapters: apNum(c.priced_chapters),
    currency: c.currency || "EGP",
  }));
  courses.forEach((c) => {
    c.sellsByLink = c.salesMode !== "coupons";
    c.hasPrices = c.fullPrice !== null || c.pricedChapters > 0;
  });
  const creators = (json?.creators || []).map((c) => ({
    id: c.id,
    name: c.name || "",
    email: apBlank(c.email),
    medbankId: c.medbank_id ?? null,
    hasPayoutName: c.has_payout_name === true,
    hasInstapay: c.has_instapay === true,
    hasWallet: c.has_wallet === true,
  }));
  creators.forEach((c) => {
    c.payoutReady = c.hasPayoutName && (c.hasInstapay || c.hasWallet);
  });
  const courseById = new Map(courses.map((c) => [c.id, c]));
  const creatorById = new Map(creators.map((c) => [c.id, c]));
  const ownerOf = (o) => o.ownerId || courseById.get(o.courseId)?.ownerId || UNKNOWN_LECTURER_ID;

  const duplicates = [];
  for (const [kind, keyOf] of [["sameScreenshot", (o) => o.proofHash], ["sameReference", (o) => o.referenceKey]]) {
    const byKey = new Map();
    for (const o of orders) {
      const key = keyOf(o);
      if (key) byKey.set(key, [...(byKey.get(key) || []), o]);
    }
    for (const list of byKey.values()) {
      if (list.length > 1) {
        duplicates.push({
          kind,
          orders: list,
          hasWaitingOrder: list.some((o) => o.isPending),
          acrossStudents: new Set(list.map((o) => o.studentId)).size > 1,
        });
      }
    }
  }
  duplicates.sort((a, b) => b.orders.length - a.orders.length);

  const repeatRejections = new Map();
  for (const o of orders) {
    if (o.status === "rejected" && o.studentId) repeatRejections.set(o.studentId, [...(repeatRejections.get(o.studentId) || []), o]);
  }
  for (const [id, list] of [...repeatRejections]) {
    if (list.length < PAYMENT_LINK_RULES.repeatRejections) repeatRejections.delete(id);
  }

  const ordersByOwner = new Map();
  for (const o of orders) {
    const owner = ownerOf(o);
    ordersByOwner.set(owner, [...(ordersByOwner.get(owner) || []), o]);
  }

  const attention = [];
  for (const o of orders) {
    if (!o.isPending) continue;
    const left = o.expiresAt - now;
    if (left > PAYMENT_LINK_RULES.expiringWithinMs) continue;
    const hoursLeft = left < 0 ? 0 : Math.floor(left / 3600000);
    attention.push({
      kind: "expiringSoon", score: 100 + Math.min(24, Math.max(0, 24 - hoursLeft)),
      creatorId: ownerOf(o), courseId: o.courseId, orderId: o.id, studentId: o.studentId,
      duration: Math.max(0, left), orders: [o], label: o.studentName,
    });
  }
  for (const group of duplicates) {
    const newest = group.orders[0];
    attention.push({
      kind: group.kind,
      score: (group.kind === "sameScreenshot" ? 60 : 55) + (group.hasWaitingOrder ? 50 : 0) + (group.acrossStudents ? 10 : 0),
      creatorId: ownerOf(newest), courseId: newest.courseId, orderId: newest.id, studentId: newest.studentId,
      count: group.orders.length, orders: group.orders, label: newest.studentName, hasWaitingOrder: group.hasWaitingOrder,
    });
  }
  const linkCourses = courses.filter((c) => c.sellsByLink);
  const ownersSelling = new Set(linkCourses.map((c) => c.ownerId).filter(Boolean));
  for (const id of ownersSelling) {
    const creator = creatorById.get(id);
    if (creator?.payoutReady) continue;
    attention.push({
      kind: "noPayout", score: 90, creatorId: id,
      count: linkCourses.filter((c) => c.ownerId === id).length, label: creator?.name || "",
    });
  }
  for (const c of linkCourses) {
    if (c.hasPrices) continue;
    attention.push({ kind: "noPrices", score: 85, creatorId: c.ownerId || UNKNOWN_LECTURER_ID, courseId: c.id, label: c.name });
  }
  for (const [student, list] of repeatRejections) {
    const newest = list[0];
    attention.push({
      kind: "repeatRejections", score: 50 + 5 * list.length,
      creatorId: ownerOf(newest), courseId: newest.courseId, orderId: newest.id, studentId: student,
      count: list.length, orders: list, label: newest.studentName,
    });
  }
  for (const [owner, own] of ordersByOwner) {
    const stats = apStats(own, now);
    const label = creatorById.get(owner)?.name || "";
    if (stats.lapsedCount > 0) {
      attention.push({
        kind: "lapsedOrders", score: 45 + 5 * stats.lapsedCount, creatorId: owner,
        count: stats.lapsedCount, orders: own.filter((o) => o.lapsed), label,
      });
    }
    if (stats.medianReview !== null && stats.reviewedCount >= PAYMENT_LINK_RULES.slowReviewMinimum
      && stats.medianReview > PAYMENT_LINK_RULES.slowReviewMs) {
      attention.push({
        kind: "slowReviewer", score: 40 + Math.min(20, Math.max(0, Math.floor(stats.medianReview / 3600000 / 6))),
        creatorId: owner, count: stats.reviewedCount, duration: stats.medianReview, label,
      });
    }
  }
  attention.sort((a, b) => (b.score - a.score)
    || ((a.duration ?? null) !== null && (b.duration ?? null) !== null ? a.duration - b.duration : 0));

  const courseSummary = (id, fallback = null) => {
    const own = orders.filter((o) => o.courseId === id);
    const course = courseById.get(id) || fallback || (own.length ? {
      id, name: own[0].courseName, ownerId: own[0].ownerId, salesMode: "coupons",
      sellsByLink: false, hasPrices: false, fullPrice: null, pricedChapters: 0, currency: own[0].currency,
    } : null);
    if (!course) return null;
    return { course, stats: apStats(own, now), orders: own, attention: attention.filter((a) => a.courseId === id) };
  };
  const creatorSummary = (id) => {
    const own = ordersByOwner.get(id) || [];
    const ownCourses = courses.filter((c) => (c.ownerId || UNKNOWN_LECTURER_ID) === id);
    const listed = new Set(ownCourses.map((c) => c.id));
    for (const o of own) {
      if (!listed.has(o.courseId)) {
        listed.add(o.courseId);
        ownCourses.push({
          id: o.courseId, name: o.courseName, ownerId: id, salesMode: "coupons",
          sellsByLink: false, hasPrices: false, fullPrice: null, pricedChapters: 0, currency: o.currency,
        });
      }
    }
    const creator = creatorById.get(id);
    if (!creator && !own.length && !ownCourses.length) return null;
    const summaries = ownCourses.map((c) => courseSummary(c.id, c))
      .sort((a, b) => (b.attention.length - a.attention.length) || (b.stats.approvedTotal - a.stats.approvedTotal));
    const mine = attention.filter((a) => a.creatorId === id);
    return {
      creator: creator || { id, name: "", payoutReady: false },
      stats: apStats(own, now),
      courses: summaries,
      attention: mine,
      attentionScore: mine.reduce((sum, a) => sum + a.score, 0),
    };
  };
  const ids = new Set([
    ...creators.map((c) => c.id),
    ...courses.map((c) => c.ownerId || UNKNOWN_LECTURER_ID),
    ...ordersByOwner.keys(),
  ]);
  const creatorSummaries = [...ids].map(creatorSummary).filter(Boolean).sort((a, b) => (b.attentionScore - a.attentionScore)
    || (b.stats.approvedTotal - a.stats.approvedTotal)
    || a.creator.name.toLowerCase().localeCompare(b.creator.name.toLowerCase()));

  return {
    now, orders, courses, creators, duplicates, repeatRejections, attention,
    stats: apStats(orders, now),
    creatorSummaries, creatorSummary, courseSummary,
    orderById: (id) => orders.find((o) => o.id === id) || null,
    duplicatesOf: (order) => duplicates.filter((group) => group.orders.some((o) => o.id === order.id)),
  };
}

const adminPaymentLinksPage = {
  data: null,
  error: "",
  loading: false,
  loadedAt: 0,
  view: { kind: "all" },
  attentionOpen: false,
  filter: "all",
};

function renderAdminPaymentLinksSection() {
  const header = renderAdminPageHeader({
    id: "payment-links",
    title: "Payment links",
    actions: renderAdminIconButton({ icon: "refresh", label: "Refresh", attrs: `data-ap-act="links-refresh"` }),
    notes: [
      "Every payment students sent by a lecturer's payment link, grouped by lecturer. The top shows the money and how lecturers review.",
      "“Needs attention” ranks what to act on: payments about to expire, the same screenshot or reference used twice, lecturers students cannot pay, courses with no price, slow reviewers.",
      "Open a lecturer, then a course, then a payment for every detail.",
    ],
  });
  return `
    <section class="card admin-section" id="admin-payment-links-section">
      ${header}
      <div data-ap-links-body aria-live="polite">${renderAdminPaymentLinksBody()}</div>
    </section>
  `;
}

function apSalesModeLabel(mode) {
  return mode === "payment_link" ? "Payment link" : mode === "both" ? "Both" : "Coupons";
}

function apOrderStatusPill(order) {
  if (order.closedByCourseEnd) return `<span class="ap-pill is-muted">Closed when the course ended</span>`;
  const labels = { pending: "Waiting", approved: "Approved", rejected: "Rejected", expired: "Lapsed" };
  const tone = { pending: "underReview", approved: "paid", rejected: "unpaid", expired: "muted" };
  return `<span class="ap-pill is-${tone[order.status]}">${labels[order.status]}</span>`;
}

function apAttentionText(item, overview) {
  const course = item.courseId ? overview.courseSummary(item.courseId)?.course?.name || "" : "";
  const lecturer = item.label || "Deleted course";
  switch (item.kind) {
    case "expiringSoon":
      return ["Payment about to lapse", `${item.label} · ${course} · ${apDuration(item.duration)} left`];
    case "sameScreenshot":
    case "sameReference": {
      const title = item.kind === "sameScreenshot" ? `Same screenshot on ${item.count} payments` : `Same reference on ${item.count} payments`;
      const body = `${item.label} · ${course}`;
      return [title, item.hasWaitingOrder ? `${body} · one is waiting` : body];
    }
    case "noPayout":
      return ["Lecturer has no way to be paid", `${lecturer} · ${apPlural(item.count, "1 course sells by link", "{count} courses sell by link")}`];
    case "noPrices":
      return ["Course has no price", `${item.label} · students cannot buy it`];
    case "repeatRejections":
      return [`${item.count} rejected payments from one student`, `${item.label} · ${course}`];
    case "lapsedOrders":
      return [apPlural(item.count, "1 payment lapsed unreviewed", "{count} payments lapsed unreviewed"), lecturer];
    case "slowReviewer":
      return ["Slow to review", `${lecturer} usually takes ${apDuration(item.duration)}`];
    default:
      return [item.kind, ""];
  }
}

// Where an attention item leads: a payment, a course or a lecturer.
function apAttentionTarget(item) {
  if (item.orderId) return { kind: "order", id: item.orderId };
  if (item.courseId) return { kind: "course", id: item.courseId };
  return { kind: "lecturer", id: item.creatorId };
}

function renderApAttention(items, overview, limit = 5) {
  if (!items.length) {
    return `<div class="ap-empty is-good"><b>Nothing needs you now</b><p class="subtle">No payment is about to expire and nothing looks off.</p></div>`;
  }
  const open = adminPaymentLinksPage.attentionOpen;
  const shown = open ? items : items.slice(0, limit);
  const rows = shown.map((item) => {
    const [title, body] = apAttentionText(item, overview);
    const target = apAttentionTarget(item);
    const urgent = item.score >= 85;
    return `<button type="button" class="ap-row ap-attention${urgent ? " is-urgent" : ""}" data-ap-act="links-go" data-kind="${target.kind}" data-id="${apEsc(target.id)}">
      <span class="ap-row-main"><b>${apEsc(title)}</b><small class="subtle">${apEsc(body)}</small></span><span aria-hidden="true">›</span>
    </button>`;
  }).join("");
  const more = items.length > limit
    ? `<button type="button" class="btn ghost admin-btn-sm" data-ap-act="links-attention-toggle">${open ? "Show less" : `Show all (${items.length})`}</button>`
    : "";
  return `${rows}${more}`;
}

function renderApStatsTiles(stats) {
  const rate = stats.approvalRate === null ? "—" : `${Math.round(stats.approvalRate * 100)}%`;
  return `<div class="ap-tiles">
    <div class="ap-tile is-success"><b>${apEsc(apMoney(stats.approvedTotal, stats.currency))}</b><span>Approved</span></div>
    <div class="ap-tile"><b>${apEsc(apMoney(stats.thisMonthTotal, stats.currency))}</b><span>This month</span></div>
    <div class="ap-tile is-warning"><b>${stats.pendingCount}</b><span>Waiting</span></div>
    <div class="ap-tile"><b>${rate}</b><span>Approved rate</span></div>
    <div class="ap-tile"><b>${apEsc(stats.medianReview === null ? "—" : apDuration(stats.medianReview))}</b><span>Usual review</span></div>
  </div>`;
}

function renderApOrderRows(orders, filter) {
  const counts = {
    pending: orders.filter((o) => o.isPending).length,
    approved: orders.filter((o) => o.status === "approved").length,
    rejected: orders.filter((o) => o.status === "rejected").length,
    expired: orders.filter((o) => o.status === "expired").length,
  };
  const chips = [["all", "All"], ["pending", `Waiting (${counts.pending})`], ["approved", `Approved (${counts.approved})`],
    ["rejected", `Rejected (${counts.rejected})`], ["expired", `Lapsed (${counts.expired})`]]
    .map(([value, label]) => `<button type="button" class="ap-chip${filter === value ? " is-active" : ""}" data-ap-act="links-filter" data-filter="${value}">${label}</button>`)
    .join("");
  const shown = filter === "all" ? orders : orders.filter((o) => o.status === filter);
  const rows = shown.length ? shown.map((o) => `
    <button type="button" class="ap-row" data-ap-act="links-go" data-kind="order" data-id="${apEsc(o.id)}">
      <span class="ap-row-main"><b>${apEsc(o.studentName || o.studentEmail || "Student")}</b>
        <small class="subtle">${apEsc(apDate(o.submittedAt, true))}${o.chapters.length ? ` · ${o.chapters.length} chapters` : " · Full course"}${o.sameScreenshot || o.sameReference ? " · ⚠" : ""}</small></span>
      <span class="ap-row-side">${apOrderStatusPill(o)}<small>${apEsc(apMoney(o.amount, o.currency))}</small></span>
    </button>`).join("") : `<p class="subtle">No payments yet</p>`;
  return `<div class="ap-chips">${chips}</div><div class="ap-list">${rows}</div>`;
}

function renderAdminPaymentLinksBody() {
  const page = adminPaymentLinksPage;
  if (page.error && !page.data) {
    return `<p class="subtle">${apEsc(page.error)}</p><button class="btn ghost admin-btn-sm" type="button" data-ap-act="links-refresh">Try again</button>`;
  }
  if (!page.data) return `<p class="subtle">Loading…</p>`;
  const overview = page.data;
  const view = page.view;
  const back = (label, target) => `<button type="button" class="btn ghost admin-btn-sm ap-back" data-ap-act="links-go" data-kind="${target.kind}" data-id="${apEsc(target.id || "")}">← ${apEsc(label)}</button>`;

  if (view.kind === "lecturer") {
    const summary = overview.creatorSummary(view.id);
    if (!summary) return `${back("All lecturers", { kind: "all" })}<p class="subtle">Nothing here.</p>`;
    const c = summary.creator;
    return `${back("All lecturers", { kind: "all" })}
      <h4 class="ap-title">${apEsc(c.name || (view.id === UNKNOWN_LECTURER_ID ? "Deleted course" : "Lecturer"))}</h4>
      <p class="subtle">${[c.email, c.medbankId ? `MedBank ID ${c.medbankId}` : ""].filter(Boolean).map(apEsc).join(" · ")}</p>
      ${view.id !== UNKNOWN_LECTURER_ID ? `<p>Payout details: ${c.payoutReady ? `<span class="ap-pill is-paid">Ready</span>` : `<span class="ap-pill is-unpaid">Missing: students cannot pay</span>`}</p>` : ""}
      ${renderApStatsTiles(summary.stats)}
      ${summary.attention.length ? `<section class="ap-block"><h4>Needs attention</h4>${renderApAttention(summary.attention, overview, 99)}</section>` : ""}
      <section class="ap-block"><h4>Courses</h4><div class="ap-list">${summary.courses.map((cs) => `
        <button type="button" class="ap-row" data-ap-act="links-go" data-kind="course" data-id="${apEsc(cs.course.id)}">
          <span class="ap-row-main"><b>${apEsc(cs.course.name)}</b>
            <small class="subtle">Sells by ${apEsc(apSalesModeLabel(cs.course.salesMode))} · ${cs.course.fullPrice !== null ? apEsc(apMoney(cs.course.fullPrice, cs.course.currency)) : "No price"}${cs.course.pricedChapters ? ` · ${apPlural(cs.course.pricedChapters, "1 chapter priced", "{count} chapters priced")}` : ""}</small></span>
          <span class="ap-row-side">${cs.attention.length ? `<span class="ap-pill is-unpaid">${apPlural(cs.attention.length, "1 to check", "{count} to check")}</span>` : ""}<small>${apEsc(apMoney(cs.stats.approvedTotal, cs.stats.currency))}</small></span>
        </button>`).join("")}</div></section>`;
  }

  if (view.kind === "course") {
    const summary = overview.courseSummary(view.id);
    if (!summary) return `${back("All lecturers", { kind: "all" })}<p class="subtle">Nothing here.</p>`;
    const owner = summary.course.ownerId || summary.orders[0]?.ownerId || UNKNOWN_LECTURER_ID;
    const ownerName = overview.creatorSummary(owner)?.creator?.name || "Lecturer";
    const c = summary.course;
    return `${back(ownerName, { kind: "lecturer", id: owner })}
      <h4 class="ap-title">${apEsc(c.name)}</h4>
      <p class="subtle">Sells by ${apEsc(apSalesModeLabel(c.salesMode))} · ${c.fullPrice !== null ? `Full course ${apEsc(apMoney(c.fullPrice, c.currency))}` : "No price"}${c.pricedChapters ? ` · ${apPlural(c.pricedChapters, "1 chapter priced", "{count} chapters priced")}` : ""}</p>
      ${renderApStatsTiles(summary.stats)}
      ${summary.attention.length ? `<section class="ap-block"><h4>Needs attention</h4>${renderApAttention(summary.attention, overview, 99)}</section>` : ""}
      <section class="ap-block"><h4>Payments</h4>${renderApOrderRows(summary.orders, page.filter)}</section>`;
  }

  if (view.kind === "order") {
    const o = overview.orderById(view.id);
    if (!o) return `${back("All lecturers", { kind: "all" })}<p class="subtle">This payment was not found.</p>`;
    const fact = (label, value) => (value ? `<dt>${apEsc(label)}</dt><dd>${apEsc(value)}</dd>` : "");
    const matches = overview.duplicatesOf(o);
    const rejections = overview.repeatRejections.get(o.studentId)?.length || 0;
    const owner = o.ownerId || overview.courseSummary(o.courseId)?.course?.ownerId || UNKNOWN_LECTURER_ID;
    const bought = o.chapters.length
      ? o.chapters.map((ch) => `${ch.title || "Chapter"} · ${apMoney(ch.price, o.currency)}`).join("<br>")
      : `Full course${o.credit ? ` (minus ${apEsc(apMoney(o.credit, o.currency))} for chapters they already have)` : ""}`;
    return `${back(o.courseName, { kind: "course", id: o.courseId })}
      <div class="ap-order">
        <button type="button" class="ap-order-shot" data-ap-act="proof-view" data-path="${apEsc(o.proofPath)}">View screenshot</button>
        <div>
          <h4 class="ap-title">${apEsc(apMoney(o.amount, o.currency))} ${apOrderStatusPill(o)}</h4>
          ${o.sameScreenshot ? `<p class="ap-warn">This exact screenshot was already sent with another payment.</p>` : ""}
          ${o.sameReference ? `<p class="ap-warn">This transfer reference was already sent with another payment.</p>` : ""}
          ${rejections >= PAYMENT_LINK_RULES.repeatRejections ? `<p class="ap-warn">${apPlural(rejections, "1 rejected payment", "{count} rejected payments")} from this student.</p>` : ""}
          <dl class="ap-facts">
            <dt>Bought</dt><dd>${bought}</dd>
            ${fact("Course", o.courseName)}
            ${fact("Lecturer", overview.creatorSummary(owner)?.creator?.name || "")}
            ${fact("Sent", apDate(o.submittedAt, true))}
            ${o.isPending ? fact("Lapses if not reviewed", apDate(o.expiresAt, true)) : ""}
            ${fact("Paid with", o.method === "wallet" ? "Mobile wallet" : "InstaPay")}
            ${fact("Sender's name", o.senderName)}
            ${fact("Paid from", o.senderPhone)}
            ${fact("Transfer reference", o.reference)}
            ${fact("Reviewed", o.reviewedAt ? apDate(o.reviewedAt, true) : "")}
            ${fact("Reviewed by", o.reviewerName)}
            ${fact("Review took", o.reviewTime !== null ? apDuration(o.reviewTime) : "")}
            ${fact("Why it was rejected", o.reviewNote)}
          </dl>
          <h4>Student</h4>
          <dl class="ap-facts">
            ${fact("Name", o.studentName)}
            ${fact("Email", o.studentEmail)}
            ${fact("Phone", o.studentPhone)}
            ${fact("MedBank ID", o.studentMedbankId ? String(o.studentMedbankId) : "")}
          </dl>
          ${matches.length ? `<h4>Also sent with</h4><div class="ap-list">${matches.flatMap((g) => g.orders).filter((m) => m.id !== o.id)
            .map((m) => `<button type="button" class="ap-row" data-ap-act="links-go" data-kind="order" data-id="${apEsc(m.id)}">
              <span class="ap-row-main"><b>${apEsc(m.studentName)}</b><small class="subtle">${apEsc(m.courseName)} · ${apEsc(apDate(m.submittedAt, true))}</small></span>
              <span class="ap-row-side">${apOrderStatusPill(m)}</span></button>`).join("")}</div>` : ""}
        </div>
      </div>`;
  }

  if (!overview.orders.length && !overview.courses.length) {
    return `<div class="ap-empty"><b>No payment links yet</b><p class="subtle">Set a course to sell by payment link from its details. Lecturers and payments show here.</p></div>`;
  }
  const lecturers = overview.creatorSummaries;
  return `
    <p class="subtle">${apPlural(lecturers.length, "1 lecturer", "{count} lecturers")} · ${apPlural(overview.orders.length, "1 payment", "{count} payments")}</p>
    ${renderApStatsTiles(overview.stats)}
    <section class="ap-block"><h4>Needs attention</h4>${renderApAttention(overview.attention, overview)}</section>
    <section class="ap-block"><h4>Lecturers</h4><div class="ap-list">${lecturers.map((s) => {
      const lines = [
        apPlural(s.courses.length, "1 course", "{count} courses"),
        s.stats.pendingCount ? `${s.stats.pendingCount} waiting` : "",
        s.stats.approvalRate !== null ? `${Math.round(s.stats.approvalRate * 100)}% approved` : "",
        s.stats.medianReview !== null ? `Reviews in ${apDuration(s.stats.medianReview)}` : "",
      ].filter(Boolean).join(" · ");
      return `<button type="button" class="ap-row" data-ap-act="links-go" data-kind="lecturer" data-id="${apEsc(s.creator.id)}">
        <span class="ap-row-main"><b>${apEsc(s.creator.name || "Deleted course")}</b><small class="subtle">${apEsc(lines)}</small></span>
        <span class="ap-row-side">${s.attention.length ? `<span class="ap-pill is-unpaid">${apPlural(s.attention.length, "1 to check", "{count} to check")}</span>` : ""}
          ${s.creator.id !== UNKNOWN_LECTURER_ID && !s.creator.payoutReady ? `<span class="ap-pill is-unpaid">No payout</span>` : ""}
          <small>${apEsc(apMoney(s.stats.approvedTotal, s.stats.currency))}</small></span>
      </button>`;
    }).join("")}</div></section>`;
}

function paintAdminPaymentLinks() {
  const body = appEl?.querySelector("[data-ap-links-body]");
  if (body) body.innerHTML = renderAdminPaymentLinksBody();
}

async function loadAdminPaymentLinks() {
  const page = adminPaymentLinksPage;
  const client = getSupabaseAuthClient();
  if (page.loading) return;
  if (!client) {
    page.error = "Supabase is not connected.";
    paintAdminPaymentLinks();
    return;
  }
  page.loading = true;
  try {
    const { data, error } = await client.rpc("admin_payment_links_overview");
    if (error) throw error;
    page.data = apBuildOverview(data || {});
    page.error = "";
    page.loadedAt = Date.now();
  } catch (error) {
    page.error = apErrorText(error, "Could not load the payment links.");
  } finally {
    page.loading = false;
  }
  paintAdminPaymentLinks();
}

function wireAdminPaymentLinks() {
  const section = appEl?.querySelector("#admin-payment-links-section");
  if (!section) return;
  if (!section.dataset.apWired) {
    section.dataset.apWired = "1";
    section.addEventListener("click", (event) => {
      const button = event.target.closest("[data-ap-act]");
      if (!button) return;
      const page = adminPaymentLinksPage;
      const act = button.getAttribute("data-ap-act");
      if (act === "links-refresh") {
        page.loadedAt = 0;
        loadAdminPaymentLinks();
      } else if (act === "links-go") {
        const kind = button.getAttribute("data-kind") || "all";
        page.view = kind === "all" ? { kind } : { kind, id: button.getAttribute("data-id") };
        page.filter = "all";
        paintAdminPaymentLinks();
        section.scrollIntoView({ block: "start", behavior: "smooth" });
      } else if (act === "links-filter") {
        page.filter = button.getAttribute("data-filter") || "all";
        paintAdminPaymentLinks();
      } else if (act === "links-attention-toggle") {
        page.attentionOpen = !page.attentionOpen;
        paintAdminPaymentLinks();
      } else if (act === "proof-view") {
        apShowScreenshot(button.getAttribute("data-path"));
      }
    });
  }
  if (!adminPaymentLinksPage.loading && Date.now() - adminPaymentLinksPage.loadedAt > 5000) {
    loadAdminPaymentLinks();
  }
}

// ── The money card on a course's details ───────────────────────────────────

// Per course: { salesMode, ownPrice, defaultPrice, currency, reports, loading }.
const adminCourseMoney = new Map();

function renderAdminCourseMoneyCard(course) {
  const courseId = String(course?.id || "").trim();
  if (!courseId) return "";
  return `<section class="vc-fieldset ap-course-money" data-ap-course-money="${apEsc(courseId)}" data-course-name="${apEsc(course.course_name || "")}">
    ${renderAdminCourseMoneyBody(courseId)}
  </section>`;
}

function renderAdminCourseMoneyBody(courseId) {
  const entry = adminCourseMoney.get(courseId);
  if (!entry || entry.loading && !entry.loaded) return `<p class="subtle">Loading payments…</p>`;
  if (entry.error) return `<p class="subtle">${apEsc(entry.error)}</p>`;
  const modes = [
    ["coupons", "Coupons", "Codes sold outside the app, like today."],
    ["payment_link", "Payment link", "The lecturer shares a link; students pay and send the screenshot there."],
    ["both", "Both", "Students use a coupon, or pay through the lecturer's link."],
  ];
  const price = entry.ownPrice ?? entry.defaultPrice;
  return `
    <h4>How students get in</h4>
    <p class="subtle">How students get this course. They see the change right away.</p>
    <div class="ap-modes">${modes.map(([value, label, body]) => `
      <button type="button" class="ap-mode${entry.salesMode === value ? " is-active" : ""}" data-ap-act="course-sales-mode" data-mode="${value}" aria-pressed="${entry.salesMode === value}">
        <b>${label}</b><small>${body}</small>
      </button>`).join("")}</div>

    <h4>Price per used coupon</h4>
    <p>${apEsc(apMoney(price, entry.currency))} · <span class="subtle">${entry.ownPrice === null ? "the default" : "this course's own price"}</span>
      <button type="button" class="btn ghost admin-btn-sm" data-ap-act="course-price">Change</button></p>

    <h4>End of course</h4>
    <p class="subtle">At the end of the semester: puts the course back to a draft that needs approval again, removes every student's access, stops unused coupons, and sends the lecturer a report with the amount due.</p>
    <div class="ap-actions">
      <button type="button" class="btn danger" data-ap-act="course-end">End of course</button>
      <button type="button" class="btn ghost" data-ap-act="course-reports">${entry.reports === 0 ? "No reports yet" : apPlural(entry.reports, "1 report", "{count} reports")}</button>
    </div>
  `;
}

function paintAdminCourseMoney(courseId) {
  appEl?.querySelectorAll(`[data-ap-course-money="${CSS.escape(courseId)}"]`).forEach((el) => {
    el.innerHTML = renderAdminCourseMoneyBody(courseId);
  });
}

async function loadAdminCourseMoney(courseId) {
  const client = getSupabaseAuthClient();
  if (!client) return;
  const entry = adminCourseMoney.get(courseId) || {};
  if (entry.loading) return;
  entry.loading = true;
  adminCourseMoney.set(courseId, entry);
  try {
    const [mode, own, settings, reports] = await Promise.all([
      client.rpc("get_course_sales_mode", { p_course_id: courseId }),
      client.from("course_billing_overrides").select("coupon_price").eq("course_id", courseId).maybeSingle(),
      client.from("course_billing_settings").select("default_coupon_price,currency").maybeSingle(),
      client.from("course_term_reports").select("id", { count: "exact", head: true }).eq("course_id", courseId),
    ]);
    const failed = [own, settings, reports].find((result) => result.error);
    if (failed) throw failed.error;
    entry.salesMode = ["payment_link", "both"].includes(mode.data) ? mode.data : "coupons";
    entry.ownPrice = own.data?.coupon_price === undefined || own.data?.coupon_price === null ? null : apNum(own.data.coupon_price);
    entry.defaultPrice = apNum(settings.data?.default_coupon_price);
    entry.currency = settings.data?.currency || "EGP";
    entry.reports = reports.count || 0;
    entry.error = "";
    entry.loaded = true;
    entry.loadedAt = Date.now();
  } catch (error) {
    entry.error = apErrorText(error, "Could not load this course's payments.");
  } finally {
    entry.loading = false;
  }
  paintAdminCourseMoney(courseId);
}

async function apCourseSalesMode(courseId, mode) {
  const entry = adminCourseMoney.get(courseId);
  if (!entry || entry.salesMode === mode) return;
  const body = {
    coupons: "The payment link stops working. Payments already waiting can still be approved.",
    payment_link: "The lecturer gets a payment link to share. Coupons already handed out keep working.",
    both: "The lecturer gets a payment link to share, and coupons keep working.",
  }[mode];
  if (!await apConfirm(`Switch to “${apSalesModeLabel(mode)}”?`, body, "Switch")) return;
  const { error } = await getSupabaseAuthClient().rpc("admin_set_course_sales_mode", { p_course_id: courseId, p_mode: mode });
  toast(error ? apErrorText(error) : "Saved.");
  await loadAdminCourseMoney(courseId);
}

async function apCoursePrice(courseId) {
  const entry = adminCourseMoney.get(courseId);
  if (!entry) return;
  const { value, form } = await apModal({
    title: "Price per used coupon for this course",
    subtitle: `The default is ${apMoney(entry.defaultPrice, entry.currency)}`,
    body: `<label>Price per used coupon<input name="price" inputmode="decimal" value="${entry.ownPrice === null ? "" : apEsc(entry.ownPrice)}" placeholder="${apEsc(entry.defaultPrice)}" /></label>`,
    actions: [
      { label: "Use the default", value: "default" },
      { label: "Save", value: "ok", kind: "primary" },
    ],
    validate: (v, f) => (v === "ok" && apParsePrice(f.elements.price.value) === null ? "Enter a price of 0 or more." : ""),
  });
  if (!value) return;
  const client = getSupabaseAuthClient();
  let result;
  if (value === "default") {
    result = await client.from("course_billing_overrides").delete().eq("course_id", courseId);
  } else {
    const { data: auth } = await client.auth.getUser();
    result = await client.from("course_billing_overrides").upsert({
      course_id: courseId,
      coupon_price: apParsePrice(form.elements.price.value),
      updated_at: new Date().toISOString(),
      updated_by: auth?.user?.id || null,
    });
  }
  toast(result.error ? apErrorText(result.error) : "Saved.");
  await loadAdminCourseMoney(courseId);
}

async function apEndCourse(courseId, courseName) {
  const client = getSupabaseAuthClient();
  const { data: preview, error } = await client.rpc("admin_preview_course_term", { p_course_id: courseId });
  if (error) {
    toast(apErrorText(error));
    return;
  }
  const stats = preview?.stats || {};
  const currency = preview?.currency || "EGP";
  const used = apNum(preview?.coupons_used);
  const approved = apNum(preview?.orders_approved);
  const waiting = apNum(preview?.orders_pending);
  const price = apMoney(preview?.coupon_price, currency);
  const amount = apMoney(preview?.amount_due, currency);
  const students = apNum(stats.students);
  const unused = apNum(stats.coupons_unused);
  const lines = [
    "Put the course back to a draft. It needs your approval again before it can be published.",
    students === 0 ? "No students to remove" : apPlural(students, "Remove access for 1 student", "Remove access for {count} students"),
    unused === 0 ? "No unused coupons to stop" : apPlural(unused, "Stop 1 unused coupon", "Stop {count} unused coupons"),
    waiting ? apPlural(waiting, "Close 1 payment still waiting; the student is told", "Close {count} payments still waiting; the students are told") : "",
    approved
      ? `Bill ${used} used coupons + ${approved} approved payments × ${price} = ${amount}`
      : `Bill ${used} used coupons × ${price} = ${amount}`,
    preview?.instapay_link ? "" : "No InstaPay link is set: the report will have no pay button. Set it under Payments first.",
  ].filter(Boolean);
  const { value } = await apModal({
    title: `End ${courseName || "this course"} for this term?`,
    body: `<ul class="ap-done">${lines.map((line) => `<li>${apEsc(line)}</li>`).join("")}</ul>
      <p><b>The lecturer is notified and gets the report. This cannot be undone.</b></p>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "End of course", value: "ok", kind: "danger" }],
  });
  if (value !== "ok") return;
  const { error: endError } = await client.rpc("admin_end_course_term", { p_course_id: courseId });
  if (endError) {
    toast(apErrorText(endError));
    return;
  }
  toast("Course ended. The lecturer was sent the report.");
  adminPaymentsPage.loadedAt = 0;
  await loadAdminCourseMoney(courseId);
  // The course is a draft now; let the course list re-read.
  if (typeof loadAdminCoursesPlatform === "function") {
    loadAdminCoursesPlatform({ force: true }).then(() => {
      if (typeof render === "function") render();
    });
  }
}

function wireAdminCourseMoney() {
  appEl?.querySelectorAll("[data-ap-course-money]").forEach((el) => {
    const courseId = el.getAttribute("data-ap-course-money");
    if (!el.dataset.apWired) {
      el.dataset.apWired = "1";
      el.addEventListener("click", (event) => {
        const button = event.target.closest("[data-ap-act]");
        if (!button) return;
        const act = button.getAttribute("data-ap-act");
        if (act === "course-sales-mode") apCourseSalesMode(courseId, button.getAttribute("data-mode"));
        else if (act === "course-price") apCoursePrice(courseId);
        else if (act === "course-end") apEndCourse(courseId, el.getAttribute("data-course-name"));
        else if (act === "course-reports") {
          state.adminPage = "payments";
          render();
        }
      });
    }
    const entry = adminCourseMoney.get(courseId);
    if (!entry || (!entry.loading && Date.now() - (entry.loadedAt || 0) > 5000)) {
      loadAdminCourseMoney(courseId);
    } else {
      el.innerHTML = renderAdminCourseMoneyBody(courseId);
    }
  });
}

// ── ER Shift for one account (user_er_shift_access) ─────────────────────────
// App migrations 20261124100000_er_shift_user_access and
// 20261124110000_er_shift_user_block: no row = the usual rules decide,
// allowed = true always lets them play, false blocks them (admins included).
// Blocking never deletes their runs. Writes need the People area.

async function openAdminUserErShiftDialog(userId, name) {
  const client = getSupabaseAuthClient();
  if (!client || !userId) return;
  const { data, error } = await client.from("user_er_shift_access").select("allowed").eq("user_id", userId).maybeSingle();
  if (error) {
    toast(apErrorText(error, "Could not read ER Shift access."));
    return;
  }
  const current = data ? (data.allowed === false ? "off" : "on") : "normal";
  const option = (value, label, body) => `
    <label class="ap-mode${current === value ? " is-active" : ""}">
      <span><input type="radio" name="er_rule" value="${value}" ${current === value ? "checked" : ""}/> <b>${label}</b></span>
      <small>${body}</small>
    </label>`;
  const { value, form } = await apModal({
    title: "ER Shift",
    subtitle: name || "",
    body: `<div class="ap-modes">
      ${option("normal", "Normal", "The usual rules decide: ER Shift for everyone, or their stage and organization.")}
      ${option("on", "Always on", "They can play ER Shift whatever the usual rules say.")}
      ${option("off", "Always off", "They cannot play ER Shift, even if everyone else can. Their past runs stay.")}
    </div>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Save", value: "ok", kind: "primary" }],
  });
  if (value !== "ok") return;
  const rule = form.querySelector("input[name='er_rule']:checked")?.value || "normal";
  if (rule === current) return;
  const result = rule === "normal"
    ? await client.from("user_er_shift_access").delete().eq("user_id", userId)
    : await client.from("user_er_shift_access").upsert({ user_id: userId, allowed: rule === "on" });
  toast(result.error ? apErrorText(result.error) : "Saved.");
}

// ── Hospitals (residents pick one at sign-up) ──────────────────────────────
// App migration 20261122090000_hospitals_and_resident_signup and the app's
// Admin → Hospitals. Active rows are public (sign-up needs them); writes are
// admin-only with the People area. A resident whose hospital was missing typed
// its name (profiles.hospital_other): "Add to list" makes it a row, or link it
// to an existing one, and every resident who typed it moves there.

const HOSPITAL_COLUMNS = "id,name,name_ar,governorate,governorate_ar,kind,is_active,sort_order";
const HOSPITAL_KINDS = [
  ["university", "University"],
  ["government", "Government"],
  ["military", "Military"],
  ["private", "Private"],
  ["other", "Other"],
];
const adminHospitalsPage = { list: null, unlisted: [], query: "", error: "", loading: false, loadedAt: 0 };

function renderAdminHospitalsSection() {
  const header = renderAdminPageHeader({
    id: "hospitals",
    title: "Hospitals",
    actions: renderAdminIconButton({ icon: "plus", label: "Add hospital", variant: "primary", attrs: `data-ap-act="hospital-add"` })
      + renderAdminIconButton({ icon: "refresh", label: "Refresh", attrs: `data-ap-act="hospitals-refresh"` }),
    notes: [
      "Residents pick their hospital at sign-up from this list (searched in English or Arabic).",
      "A resident whose hospital is missing types its name. Those names are listed under “Typed by residents”: add one to the list, or link it to a hospital already there, and every resident who typed it moves to it.",
      "Hide a hospital instead of deleting it: residents who picked it keep it.",
    ],
  });
  return `
    <section class="card admin-section" id="admin-hospitals-section">
      ${header}
      <input type="search" class="ap-search" data-ap-hospital-search placeholder="Search by name or governorate" value="${apEsc(adminHospitalsPage.query)}" />
      <div data-ap-hospitals-body aria-live="polite">${renderAdminHospitalsBody()}</div>
    </section>
  `;
}

function apHospitalMatches(hospital, query) {
  const fold = (text) => String(text || "").toLowerCase()
    .replace(/[أإآ]/g, "ا").replace(/ة/g, "ه").replace(/ى/g, "ي");
  const words = fold(query).split(/\s+/).filter(Boolean);
  const haystack = fold([hospital.name, hospital.name_ar, hospital.governorate, hospital.governorate_ar].join(" "));
  return words.every((word) => haystack.includes(word));
}

function renderAdminHospitalsBody() {
  const page = adminHospitalsPage;
  if (page.error && !page.list) {
    return `<p class="subtle">${apEsc(page.error)}</p><button class="btn ghost admin-btn-sm" type="button" data-ap-act="hospitals-refresh">Try again</button>`;
  }
  if (!page.list) return `<p class="subtle">Loading…</p>`;
  const shown = page.list.filter((h) => apHospitalMatches(h, page.query));
  const kindLabel = Object.fromEntries(HOSPITAL_KINDS);
  const unlisted = page.unlisted.length ? `
    <section class="ap-block">
      <h4>Typed by residents (${page.unlisted.length})</h4>
      <p class="subtle">Hospitals residents could not find in the list.</p>
      <div class="ap-list">${page.unlisted.map((entry, index) => `
        <div class="ap-row" role="group">
          <span class="ap-row-main"><b>${apEsc(entry.name)}</b><small class="subtle">${apPlural(apNum(entry.residents), "1 resident", "{count} residents")}</small></span>
          <span class="ap-actions">
            <button type="button" class="btn ghost admin-btn-sm" data-ap-act="unlisted-link" data-index="${index}">Link to a hospital</button>
            <button type="button" class="btn primary admin-btn-sm" data-ap-act="unlisted-add" data-index="${index}">Add to list</button>
          </span>
        </div>`).join("")}</div>
    </section>` : "";
  const rows = shown.length ? shown.map((h) => `
    <button type="button" class="ap-row" data-ap-act="hospital-edit" data-id="${apEsc(h.id)}">
      <span class="ap-row-main"><b>${apEsc(h.name)}</b>
        <small class="subtle">${[h.name_ar, h.governorate, kindLabel[h.kind] || h.kind].filter(Boolean).map(apEsc).join(" · ")}</small></span>
      <span class="ap-row-side">${h.is_active ? "" : `<span class="ap-pill is-muted">Hidden</span>`}</span>
    </button>`).join("") : `<p class="subtle">No hospitals match.</p>`;
  return `${unlisted}<section class="ap-block"><h4>${page.query ? `${shown.length} of ${page.list.length}` : `${page.list.length} hospitals`}</h4><div class="ap-list">${rows}</div></section>`;
}

function paintAdminHospitals() {
  const body = appEl?.querySelector("[data-ap-hospitals-body]");
  if (body) body.innerHTML = renderAdminHospitalsBody();
}

async function loadAdminHospitals() {
  const page = adminHospitalsPage;
  const client = getSupabaseAuthClient();
  if (page.loading || !client) return;
  page.loading = true;
  try {
    const [list, unlisted] = await Promise.all([
      client.from("hospitals").select(HOSPITAL_COLUMNS).order("name").limit(2000),
      client.rpc("admin_list_unlisted_hospitals"),
    ]);
    if (list.error) throw list.error;
    page.list = list.data || [];
    page.unlisted = unlisted.error ? [] : (unlisted.data || []);
    page.error = "";
    page.loadedAt = Date.now();
  } catch (error) {
    page.error = apErrorText(error, "Could not load the hospitals.");
  } finally {
    page.loading = false;
  }
  paintAdminHospitals();
}

// Add or edit one hospital. Resolves with the saved row, or null.
async function apEditHospital(hospital = null, presetName = "") {
  const h = hospital || { name: presetName, kind: "government", is_active: true, sort_order: 100 };
  const { value, form } = await apModal({
    title: hospital ? "Edit hospital" : "Add hospital",
    body: `
      <label>Name (English)<input name="name" value="${apEsc(h.name || "")}" maxlength="160" required /></label>
      <label>Name (Arabic)<input name="name_ar" dir="rtl" value="${apEsc(h.name_ar || "")}" maxlength="160" /></label>
      <label>Governorate<input name="governorate" value="${apEsc(h.governorate || "")}" maxlength="60" /></label>
      <label>Governorate (Arabic)<input name="governorate_ar" dir="rtl" value="${apEsc(h.governorate_ar || "")}" maxlength="60" /></label>
      <label>Kind<select name="kind">${HOSPITAL_KINDS.map(([v, l]) => `<option value="${v}" ${h.kind === v ? "selected" : ""}>${l}</option>`).join("")}</select></label>
      <label>Order (lower shows first)<input name="sort_order" type="number" value="${apEsc(apNum(h.sort_order ?? 100))}" /></label>
      <label class="ap-chip-radio"><input type="checkbox" name="is_active" ${h.is_active !== false ? "checked" : ""}/> Shown to residents</label>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Save", value: "ok", kind: "primary" }],
    validate: (_v, f) => (String(f.elements.name.value || "").trim().length < 2 ? "Write the hospital's name." : ""),
  });
  if (value !== "ok") return null;
  const text = (field) => String(form.elements[field].value || "").trim() || null;
  const row = {
    name: text("name"),
    name_ar: text("name_ar"),
    governorate: text("governorate"),
    governorate_ar: text("governorate_ar"),
    kind: form.elements.kind.value,
    sort_order: Math.round(apNum(form.elements.sort_order.value)),
    is_active: form.elements.is_active.checked,
  };
  const client = getSupabaseAuthClient();
  const result = hospital
    ? await client.from("hospitals").update(row).eq("id", hospital.id).select(HOSPITAL_COLUMNS).single()
    : await client.from("hospitals").insert(row).select(HOSPITAL_COLUMNS).single();
  if (result.error) {
    toast(String(result.error.code) === "23505" ? "A hospital with this name is already in the list." : apErrorText(result.error));
    return null;
  }
  toast("Saved.");
  return result.data;
}

async function apLinkUnlisted(name, hospitalId) {
  const { data, error } = await getSupabaseAuthClient().rpc("admin_link_unlisted_hospital", { p_name: name, p_hospital_id: hospitalId });
  toast(error ? apErrorText(error) : apPlural(apNum(data), "1 resident moved.", "{count} residents moved."));
}

async function apPickHospitalForUnlisted(entry) {
  const options = (adminHospitalsPage.list || []).filter((h) => h.is_active)
    .map((h) => `<option value="${apEsc(h.id)}">${apEsc(h.name)}${h.governorate ? ` · ${apEsc(h.governorate)}` : ""}</option>`).join("");
  const { value, form } = await apModal({
    title: "Link to a hospital",
    subtitle: `Residents who typed “${entry.name}” move to the hospital you pick.`,
    body: `<label>Hospital<select name="hospital">${options}</select></label>`,
    actions: [{ label: "Cancel", value: "cancel" }, { label: "Move residents", value: "ok", kind: "primary" }],
  });
  if (value !== "ok") return;
  await apLinkUnlisted(entry.name, form.elements.hospital.value);
}

function wireAdminHospitals() {
  const section = appEl?.querySelector("#admin-hospitals-section");
  if (!section) return;
  if (!section.dataset.apWired) {
    section.dataset.apWired = "1";
    section.querySelector("[data-ap-hospital-search]")?.addEventListener("input", (event) => {
      adminHospitalsPage.query = event.currentTarget.value;
      paintAdminHospitals();
    });
    section.addEventListener("click", async (event) => {
      const button = event.target.closest("[data-ap-act]");
      if (!button) return;
      const act = button.getAttribute("data-ap-act");
      const page = adminHospitalsPage;
      if (act === "hospitals-refresh") {
        loadAdminHospitals();
        return;
      }
      if (act === "hospital-add") {
        if (await apEditHospital()) loadAdminHospitals();
      } else if (act === "hospital-edit") {
        const hospital = (page.list || []).find((h) => h.id === button.getAttribute("data-id"));
        if (hospital && await apEditHospital(hospital)) loadAdminHospitals();
      } else if (act === "unlisted-add") {
        const entry = page.unlisted[Number(button.getAttribute("data-index"))];
        if (!entry) return;
        const saved = await apEditHospital(null, entry.name);
        if (saved) {
          await apLinkUnlisted(entry.name, saved.id);
          loadAdminHospitals();
        }
      } else if (act === "unlisted-link") {
        const entry = page.unlisted[Number(button.getAttribute("data-index"))];
        if (!entry) return;
        await apPickHospitalForUnlisted(entry);
        loadAdminHospitals();
      }
    });
  }
  if (!adminHospitalsPage.loading && Date.now() - adminHospitalsPage.loadedAt > 5000) {
    loadAdminHospitals();
  }
}

// ── Coupon codes as a phone-shaped PDF (the app's data/coupon_pdf.dart) ────
// One card per code, the code alone on its line and printed without dashes
// (the server ignores them), so one long press on a phone selects all of it.
// Whole-course codes first, then module codes grouped by the set of modules
// they unlock. The browser's "Save as PDF" makes the file.
function couponPdfSections(rows, moduleTitles = {}) {
  const sections = [];
  const whole = rows.filter((row) => row.coupon_type !== "module_access");
  if (whole.length) sections.push({ title: "Whole course", unlocks: "The whole course", rows: whole });
  const byKey = new Map();
  for (const row of rows.filter((entry) => entry.coupon_type === "module_access")) {
    const key = [...(row.module_ids || [])].map(String).sort().join(",");
    byKey.set(key, [...(byKey.get(key) || []), row]);
  }
  const label = (key) => (key ? key.split(",").map((id) => moduleTitles[id] || id).join(" + ") : "Unspecified modules");
  [...byKey.entries()].sort((a, b) => label(a[0]).localeCompare(label(b[0]))).forEach(([key, list]) => {
    sections.push({ title: `Module: ${label(key)}`, unlocks: label(key), rows: list });
  });
  return sections;
}

function couponPdfCode(code) {
  return String(code || "").replace(/[^A-Za-z0-9]/g, "");
}

function printCouponCodesPdf(rows, { courseName = "Course", moduleTitles = {} } = {}) {
  const list = Array.isArray(rows) ? rows : [];
  if (!list.length) {
    toast("No new codes to download.");
    return;
  }
  const win = window.open("", "_blank");
  if (!win) {
    toast("Allow pop-ups for this site to download the PDF.");
    return;
  }
  const expires = list[0]?.expires_at ? apDate(list[0].expires_at) : "No expiry";
  const sections = couponPdfSections(list, moduleTitles).map((section) => `
    <h2>${apEsc(section.title)} <span>${section.rows.length}</span></h2>
    ${section.rows.map((row, index) => `
      <div class="code-card">
        <small>${index + 1} · Unlocks: ${apEsc(section.unlocks)}</small>
        <p class="code">${apEsc(couponPdfCode(row.coupon_code))}</p>
      </div>`).join("")}`).join("");
  win.document.write(`<!DOCTYPE html><html><head><meta charset="utf-8"><title>${apEsc(courseName)} — coupon codes</title>
    <style>
      @page { size: 420pt 860pt; margin: 22pt; }
      body { font-family: Figtree, system-ui, sans-serif; color: #102a43; margin: 0; }
      header { background: #177e89; color: #fff; border-radius: 14px; padding: 14px 16px; margin-bottom: 14px; }
      header h1 { margin: 0 0 4px; font-size: 20px; } header p { margin: 0; opacity: 0.9; font-size: 12px; }
      h2 { font-size: 14px; margin: 18px 0 8px; } h2 span { color: #486581; font-weight: 500; }
      .code-card { border: 1px solid #d5dee5; border-radius: 12px; padding: 10px 12px; margin-bottom: 8px; break-inside: avoid; }
      .code-card small { color: #486581; font-size: 10px; }
      .code { font-family: ui-monospace, Menlo, monospace; font-size: 20px; font-weight: 700; letter-spacing: 1px; margin: 4px 0 0; user-select: all; }
    </style></head><body>
    <header><h1>${apEsc(courseName)}</h1><p>${list.length} coupon codes · Expires: ${apEsc(expires)} · Each code works once</p></header>
    ${sections}
    <script>window.onload=function(){window.print();};<\/script>
    </body></html>`);
  win.document.close();
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { apBuildOverview, apReport, apParsePrice, apMoney, apDuration, apHospitalMatches, couponPdfSections, couponPdfCode };
}
