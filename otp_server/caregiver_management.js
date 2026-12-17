"use strict";

const {FieldValue} = require("firebase-admin/firestore");

function fail(statusCode, message) {
  throw Object.assign(new Error(message), {statusCode});
}

function validId(value) {
  if (typeof value !== "string" || value.length === 0 || value.length > 128 || value.includes("/") ||
      value === "." || value === ".." || /^__.*__$/.test(value)) {
    fail(400, "Tài khoản không hợp lệ.");
  }
  return value;
}

function registerCaregiverManagement(app, db, authenticatedUser) {
  const users = db.collection("users");
  const accountLinks = db.collection("account_links");
  const directory = db.collection("user_directory");
  const relationships = db.collection("care_relationships");
  const requests = db.collection("caregiver_revocation_requests");
  const appointments = db.collection("medical_appointments");

  const relation = (elderId, memberId) =>
    relationships.doc(`${elderId}_${memberId}`);
  const active = (snapshot, elderId, memberId) =>
    snapshot.data()?.status === "accepted" &&
    snapshot.data().elderId === elderId &&
    snapshot.data().childId === memberId;

  function endpoint(handler) {
    return async (request, response) => {
      try {
        const {uid} = await authenticatedUser(request);
        const elderId = validId(request.params.elderId);
        return response.json(await handler(request, uid, elderId));
      } catch (error) {
        const status = error.statusCode || (error.code?.startsWith?.("auth/") ? 401 : 500);
        if (status === 500) console.error("Caregiver management:", error);
        return response.status(status).json({
          message: error.statusCode ? error.message : status === 401
            ? "Phiên đăng nhập không hợp lệ."
            : "Không thể xử lý yêu cầu. Vui lòng thử lại.",
        });
      }
    };
  }

  async function requireOwner(read, uid, elderId) {
    if (uid !== elderId || (await read(users.doc(uid))).data()?.role !== "elder") {
      fail(403, "Chỉ người cao tuổi có thể thực hiện thao tác này.");
    }
  }

  async function isLinkedRelative(read, uid, elderId) {
    const [profile, link] = await Promise.all([
      read(users.doc(uid)),
      read(relation(elderId, uid)),
    ]);
    return profile.data()?.role === "child" && active(link, elderId, uid);
  }

  const base = "/caregiver-management/:elderId";
  app.get(base, endpoint(async (_request, uid, elderId) => {
    return db.runTransaction(async (transaction) => {
      const read = (ref) => transaction.get(ref);
      const owner = uid === elderId;
      if (owner) {
        await requireOwner(read, uid, elderId);
      } else if (!(await isLinkedRelative(read, uid, elderId))) {
        fail(403, "Chỉ người thân đã liên kết có thể xem danh sách.");
      }

      const [links, schedules, decisions] = await Promise.all([
        read(relationships.where("elderId", "==", elderId)),
        read(appointments.where("elderUserId", "==", elderId)),
        read(requests.where("elderId", "==", elderId)),
      ]);
      const members = await Promise.all(links.docs
        .map((doc) => doc.data())
        .filter((link) => link.status === "accepted" && link.childId)
        .map(async (link) => {
          const profile = (await read(users.doc(link.childId))).data();
          if (profile?.role !== "caregiver") return null;
          const member = {
            id: link.childId,
            name: profile.fullName || "Chưa có tên",
          };
          return {
            ...member,
            sharingScope: "Dữ liệu chăm sóc được chia sẻ qua liên kết",
            linkedAt: link.createdAt?.toMillis() ?? null,
            appointments: schedules.docs.map((doc) => doc.data())
              .filter((item) => item.status === "accepted" && item.assigneeId === link.childId)
              .map((item) => ({
                title: item.title,
                scheduledAt: item.scheduledAt?.toMillis() ?? null,
              })),
          };
        }));
      return {
        caregivers: members.filter(Boolean),
        revoked: decisions.docs
          .map((doc) => doc.data())
          .filter((item) => ["approved", "revoked"].includes(item.status) && (owner || item.decidedBy === uid || item.requestedBy === uid))
          .map((item) => ({
            name: item.caregiverName || "Người chăm sóc",
            decidedAt: item.decidedAt?.toMillis() ?? null,
          }))
          .sort((a, b) => (b.decidedAt ?? 0) - (a.decidedAt ?? 0)),
      };
    }, {readOnly: true});
  }));

  app.post(`${base}/caregivers`, endpoint(async (request, uid, elderId) => {
    const phone = typeof request.body?.phoneNumber === "string"
      ? request.body.phoneNumber.replace(/\s/g, "")
      : "";
    if (!/^0\d{9}$/.test(phone)) {
      fail(400, "Số điện thoại phải đủ 10 chữ số và bắt đầu bằng 0.");
    }
    const normalizedPhone = `+84${phone.substring(1)}`;

    await db.runTransaction(async (transaction) => {
      const read = (ref) => transaction.get(ref);
      if (!(await isLinkedRelative(read, uid, elderId))) {
        fail(403, "Chỉ người thân đã liên kết có thể thêm người chăm sóc.");
      }

      const [elder, account] = await Promise.all([
        read(users.doc(elderId)),
        read(directory.doc(normalizedPhone)),
      ]);
      const caregiverId = account.data()?.uid;
      if (!caregiverId) fail(404, "Không tìm thấy tài khoản theo số điện thoại này.");
      const [caregiver, relationship, invitations] = await Promise.all([
        read(users.doc(caregiverId)),
        read(relation(elderId, caregiverId)),
        read(accountLinks.where("childId", "==", caregiverId)),
      ]);
      const profile = caregiver.data();
      const elderProfile = elder.data();
      if (profile?.role !== "caregiver" || profile.phoneNumber !== normalizedPhone) {
        fail(400, "Số điện thoại này không thuộc tài khoản người chăm sóc.");
      }
      if (elderProfile?.role !== "elder" || !elderProfile.phoneNumber) {
        fail(404, "Không tìm thấy tài khoản người cao tuổi.");
      }

      const history = invitations.docs.filter((doc) => doc.data().elderId === elderId);
      if (relationship.data() != null) {
        fail(409, "Người chăm sóc này đã liên kết.");
      }

      const accepted = history.filter((doc) => doc.data().status === "accepted");
      const pending = history.filter((doc) => doc.data().status === "pending");
      // A previously accepted request can survive while its access record
      // is missing. Reuse it only after the explicit add has passed all checks.
      const existing = accepted[0] ?? pending[0];
      const inviteData = {
        elderId,
        elderName: elderProfile.fullName || "Người cao tuổi",
        elderPhone: elderProfile.phoneNumber,
        elderGender: elderProfile.gender || null,
        childId: caregiverId,
        childName: profile.fullName || "Người chăm sóc",
        childPhone: normalizedPhone,
        relationship: "Người chăm sóc",
        invitedById: uid,
        status: "accepted",
        updatedAt: FieldValue.serverTimestamp(),
      };
      const invitation = existing?.ref ??
        accountLinks.doc(`caregiver_${elderId}_${caregiverId}_${history.length}`);
      if (existing) {
        transaction.update(invitation, inviteData);
      } else {
        transaction.create(invitation, {
          ...inviteData,
          createdAt: FieldValue.serverTimestamp(),
        });
      }
      for (const stale of pending) {
        if (stale.ref.id === invitation.id) continue;
        transaction.update(stale.ref, {
          status: "cancelled",
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      transaction.create(relation(elderId, caregiverId), {
        elderId,
        childId: caregiverId,
        invitationId: invitation.id,
        status: "accepted",
        createdAt: FieldValue.serverTimestamp(),
      });
    });
    return {ok: true};
  }));


  app.post(`${base}/caregivers/:memberId/revocation`, endpoint(async (request, uid, elderId) => {
    const memberId = validId(request.params.memberId);
    if (request.body?.action !== "remove") fail(400, "Thao tác không hợp lệ.");

    await db.runTransaction(async (transaction) => {
      const read = (ref) => transaction.get(ref);
      if (!(await isLinkedRelative(read, uid, elderId))) {
        fail(403, "Chỉ người thân đã liên kết có thể gỡ người chăm sóc.");
      }
      const linkRef = relation(elderId, memberId);
      const [link, profile] = await Promise.all([read(linkRef), read(users.doc(memberId))]);
      if (!active(link, elderId, memberId) || profile.data()?.role !== "caregiver") {
        fail(404, "Người chăm sóc chưa liên kết.");
      }

      const invitationId = link.data().invitationId;
      const assigned = await read(appointments.where("elderUserId", "==", elderId));
      for (const item of assigned.docs) {
        const schedule = item.data();
        if (schedule.assigneeId !== memberId ||
            !["accepted", "assigned"].includes(schedule.status)) continue;
        transaction.update(item.ref, {
          status: "unassigned",
          assigneeId: null,
          assigneeName: null,
          acceptedAt: FieldValue.delete(),
          releasedById: uid,
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      transaction.update(accountLinks.doc(invitationId), {
        status: "revoked",
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.delete(linkRef);
      transaction.set(requests.doc(invitationId), {
        elderId,
        caregiverId: memberId,
        caregiverName: profile.data().fullName || "Người chăm sóc",
        status: "revoked",
        decidedBy: uid,
        decidedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
    });
    return {ok: true};
  }));
}

module.exports = {registerCaregiverManagement};
