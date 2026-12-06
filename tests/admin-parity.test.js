// The payment-link insight rules, ported with the app's cases
// (Medbank-App test/features/admin/admin_payment_links_test.dart).
const test = require("node:test");
const assert = require("node:assert/strict");
const { apBuildOverview, apParsePrice, apMoney, apReport } = require("../admin-parity.js");

const now = new Date(2026, 11, 6, 12);
const HOUR = 3600 * 1000;

function order(id, {
  course = "c1", owner = "lect", student = "s1", status = "pending", amount = 500,
  ago = 2 * HOUR, reviewedAfter = null, hash = null, reference = null, note = null,
} = {}) {
  const submitted = new Date(now.getTime() - ago);
  return {
    id, course_id: course, course_name: `Course ${course}`, owner_id: owner, student_id: student,
    student_name: `Student ${student}`, amount, currency: "EGP", method: "instapay", sender_name: "Sender",
    proof_path: `${student}/orders/${id}.jpg`, proof_hash: hash, reference_key: reference, status,
    submitted_at: submitted.toISOString(),
    reviewed_at: reviewedAfter === null ? null : new Date(submitted.getTime() + reviewedAfter).toISOString(),
    review_note: note,
  };
}

function overview(orders, courses, creators) {
  return apBuildOverview({
    orders,
    courses: courses || [{ course_id: "c1", course_name: "Course c1", owner_id: "lect", sales_mode: "payment_link", full_price: 500, priced_chapters: 0 }],
    creators: creators || [{ id: "lect", name: "Dr. Lect", has_payout_name: true, has_instapay: true }],
  }, now);
}

test("money, rates and the median review time", () => {
  const o = overview([
    order("a", { status: "approved", reviewedAfter: HOUR }),
    order("b", { status: "approved", reviewedAfter: 3 * HOUR }),
    order("c", { status: "rejected", reviewedAfter: 50 * HOUR }),
    order("d", { status: "expired", ago: 96 * HOUR }),
    order("e", { status: "expired", note: "COURSE_ENDED" }),
    order("f", { amount: 300 }),
  ]);
  assert.equal(o.stats.approvedTotal, 1000);
  assert.equal(o.stats.thisMonthTotal, 1000);
  assert.equal(o.stats.pendingCount, 1);
  assert.equal(o.stats.pendingTotal, 300);
  assert.equal(o.stats.lapsedCount, 1);
  assert.equal(o.stats.approvalRate, 0.5);
  assert.equal(o.stats.medianReview, 3 * HOUR);
});

test("a waiting payment with under a day left comes first", () => {
  const o = overview([order("fresh"), order("old", { ago: 70 * HOUR })]);
  assert.equal(o.attention[0].kind, "expiringSoon");
  assert.equal(o.attention[0].orderId, "old");
  assert.equal(o.attention[0].duration, 2 * HOUR);
  assert.equal(o.attention.filter((a) => a.kind === "expiringSoon").length, 1);
});

test("the same screenshot or reference is flagged, on every order", () => {
  const o = overview([
    order("a", { student: "s1", hash: "h1", status: "approved" }),
    order("b", { student: "s2", hash: "h1" }),
    order("c", { student: "s3", reference: "tx1" }),
    order("d", { student: "s4", reference: "tx1", status: "rejected" }),
    order("e", { student: "s5", hash: "h2" }),
  ]);
  assert.equal(o.duplicates.length, 2);
  const shot = o.attention.find((a) => a.kind === "sameScreenshot");
  assert.equal(shot.count, 2);
  assert.equal(shot.hasWaitingOrder, true);
  assert.equal(o.orderById("a").sameScreenshot, true);
  assert.equal(o.orderById("d").sameReference, true);
  assert.equal(o.orderById("e").sameScreenshot || o.orderById("e").sameReference, false);
  assert.equal(o.duplicatesOf(o.orderById("b"))[0].orders.length, 2);
});

test("a student rejected twice is a pattern; once is not", () => {
  const o = overview([
    order("a", { student: "s1", status: "rejected" }),
    order("b", { student: "s1", status: "rejected" }),
    order("c", { student: "s2", status: "rejected" }),
  ]);
  const items = o.attention.filter((a) => a.kind === "repeatRejections");
  assert.equal(items.length, 1);
  assert.equal(items[0].studentId, "s1");
  assert.equal(items[0].count, 2);
});

test("a link course with no price, a lecturer with no way to be paid", () => {
  const o = overview([], [
    { course_id: "c2", course_name: "Physiology", owner_id: "new", sales_mode: "both", full_price: null, priced_chapters: 0 },
    { course_id: "c3", course_name: "Coupons only", owner_id: "new", sales_mode: "coupons" },
  ], [{ id: "new", name: "Dr. New", has_payout_name: true }]);
  assert.deepEqual(o.attention.map((a) => a.kind), ["noPayout", "noPrices"]);
  assert.equal(o.attention[1].courseId, "c2");
  assert.equal(o.attention[0].count, 1);
});

test("slow lecturers and lapsed payments", () => {
  const o = overview([
    order("a", { status: "approved", reviewedAfter: 40 * HOUR }),
    order("b", { status: "rejected", reviewedAfter: 30 * HOUR }),
    order("c", { status: "expired", ago: 120 * HOUR }),
  ]);
  const slow = o.attention.filter((a) => a.kind === "slowReviewer");
  assert.equal(slow.length, 1);
  assert.equal(slow[0].duration, 35 * HOUR);
  assert.equal(o.attention.filter((a) => a.kind === "lapsedOrders")[0].count, 1);
  assert.equal(o.creatorSummaries[0].creator.id, "lect");
});

test("a report owes the due amount minus the discount and what was paid", () => {
  const r = apReport({ amount_due: 1000, amount_received: 300, discount_amount: 100, payment_status: "partial" });
  assert.equal(r.amountOwed, 900);
  assert.equal(r.amountRemaining, 600);
  assert.equal(apParsePrice("1,000.555"), 1000.56);
  assert.equal(apParsePrice("-1"), null);
  assert.equal(apMoney(1250, "EGP"), "1,250 EGP");
});
