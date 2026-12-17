"use strict";

const {sosDeviceBatches} = require("./sos_delivery");

const alarmStopStatuses = new Set(["acknowledged", "cancelled", "resolved"]);

// Shared by the Node watcher and the Firebase trigger. A per-alert outbox
// prevents both configured backends from stopping the same alarm concurrently.
async function stopSosAlarm(db, messaging, alertId, alert) {
  if (!alarmStopStatuses.has(alert.status) || !alert.elderUserId) return;
  const alertRef = db.collection("sos_alerts").doc(alertId);
  const outbox = alertRef.collection("status_notifications").doc(alert.status);
  const claimed = await db.runTransaction(async (tx) => {
    const current = await tx.get(alertRef);
    const existing = await tx.get(outbox);
    if (current.data()?.status !== alert.status) return false;
    const state = existing.data();
    if (state?.sent || state?.leaseUntil > Date.now()) return false;
    tx.set(outbox, {leaseUntil: Date.now()+60000, sent: false});
    return true;
  });
  if (!claimed) return;
  try {
    const links = await db.collection("care_relationships")
      .where("elderId", "==", alert.elderUserId).get();
    const recipients = [...new Set(links.docs.map((doc) => doc.data())
      .filter((link) => link.status === "accepted" && link.childId)
      .map((link) => link.childId))];
    const alarmDevices = [];
    for (let index = 0; index < recipients.length; index += 30) {
      const docs = await db.collection("fcm_tokens")
        .where("userId", "in", recipients.slice(index, index + 30)).get();
      alarmDevices.push(...docs.docs);
    }
    for (const batch of sosDeviceBatches(alarmDevices)) {
      if (!batch.loop) continue;
      await messaging.sendEachForMulticast({
        tokens: batch.tokens,
        data: {type: "sos_alarm_stop", alertId},
        android: {priority: "high"},
      });
    }
    await outbox.set({sent: true, leaseUntil: 0, processedAt: Date.now()});
  } catch (error) {
    await outbox.set({sent: false, leaseUntil: 0}).catch(() => {});
    throw error;
  }
}

module.exports = {stopSosAlarm};
