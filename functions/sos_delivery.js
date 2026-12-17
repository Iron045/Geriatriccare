"use strict";

function sosDeviceBatches(documents) {
  const groups = [new Set(), new Set()];
  const loopingTokens = new Set();
  for (const document of documents) {
    const {token, platform, sosLoop} = document.data();
    if (token && platform === "android" && sosLoop === true) loopingTokens.add(token);
  }
  for (const document of documents) {
    const {token} = document.data();
    if (token) groups[Number(loopingTokens.has(token))].add(token);
  }
  return groups.flatMap((group, mode) => {
    const tokens = [...group];
    const batches = [];
    for (let start = 0; start < tokens.length; start += 500) {
      batches.push({tokens: tokens.slice(start, start + 500), loop: mode === 1});
    }
    return batches;
  });
}

function sosStartPayload(message, loop) {
  if (!loop) return message;
  return {
    tokens: message.tokens,
    data: {...message.data, ...message.notification},
    android: {priority: "high", ttl: 60000},
  };
}

module.exports = {sosDeviceBatches, sosStartPayload};
