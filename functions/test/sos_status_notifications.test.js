"use strict";
const {test} = require("node:test");
const assert = require("node:assert/strict");
const {stopSosAlarm} = require("../sos_status_notifications");
const {sosDeviceBatches, sosStartPayload} = require("../sos_delivery");

test("sends data-only SOS to Android devices with loop support", () => {
  const documents = [
    {token: "new", platform: "android", sosLoop: true},
    {token: "new", platform: "android"},
    {token: "old", platform: "android"},
  ].map((value) => ({data: () => value}));
  const batches = sosDeviceBatches(documents);
  assert.deepEqual(batches, [
    {tokens: ["old"], loop: false},
    {tokens: ["new"], loop: true},
  ]);
  const message = {
    tokens: ["new"], notification: {title: "SOS", body: "Help"},
    data: {type: "sos", alertId: "alert"},
  };
  assert.equal(sosStartPayload(message, true).notification, undefined);
  assert.equal(sosStartPayload(message, true).data.title, "SOS");
  assert.equal(sosStartPayload(message, false), message);
});

test("does not process active or obsolete progress states", async () => {
  for (const status of ["active", "enRoute", "arrived"]) {
    await stopSosAlarm({}, {}, "alert", {status, elderUserId: "elder"});
  }
});

async function stopAlarmForAlert(status) {
  const records = new Map();
  const sent = [];
  const alert = {status, elderUserId: "elder", acknowledgedById: "first"};
  const outbox = {set: async (value) => records.set("outbox", value)};
  const alertRef = {collection: () => ({doc: () => outbox})};
  const links = [
    {status: "accepted", childId: "first"}, {status: "accepted", childId: "second"},
    {status: "pending", childId: "third"},
  ];
  const db = {
    runTransaction: async (fn) => fn({
      get: async (ref) => ({data: () => ref === alertRef ? alert : records.get("outbox")}),
      set: (_, value) => records.set("outbox", value),
    }),
    collection: (name) => {
      if (name === "sos_alerts") return {doc: () => alertRef};
      return {where: (field, operator, value) => ({get: async () => {
        if (name === "care_relationships") return {docs: links.map((link) => ({data: () => link}))};
        assert.equal(operator, "in");
        assert.deepEqual(value, ["first", "second"]);
        return {docs: [
          {token: "actor-device", platform: "android", sosLoop: true},
          {token: "other-device", platform: "android", sosLoop: true},
          {token: "other-device", platform: "android", sosLoop: true},
          {token: "other-ios", platform: "ios"},
        ].map((device) => ({data: () => device}))};
      }})};
    },
  };
  const messaging = {sendEachForMulticast: async (message) => { sent.push(message); return {failureCount: 0}; }};
  await stopSosAlarm(db, messaging, "alert", alert);
  await stopSosAlarm(db, messaging, "alert", alert);
  return sent;
}

for (const status of ["acknowledged", "cancelled", "resolved"]) {
  test(`sends only a silent alarm stop to all compatible devices for ${status}`, async () => {
    assert.deepEqual(await stopAlarmForAlert(status), [{
      tokens: ["actor-device", "other-device"],
      data: {type: "sos_alarm_stop", alertId: "alert"},
      android: {priority: "high"},
    }]);
  });
}
