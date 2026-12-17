'use strict';

// Adapt both flattened v1 and nested protobuf v2 TikTok LIVE chat payloads.
// Never fabricate a username or a comment.
function firstText(...values) {
  for (const value of values) {
    if (typeof value === 'string' && value.trim()) return value.trim();
    if ((typeof value === 'number' && Number.isFinite(value)) || typeof value === 'bigint') return String(value);
  }
  return '';
}
// TikTok username (@id): letters, digits, '.', '_', max 24 chars.
// Never use sec_uid (MS4wLj...), numeric user/room ids or other long codes.
function pickUsername(...values) {
  for (const value of values) {
    if (typeof value !== 'string') continue;
    const v = value.trim().replace(/^@+/, '');
    if (!v || v.startsWith('MS4wLj') || /^\d{12,}$/.test(v)) continue;
    if (/^[A-Za-z0-9._]{1,24}$/.test(v)) return v;
  }
  return '';
}
// First usable avatar URL across v1 (profilePictureUrl) and v2 protobuf shapes.
function pickAvatar(user, data) {
  const lists = [
    user.profilePictureUrl, data.profilePictureUrl,
    user.avatarThumb?.urlList, user.avatarThumb?.url,
    user.profilePicture?.urlList, user.profilePicture?.url,
    user.avatarMedium?.urlList, user.avatarLarge?.urlList,
    data.userDetails?.profilePictureUrls,
  ];
  for (const v of lists) {
    for (const u of Array.isArray(v) ? v : [v]) {
      if (typeof u === 'string' && /^https?:\/\//.test(u) && !u.includes('.heic')) return u;
    }
  }
  return '';
}
function normalizeChat(event, receivedAt = Date.now()) {
  if (!event || typeof event !== 'object') return null;
  const data = event.data && typeof event.data === 'object' && event.event === 'chat'
    ? event.data : event;
  const user = data.user && typeof data.user === 'object' ? data.user : {};
  const comment = firstText(data.content, data.comment, data.text, data.message?.content);
  if (!comment) return null;

  const username = pickUsername(user.uniqueId, user.displayId, data.uniqueId,
    data.unique_id, data.displayId);
  const userId = firstText(user.id, user.userId, data.userId, data.user_id);
  const nickname = firstText(user.nickname, data.nickname, username) || 'Người xem TikTok';
  const msgId = firstText(data.common?.msgId, data.msgId, data.messageId, data.id)
    || 'relay_' + receivedAt;
  return {
    type: 'chat',
    msg_id: msgId,
    unique_id: username,
    avatar_url: pickAvatar(user, data),
    user_id: userId,
    nickname,
    comment,
    t_relay_recv: receivedAt,
  };
}
module.exports = { normalizeChat, firstText, pickUsername, pickAvatar };
