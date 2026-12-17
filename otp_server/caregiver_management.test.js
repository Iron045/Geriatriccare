"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");
const {FieldValue} = require("firebase-admin/firestore");
const {registerCaregiverManagement} = require("./caregiver_management");

const base = "/caregiver-management/:elderId";
const revocation = `${base}/caregivers/:memberId/revocation`;

function fixture() {
  const documents = new Map([
    ["users/elder", {role: "elder", phoneNumber: "+84912345670"}],
    ["users/relative", {role: "child"}],
    ["users/caregiver", {role: "caregiver", fullName: "Người chăm sóc"}],
    ["users/outsider", {role: "child", phoneNumber: "+84912345672"}],
    ["users/newCaregiver", {role: "caregiver", phoneNumber: "+84912345671", fullName: "Người chăm sóc mới"}],
    ["user_directory/+84912345671", {uid: "newCaregiver"}],
    ["user_directory/+84912345672", {uid: "outsider"}],
    ["care_relationships/elder_relative", {
      elderId: "elder", childId: "relative", status: "accepted", invitationId: "relativeLink",
    }],
    ["care_relationships/elder_caregiver", {
      elderId: "elder", childId: "caregiver", status: "accepted", invitationId: "caregiverLink",
      canManageCaregivers: false,
    }],
    ["account_links/caregiverLink", {status: "accepted"}],
    ["medical_appointments/assigned", {
      elderUserId: "elder", assigneeId: "caregiver", status: "accepted",
    }],
    ["medical_appointments/completed", {
      elderUserId: "elder", assigneeId: "caregiver", status: "completed",
    }],
  ]);
  const resolveFields = (data) => Object.fromEntries(Object.entries(data).map(([key, value]) =>
    [key, value?.isEqual?.(FieldValue.serverTimestamp()) ? {toMillis: () => 123} : value]));
  const snapshot = (path) => ({data: () => documents.get(path), ref: {path, id: path.split("/").at(-1)}});
  const db = {
    collection: (name) => ({
      doc: (id) => ({id, path: `${name}/${id}`}),
      where: (field, _operator, value) => ({name, field, value}),
    }),
    async runTransaction(run) {
      const writes = [];
      const result = await run({
        async get(ref) {
          assert.equal(writes.length, 0, "Transaction reads precede writes");
          if (ref.path) return snapshot(ref.path);
          return {docs: [...documents]
            .filter(([path, data]) => path.startsWith(`${ref.name}/`) && data[ref.field] === ref.value)
            .map(([path]) => snapshot(path))};
        },
        create: (ref, data) => writes.push(() => {
          assert.equal(documents.has(ref.path), false);
          documents.set(ref.path, resolveFields(data));
        }),
        set: (ref, data, options) => writes.push(() => documents.set(ref.path, {
          ...(options?.merge ? documents.get(ref.path) : {}),
          ...resolveFields(data),
        })),
        update: (ref, data) => writes.push(() =>
          documents.set(ref.path, {...documents.get(ref.path), ...resolveFields(data)})),
        delete: (ref) => writes.push(() => documents.delete(ref.path)),
      });
      for (const write of writes) write();
      return result;
    },
  };
  const routes = new Map();
  const register = (path, handler) => routes.set(path, handler);
  registerCaregiverManagement({get: register, post: register}, db, async (request) => ({uid: request.uid}));

  async function call(path, uid, body, elderId = "elder", memberId = "caregiver", invitationId) {
    let status = 200;
    const response = {
      status(code) {
        status = code;
        return this;
      },
      json(data) {
        return {status, data};
      },
    };
    return routes.get(path)({uid, params: {elderId, memberId, invitationId}, body}, response);
  }

  return {call, documents};
}

test("linked relatives can manage without an extra grant", async () => {
  const {call} = fixture();
  assert.equal((await call(base, "relative")).status, 200);
  assert.equal((await call(base, "caregiver")).status, 403);
  assert.equal((await call(base, "outsider")).status, 403);
  const list = await call(base, "relative");
  assert.deepEqual(list.data.caregivers.map((member) => member.id), ["caregiver"]);
  assert.equal((await call(base, "relative", null, "otherElder")).status, 403);
  assert.equal((await call(revocation, "outsider", {action: "remove"})).status, 403);
});

test("only a linked relative removes a caregiver and releases only open appointments", async () => {
  const {call, documents} = fixture();
  const removal = {action: "remove"};
  assert.equal((await call(revocation, "caregiver", removal)).status, 403);
  assert.equal((await call(revocation, "elder", removal)).status, 403);
  assert.equal((await call(revocation, "relative", {action: "approve"})).status, 400);
  assert.equal((await call(revocation, "relative", removal)).status, 200);
  assert.equal(documents.has("care_relationships/elder_caregiver"), false);
  assert.equal(documents.get("account_links/caregiverLink").status, "revoked");
  assert.equal(documents.get("caregiver_revocation_requests/caregiverLink").decidedBy, "relative");
  assert.equal(documents.get("medical_appointments/assigned").status, "unassigned");
  assert.equal(documents.get("medical_appointments/completed").assigneeId, "caregiver");
  const list = (await call(base, "relative")).data;
  assert.deepEqual(list.caregivers, []);
  assert.deepEqual(list.revoked, [{name: "Người chăm sóc", decidedAt: 123}]);
  assert.equal((await call(revocation, "relative", removal)).status, 404);
});

test("a linked relative adds a caregiver immediately and cannot create duplicates", async () => {
  const {call, documents} = fixture();
  const path = `${base}/caregivers`;
  const phone = {phoneNumber: "0912 345 671"};
  assert.equal((await call(path, "relative", {phoneNumber: "123"})).status, 400);
  assert.equal((await call(path, "elder", phone)).status, 403);
  assert.equal((await call(path, "outsider", phone)).status, 403);
  assert.equal((await call(path, "caregiver", phone)).status, 403);
  assert.equal((await call(path, "relative", phone, "otherElder")).status, 403);
  assert.equal((await call(path, "relative", {phoneNumber: "0912345672"})).status, 400);
  assert.equal((await call(path, "relative", {phoneNumber: "0912345679"})).status, 404);

  assert.equal((await call(path, "relative", phone)).status, 200);
  const invitationId = "caregiver_elder_newCaregiver_0";
  const invitation = documents.get(`account_links/${invitationId}`);
  assert.equal(invitation.status, "accepted");
  assert.equal(invitation.invitedById, "relative");
  assert.equal(invitation.elderPhone, "+84912345670");
  assert.equal(invitation.childPhone, "+84912345671");
  assert.equal(documents.get("care_relationships/elder_newCaregiver").invitationId, invitationId);
  assert.equal((await call(path, "relative", phone)).status, 409);

  assert.equal((await call(revocation, "relative", {action: "remove"}, "elder", "newCaregiver")).status, 200);
  assert.equal((await call(path, "relative", phone)).status, 200);
  assert.equal(documents.get(`account_links/${invitationId}`).status, "revoked");
  assert.equal(documents.get("account_links/caregiver_elder_newCaregiver_1").status, "accepted");
});

test("adding by phone can finish a legacy pending invitation", async () => {
  const {call, documents} = fixture();
  documents.set("account_links/pendingCaregiver", {
    status: "pending", elderId: "elder", childId: "newCaregiver",
  });
  assert.equal((await call(`${base}/caregivers`, "relative", {phoneNumber: "0912345671"})).status, 200);
  assert.equal(documents.get("account_links/pendingCaregiver").status, "accepted");
  assert.equal(documents.get("care_relationships/elder_newCaregiver").invitationId, "pendingCaregiver");
});

test("an explicit add repairs a legacy accepted request missing its access record", async () => {
  const {call, documents} = fixture();
  documents.set("account_links/acceptedCaregiver", {
    status: "accepted", elderId: "elder", childId: "newCaregiver",
  });
  const path = `${base}/caregivers`;
  const phone = {phoneNumber: "0912345671"};

  assert.equal((await call(path, "outsider", phone)).status, 403);
  assert.equal(documents.has("care_relationships/elder_newCaregiver"), false);
  assert.equal((await call(path, "relative", phone)).status, 200);
  assert.equal(documents.get("care_relationships/elder_newCaregiver").invitationId, "acceptedCaregiver");
  assert.equal(documents.get("account_links/acceptedCaregiver").status, "accepted");
  assert.equal((await call(path, "relative", phone)).status, 409);
});
