'use strict';

const os = require('os');
const { WebSocketServer } = require('ws');
const ttlc = require('tiktok-live-connector');
const { normalizeChat } = require('./comment_normalizer');

const PORT = Number(process.env.PORT || 8080);
const SIGN_API_KEY = process.env.TIKTOK_SIGN_API_KEY || undefined;

// Tương thích cả tiktok-live-connector v2.x (TikTokLiveConnection) và v1.x (WebcastPushConnection)
const ConnectionClass = ttlc.TikTokLiveConnection || ttlc.WebcastPushConnection;
const CHAT_EVENT = (ttlc.WebcastEvent && ttlc.WebcastEvent.CHAT) ? ttlc.WebcastEvent.CHAT : 'chat';
const STREAM_END_EVENT = (ttlc.ControlEvent && ttlc.ControlEvent.STREAM_END)
  ? ttlc.ControlEvent.STREAM_END
  : ((ttlc.WebcastEvent && ttlc.WebcastEvent.STREAM_END) ? ttlc.WebcastEvent.STREAM_END : 'streamEnd');
const DISCONNECTED_EVENT = (ttlc.ControlEvent && ttlc.ControlEvent.DISCONNECTED)
  ? ttlc.ControlEvent.DISCONNECTED
  : 'disconnected';
const ERROR_EVENT = (ttlc.ControlEvent && ttlc.ControlEvent.ERROR)
  ? ttlc.ControlEvent.ERROR
  : 'error';

function getLocalLanUrls(port) {
  // Listing LAN addresses is optional; restricted hosts must still start the relay.
  let nets;
  try { nets = os.networkInterfaces(); } catch (_) { return []; }
  const urls = [];
  for (const name of Object.keys(nets)) {
    for (const net of nets[name] || []) {
      if ((net.family === 'IPv4' || net.family === 4) && !net.internal) {
        urls.push(`ws://${net.address}:${port}`);
      }
    }
  }
  return urls;
}

// Tắt nén perMessageDeflate để triệt tiêu độ trễ CPU trên từng bình luận
const wss = new WebSocketServer({
  host: '0.0.0.0',
  port: PORT,
  perMessageDeflate: false,
});

wss.on('listening', () => {
  console.log('==========================================================');
  console.log(' CHOTLIVE RELAY v2.1 - TIEP NHAN BINH LUAN THOI GIAN THUC');
  console.log('==========================================================');
  const lanUrls = getLocalLanUrls(PORT);
  if (lanUrls.length > 0) {
    console.log(' Nhap 1 trong cac dia chi sau vao ung dung CHOTLIVE tren dien thoai (cung Wi-Fi):');
    for (const u of lanUrls) {
      console.log(`   👉  ${u}`);
    }
  } else {
    console.log(` Dang lang nghe tai: ws://0.0.0.0:${PORT}`);
  }
  console.log('==========================================================');
});

let seqCounter = 0;

wss.on('connection', (ws, req) => {
  // Bật TCP_NODELAY (tắt Nagle buffering) để đẩy gói tin qua Wi-Fi/LAN tức thì
  if (req && req.socket && typeof req.socket.setNoDelay === 'function') {
    req.socket.setNoDelay(true);
  }

  let tiktokConn = null;
  let activeUniqueId = '';

  const sendFast = (obj) => {
    if (ws.readyState === 1) {
      ws.send(JSON.stringify(obj));
    }
  };

  const cleanupTikTok = () => {
    if (tiktokConn) {
      try {
        tiktokConn.removeAllListeners();
        tiktokConn.disconnect();
      } catch (_) {}
      tiktokConn = null;
    }
  };

  ws.on('message', (rawBuf) => {
    let cmd;
    try {
      cmd = JSON.parse(rawBuf.toString());
    } catch (err) {
      sendFast({ type: 'status', state: 'error', message: 'Lệnh JSON không hợp lệ.' });
      return;
    }

    // 1. Phản hồi đồng bộ đồng hồ đo độ trễ (Clock Offset)
    if (cmd.action === 'ping') {
      sendFast({
        type: 'pong',
        client_ts: cmd.client_ts,
        server_ts: Date.now(),
      });
      return;
    }

    // 2. Kết nối phiên TikTok LIVE theo @uniqueId (không cần đăng nhập tài khoản)
    if (cmd.action === 'connect') {
      const cleanId = String(cmd.uniqueId || '')
        .trim()
        .replace(/^https?:\/\/(www\.)?tiktok\.com\/@/i, '')
        .replace(/\/live.*$/i, '')
        .replace(/^@/, '');

      if (!cleanId) {
        sendFast({
          type: 'status',
          state: 'error',
          message: 'Vui lòng nhập tên tài khoản TikTok đang phát LIVE.',
        });
        return;
      }

      cleanupTikTok();
      activeUniqueId = cleanId;

      sendFast({
        type: 'status',
        state: 'connecting',
        uniqueId: activeUniqueId,
        message: `Đang kết nối phiên LIVE @${activeUniqueId}...`,
      });

      const options = {
        processInitialData: false, // Bỏ qua lịch sử cũ để nhận bình luận mới tức thời
        enableExtendedGiftInfo: false,
        requestPollingIntervalMs: 1000,
      };
      if (SIGN_API_KEY) {
        options.signApiKey = SIGN_API_KEY;
      }

      try {
        tiktokConn = new ConnectionClass(activeUniqueId, options);
      } catch (err) {
        sendFast({
          type: 'status',
          state: 'error',
          uniqueId: activeUniqueId,
          message: `Khởi tạo kết nối thất bại: ${err.message || err}`,
        });
        return;
      }

      // LUỒNG NÓNG (HOT PATH): Nhận sự kiện chat -> Gửi ngay lập tức, không log console, không chờ I/O
      tiktokConn.on(CHAT_EVENT, (data) => {
        const tRelayRecv = Date.now();
        const chat = normalizeChat(data, tRelayRecv);
        if (!chat) return;
        if (chat.msg_id.startsWith('relay_')) chat.msg_id = `${tRelayRecv}_${++seqCounter}`;

        if (ws.readyState === 1) {
          ws.send(JSON.stringify(chat));
        }
      });

      tiktokConn.on(STREAM_END_EVENT, () => {
        sendFast({
          type: 'status',
          state: 'ended',
          uniqueId: activeUniqueId,
          message: `Phiên LIVE của @${activeUniqueId} đã kết thúc.`,
        });
      });

      tiktokConn.on(DISCONNECTED_EVENT, () => {
        sendFast({
          type: 'status',
          state: 'disconnected',
          uniqueId: activeUniqueId,
          message: `Đã ngắt luồng từ TikTok LIVE (@${activeUniqueId}).`,
        });
      });

      tiktokConn.on(ERROR_EVENT, (err) => {
        // Chỉ báo lỗi nếu chưa kết nối hoặc mất luồng thực sự
        if (err && err.info && String(err.info).includes('websocket upgrade')) return;
      });

      tiktokConn.connect()
        .then((state) => {
          const roomId = (state && state.roomId) ? state.roomId : '';
          console.log(`[CONNECTED] @${activeUniqueId} (Room: ${roomId})`);
          sendFast({
            type: 'status',
            state: 'connected',
            uniqueId: activeUniqueId,
            roomId: String(roomId),
            message: `Đang nhận bình luận trực tiếp từ @${activeUniqueId}`,
          });
        })
        .catch((err) => {
          const msg = (err && err.message) ? err.message : String(err);
          console.error(`[CONNECT ERROR] @${activeUniqueId}:`, msg);
          sendFast({
            type: 'status',
            state: 'error',
            uniqueId: activeUniqueId,
            message: `Không kết nối được @${activeUniqueId}: ${msg}`,
          });
        });

      return;
    }

    // 3. Ngắt kết nối chủ động
    if (cmd.action === 'disconnect') {
      cleanupTikTok();
      sendFast({
        type: 'status',
        state: 'idle',
        message: 'Đã ngắt kết nối phiên LIVE.',
      });
    }
  });

  ws.on('close', () => {
    cleanupTikTok();
  });

  ws.on('error', () => {
    cleanupTikTok();
  });
});
