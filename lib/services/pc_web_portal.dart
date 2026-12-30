/// Self-contained dark-cinema HTML/CSS/JS pages served directly by the Android
/// Host phone's embedded HTTP server so any PC browser (Chrome/Edge/Safari)
/// can monitor, mouse-control, test whitelist privacy, download lossless photos,
/// or feed a clean edge-to-edge wireless webcam into OBS Virtual Camera with
/// ZERO PC client installation.
class PcWebPortal {
  const PcWebPortal._();

  static String buildMonitorHtml({
    required String hostName,
    String initialToken = '',
  }) {
    final String safeHost = _escapeHtml(hostName);
    final String safeToken = _escapeJs(initialToken);

    return '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>CamLink 电脑监看与无线摄像头 — $safeHost</title>
<style>
  :root {
    --bg: #0a0c10;
    --panel: #141821;
    --panel2: #1c2230;
    --gold: #ffd60a;
    --green: #30d158;
    --red: #ff453a;
    --blue: #64d2ff;
    --muted: #98a0b3;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "PingFang SC", "Microsoft YaHei", sans-serif;
    background: var(--bg);
    color: #fff;
    height: 100vh;
    display: flex;
    flex-direction: column;
    overflow: hidden;
  }
  header {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 18px;
    background: var(--panel);
    border-bottom: 1px solid rgba(255,255,255,0.08);
    flex-wrap: wrap;
  }
  .brand { font-weight: 800; font-size: 16px; color: var(--gold); display: flex; align-items: center; gap: 8px; }
  .pill {
    display: inline-flex; align-items: center; gap: 6px;
    padding: 4px 11px; border-radius: 999px;
    background: rgba(255,255,255,0.08); font-size: 12px; font-weight: 600;
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  }
  .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--red); }
  .dot.ok { background: var(--green); }
  .spacer { flex: 1; }
  .btn {
    border: 1px solid rgba(255,255,255,0.14);
    background: var(--panel2);
    color: #fff;
    padding: 6px 12px;
    border-radius: 10px;
    cursor: pointer;
    font-size: 12.5px;
    font-weight: 700;
    text-decoration: none;
    display: inline-flex; align-items: center; gap: 5px;
  }
  .btn:hover { background: #262f42; }
  .btn.gold { background: var(--gold); color: #000; border-color: var(--gold); }
  .btn.green { background: var(--green); color: #000; border-color: var(--green); }
  .btn.active { border-color: var(--gold); color: var(--gold); }
  main {
    flex: 1;
    display: grid;
    grid-template-columns: 1fr 330px;
    min-height: 0;
  }
  @media (max-width: 900px) {
    main { grid-template-columns: 1fr; grid-template-rows: 1fr auto; }
  }
  .stage {
    position: relative;
    display: flex;
    align-items: center;
    justify-content: center;
    background: #050608;
    padding: 16px;
    overflow: hidden;
  }
  .screen-wrap {
    position: relative;
    max-width: 100%;
    max-height: 100%;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: 18px;
    overflow: hidden;
    box-shadow: 0 20px 60px rgba(0,0,0,0.7);
    border: 1px solid rgba(255,255,255,0.12);
    background: #10141c;
    user-select: none;
  }
  #liveImg {
    display: block;
    max-width: calc(100vw - 380px);
    max-height: calc(100vh - 100px);
    object-fit: contain;
    cursor: crosshair;
    touch-action: none;
  }
  #liveImg.mirrored { transform: scaleX(-1); }
  #placeholder {
    padding: 48px 36px;
    text-align: center;
    color: var(--muted);
    font-size: 14px;
    line-height: 1.7;
    max-width: 360px;
  }
  #privacyOverlay {
    position: absolute; inset: 0;
    background: rgba(11, 14, 20, 0.96);
    display: none;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    text-align: center;
    padding: 24px;
    gap: 10px;
  }
  #privacyOverlay.show { display: flex; }
  .tap-ring {
    position: absolute;
    width: 36px; height: 36px;
    margin-left: -18px; margin-top: -18px;
    border-radius: 50%;
    border: 2.5px solid var(--gold);
    background: rgba(255,214,10,0.22);
    pointer-events: none;
    animation: fadeTap 0.7s ease-out forwards;
  }
  @keyframes fadeTap {
    0% { transform: scale(0.6); opacity: 1; }
    100% { transform: scale(1.25); opacity: 0; }
  }
  aside {
    background: var(--panel);
    border-left: 1px solid rgba(255,255,255,0.08);
    padding: 14px;
    overflow-y: auto;
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .card {
    background: var(--panel2);
    border: 1px solid rgba(255,255,255,0.07);
    border-radius: 14px;
    padding: 12px;
  }
  .card h3 {
    margin: 0 0 8px 0;
    font-size: 13.5px;
    font-weight: 800;
    color: #fff;
    display: flex; align-items: center; justify-content: space-between;
  }
  .hint { font-size: 11.5px; color: var(--muted); line-height: 1.5; margin: 0 0 8px 0; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .url-box {
    background: rgba(0,0,0,0.35);
    padding: 8px 10px;
    border-radius: 8px;
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 11.5px;
    color: var(--blue);
    word-break: break-all;
    margin-bottom: 8px;
  }
  .nudge-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 6px; }
  .gallery-list { display: flex; flex-direction: column; gap: 10px; }
  .shot {
    background: rgba(0,0,0,0.3);
    border-radius: 10px;
    overflow: hidden;
    border: 1px solid rgba(255,255,255,0.08);
  }
  .shot img { width: 100%; max-height: 160px; object-fit: cover; display: block; }
  .shot-bar {
    padding: 8px 10px;
    display: flex; align-items: center; justify-content: space-between;
    font-size: 11.5px; color: var(--muted);
  }
  #authModal {
    position: fixed; inset: 0; background: rgba(0,0,0,0.82);
    display: none; align-items: center; justify-content: center; z-index: 99;
  }
  #authModal.show { display: flex; }
  .modal-box {
    background: var(--panel); border: 1px solid rgba(255,255,255,0.14);
    border-radius: 18px; padding: 22px; width: 340px; max-width: 92vw;
  }
  .modal-box input {
    width: 100%; padding: 10px 12px; border-radius: 10px;
    border: 1px solid rgba(255,255,255,0.18); background: #0c0f15;
    color: #fff; font-size: 15px; margin: 10px 0 14px;
  }
</style>
</head>
<body>
<header>
  <div class="brand">📷 CamLink 电脑控制台 <span style="color:#98a0b3;font-weight:500;font-size:12.5px">($safeHost)</span></div>
  <div class="pill"><span id="statusDot" class="dot"></span><span id="statusText">连接中...</span></div>
  <div class="pill" id="telemetryPill">-- ms • 0 fps</div>
  <div class="spacer"></div>
  <button class="btn" id="mirrorBtn" onclick="toggleMirror()">↔️ 镜像翻转</button>
  <button class="btn" id="rotateBtn" onclick="cycleRotate()">🔄 旋转画面</button>
  <a class="btn gold" id="webcamLink" href="/webcam" target="_blank">🎥 纯净摄像头全屏页</a>
</header>

<main>
  <section class="stage">
    <div class="screen-wrap" id="screenWrap">
      <div id="placeholder">
        正在等待安卓主机画面...<br/>
        请在手机端点击<b>「开启投屏并打开系统原相机」</b><br/>
        <span style="font-size:12px;color:#ffd60a">鼠标直接点击、拖动或长按画面即可操控主机屏幕</span>
      </div>
      <img id="liveImg" style="display:none" alt="CamLink Live View" draggable="false" />
      <div id="privacyOverlay">
        <div style="font-size:38px">🔒</div>
        <div style="font-size:18px;font-weight:800">白名单隐私保护中</div>
        <div id="privacyReason" style="font-size:13px;color:#98a0b3;max-width:300px;line-height:1.5">
          主机已切出白名单相机应用，画面与远程触控已自动暂停，切回相机后自动恢复。
        </div>
        <button class="btn green" onclick="sendCmd('cmd_open_camera', {})">📸 提醒主机打开原相机</button>
      </div>
    </div>
  </section>

  <aside>
    <div class="card">
      <h3>💻 当作电脑无线摄像头 (OBS / 会议)</h3>
      <p class="hint">
        打开 <b>OBS Studio</b> → 来源添加「媒体源」(取消本地文件，填下方 MJPEG 地址) 或「浏览器源」(填纯净摄像头页) → 点<b>「启动虚拟摄像头」</b>，即可在腾讯会议 / Zoom / 钉钉 / 微信 / Discord 选用手机原相机！
      </p>
      <div class="url-box" id="mjpegUrlBox"></div>
      <div class="row">
        <button class="btn green" onclick="copyText('mjpegUrlBox')">📋 复制 OBS MJPEG 流地址</button>
      </div>
    </div>

    <div class="card">
      <h3>🎬 鼠标遥控与快门测试</h3>
      <p class="hint">鼠标在左侧画面上点击、拖动、长按，和在手机上操作一样：</p>
      <div class="row" style="margin-bottom:8px">
        <button class="btn gold" onclick="sendCmd('cmd_remote_shutter', {x:0.5, y:0.87, delaySec:0})">📸 立即快门</button>
        <button class="btn" onclick="sendCmd('cmd_remote_shutter', {x:0.5, y:0.87, delaySec:3})">⏱️ 3秒倒计时</button>
        <button class="btn" onclick="sendCmd('cmd_open_camera', {})">打开原相机</button>
      </div>
      <div class="row" style="margin-bottom:8px">
        <button class="btn" onclick="sendCmd('cmd_global_action', {action:'back'})">返回</button>
        <button class="btn app-key" style="display:none" onclick="sendCmd('cmd_global_action', {action:'home'})">桌面</button>
        <button class="btn app-key" style="display:none" onclick="sendCmd('cmd_global_action', {action:'recents'})">最近任务</button>
      </div>
      <div class="row">
        <button class="btn" onclick="setQuality('fast540p')">极速 540P</button>
        <button class="btn" onclick="setQuality('balanced720p')">高清 720P</button>
        <button class="btn" onclick="setQuality('sharp1080p')">超清 1080P</button>
      </div>
    </div>

    <div class="card">
      <h3>🧭 浮窗构图口令提示</h3>
      <div class="nudge-grid">
        <button class="btn" onclick="sendNudge('moveUp')">⬆️ 抬高一点</button>
        <button class="btn" onclick="sendNudge('crouchLow')">⬇️ 蹲低仰拍</button>
        <button class="btn" onclick="sendNudge('moveLeft')">⬅️ 往左移</button>
        <button class="btn" onclick="sendNudge('moveRight')">➡️ 往右移</button>
        <button class="btn" onclick="sendNudge('stepCloser')">🔍 靠近点</button>
        <button class="btn" onclick="sendNudge('holdSteady')">✨ 保持别动</button>
      </div>
    </div>

    <div class="card">
      <h3>🖼️ 手机原相机同步成片 <span id="shotCount" style="color:var(--green)">0</span></h3>
      <p class="hint">主机原相机拍完后自动推送到此处，可直接下载无损原片到电脑：</p>
      <div class="gallery-list" id="galleryList">
        <div class="hint" id="emptyGallery">暂未收到新拍摄的照片</div>
      </div>
    </div>
  </aside>
</main>

<div id="authModal">
  <div class="modal-box">
    <h3 style="margin:0 0 6px 0">输入手机会话验证码</h3>
    <p class="hint">可在手机「配对二维码」下方查看 8 位会话验证码：</p>
    <input id="tokenInput" type="text" placeholder="例如 a1b2c3d4" />
    <button class="btn gold" style="width:100%;justify-content:center" onclick="submitToken()">连接手机画面</button>
  </div>
</div>

<script>
  const params = new URLSearchParams(location.search);
  let token = params.get('token') || '$safeToken';
  let wsCtrl = null, wsStream = null;
  let frameCount = 0, lastBlobUrl = null;
  let mirrored = false, rotateDeg = 0;
  let pingTimer = null;
  let everOpened = false, retryCount = 0, retryTimer = null, casting = true;

  function showPlaceholder() {
    liveImg.style.display = 'none';
    placeholder.style.display = '';
  }

  const liveImg = document.getElementById('liveImg');
  const placeholder = document.getElementById('placeholder');
  const screenWrap = document.getElementById('screenWrap');
  const statusDot = document.getElementById('statusDot');
  const statusText = document.getElementById('statusText');
  const telemetryPill = document.getElementById('telemetryPill');
  const privacyOverlay = document.getElementById('privacyOverlay');
  const privacyReason = document.getElementById('privacyReason');
  let latestRtt = 0;

  function updateUrls() {
    const q = token ? ('?token=' + encodeURIComponent(token)) : '';
    document.getElementById('mjpegUrlBox').textContent = location.origin + '/mjpeg' + q;
    document.getElementById('webcamLink').href = '/webcam' + q;
  }

  function copyText(id) {
    const txt = document.getElementById(id).textContent;
    navigator.clipboard.writeText(txt).then(() => alert('已复制：' + txt));
  }

  function toggleMirror() {
    mirrored = !mirrored;
    applyTransform();
    document.getElementById('mirrorBtn').classList.toggle('active', mirrored);
  }

  function cycleRotate() {
    rotateDeg = (rotateDeg + 90) % 360;
    applyTransform();
  }

  function applyTransform() {
    const parts = [];
    if (mirrored) parts.push('scaleX(-1)');
    if (rotateDeg !== 0) parts.push('rotate(' + rotateDeg + 'deg)');
    liveImg.style.transform = parts.join(' ');
  }

  function connect() {
    updateUrls();
    const wsProto = location.protocol === 'https:' ? 'wss://' : 'ws://';
    const q = '?token=' + encodeURIComponent(token);

    clearTimeout(retryTimer);
    const oldCtrl = wsCtrl, oldStream = wsStream;
    wsCtrl = wsStream = null;
    if (oldCtrl) oldCtrl.close();
    if (oldStream) oldStream.close();

    const ctrl = new WebSocket(wsProto + location.host + '/ws/control' + q);
    wsCtrl = ctrl;
    wsCtrl.onopen = () => {
      everOpened = true;
      retryCount = 0;
      statusDot.classList.add('ok');
      statusText.textContent = '已连接主机';
      sendCmd('hello', { role: 'pc_web' });
      clearInterval(pingTimer);
      pingTimer = setInterval(() => {
        if (wsCtrl && wsCtrl.readyState === 1) {
          wsCtrl.send(JSON.stringify({ type: 'ping', payload: { t: Date.now() } }));
        }
      }, 2000);
    };
    wsCtrl.onclose = () => {
      if (ctrl !== wsCtrl) return;
      clearInterval(pingTimer);
      statusDot.classList.remove('ok');
      showPlaceholder();
      if (!everOpened || retryCount >= 10) {
        everOpened = false;
        statusText.textContent = '连接失败，请核对验证码';
        document.getElementById('authModal').classList.add('show');
        return;
      }
      retryCount++;
      statusText.textContent = '连接已断开，正在重连...';
      retryTimer = setTimeout(connect, Math.min(retryCount, 4) * 1000);
    };
    wsCtrl.onmessage = (ev) => {
      try {
        const msg = JSON.parse(ev.data);
        if (msg.type === 'pong' && msg.payload && msg.payload.t) {
          latestRtt = Math.max(1, Date.now() - msg.payload.t);
        } else if (msg.type === 'host_screen_info') {
          const info = msg.payload || {};
          casting = info.isCasting !== false;
          if (!casting) showPlaceholder();
          document.querySelectorAll('.app-key').forEach((b) => {
            b.style.display = info.whitelistEnabled === false ? '' : 'none';
          });
          privacyOverlay.classList.toggle('show', !!info.isPrivacyPaused);
          if (info.privacyReason) privacyReason.textContent = info.privacyReason;
        } else if (msg.type === 'host_notice' && msg.payload) {
          statusText.textContent = msg.payload.text;
          setTimeout(() => {
            if (wsCtrl && wsCtrl.readyState === 1) statusText.textContent = '已连接主机';
          }, 4000);
        } else if (msg.type === 'media_ready') {
          addSyncedPhoto(msg.payload);
        }
      } catch (_) {}
    };

    wsStream = new WebSocket(wsProto + location.host + '/ws/stream' + q);
    wsStream.binaryType = 'blob';
    wsStream.onmessage = (ev) => {
      ev.target.send('a');
      if (!casting || ev.target !== wsStream) return;
      frameCount++;
      const url = URL.createObjectURL(ev.data);
      liveImg.onload = () => {
        if (lastBlobUrl) URL.revokeObjectURL(lastBlobUrl);
        lastBlobUrl = url;
      };
      liveImg.src = url;
      liveImg.style.display = 'block';
      placeholder.style.display = 'none';
    };
  }

  setInterval(() => {
    telemetryPill.textContent = (latestRtt > 0 ? latestRtt + ' ms' : '直连') + ' • ' + frameCount + ' fps';
    frameCount = 0;
  }, 1000);

  function sendCmd(type, payload) {
    if (wsCtrl && wsCtrl.readyState === 1) {
      wsCtrl.send(JSON.stringify({ type, payload }));
    }
  }
  function setQuality(preset) { sendCmd('cmd_set_stream_quality', { preset }); }
  function sendNudge(nudge) { sendCmd('direction_nudge', { nudge }); }

  // Undo the on-page mirror and rotation to get the point on the phone screen.
  function getNormPoint(ev) {
    const rect = liveImg.getBoundingClientRect();
    let u = (ev.clientX - rect.left) / rect.width;
    const v = (ev.clientY - rect.top) / rect.height;
    if (mirrored) u = 1 - u;
    const p = rotateDeg === 90 ? [v, 1 - u]
      : rotateDeg === 180 ? [1 - u, 1 - v]
      : rotateDeg === 270 ? [1 - v, u]
      : [u, v];
    return p.map((n) => Math.max(0.01, Math.min(0.99, n)));
  }

  // Live fingers: [id, action (0 down, 1 move, 2 up, 3 keep-alive), x, y]
  let nextTouchId = Math.floor(Math.random() * 1048576) * 1024;
  const touches = new Map();
  let touchQueue = [], touchTimer = null;

  function flushTouch() {
    clearTimeout(touchTimer);
    touchTimer = null;
    if (touchQueue.length) sendCmd('cmd_touch', { events: touchQueue });
    touchQueue = [];
  }

  function endTouch(ev) {
    const t = touches.get(ev.pointerId);
    if (!t) return;
    touches.delete(ev.pointerId);
    touchQueue.push([t.id, 2, ...(ev.type === 'pointerup' ? getNormPoint(ev) : t.pt)]);
    flushTouch();
  }

  liveImg.addEventListener('pointerdown', (ev) => {
    if (ev.button !== 0) return;
    ev.preventDefault();
    liveImg.setPointerCapture(ev.pointerId);
    const t = { id: nextTouchId++, pt: getNormPoint(ev) };
    touches.set(ev.pointerId, t);
    touchQueue.push([t.id, 0, ...t.pt]);
    flushTouch();
    const rect = screenWrap.getBoundingClientRect();
    const ring = document.createElement('div');
    ring.className = 'tap-ring';
    ring.style.left = (ev.clientX - rect.left) + 'px';
    ring.style.top = (ev.clientY - rect.top) + 'px';
    screenWrap.appendChild(ring);
    setTimeout(() => ring.remove(), 700);
  });
  liveImg.addEventListener('pointermove', (ev) => {
    const t = touches.get(ev.pointerId);
    if (!t) return;
    t.pt = getNormPoint(ev);
    touchQueue.push([t.id, 1, ...t.pt]);
    if (!touchTimer) touchTimer = setTimeout(flushTouch, 24);
  });
  liveImg.addEventListener('pointerup', endTouch);
  liveImg.addEventListener('pointercancel', endTouch);
  liveImg.addEventListener('lostpointercapture', endTouch);
  setInterval(() => {
    touches.forEach((t) => touchQueue.push([t.id, 3, ...t.pt]));
    flushTouch();
  }, 500);

  let totalShots = 0;
  function addSyncedPhoto(item) {
    if (!item || !item.id) return;
    const empty = document.getElementById('emptyGallery');
    if (empty) empty.remove();
    totalShots++;
    document.getElementById('shotCount').textContent = totalShots;
    const q = '?token=' + encodeURIComponent(token);
    const thumbUrl = item.thumbPath + q;
    const fullUrl = item.fullPath + q;
    const mb = ((item.fileSizeBytes || 0) / (1024 * 1024)).toFixed(1);

    const div = document.createElement('div');
    div.className = 'shot';
    div.innerHTML =
      '<img src="' + thumbUrl + '" alt="photo" />' +
      '<div class="shot-bar">' +
        '<span>' + (item.width || '') + '×' + (item.height || '') + ' • ' + mb + 'MB</span>' +
        '<a class="btn green" style="padding:4px 8px;font-size:11px" href="' + fullUrl + '" download="camlink_' + item.id + '.jpg">下载原片</a>' +
      '</div>';
    document.getElementById('galleryList').prepend(div);
  }

  function submitToken() {
    token = document.getElementById('tokenInput').value.trim();
    document.getElementById('authModal').classList.remove('show');
    retryCount = 0;
    connect();
  }

  if (!token) {
    document.getElementById('authModal').classList.add('show');
  } else {
    connect();
  }
</script>
</body>
</html>''';
  }

  /// Edge-to-edge zero-UI live stream page specifically designed for OBS
  /// Studio Browser Source -> OBS Virtual Camera, or direct Chrome Tab Sharing
  /// in Zoom / Tencent Meeting / Google Meet / Discord.
  static String buildCleanWebcamHtml({String initialToken = ''}) {
    final String safeToken = _escapeJs(initialToken);
    return '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>CamLink 无线纯净摄像头</title>
<style>
  html, body {
    margin: 0; padding: 0; width: 100%; height: 100%;
    background: #000; overflow: hidden;
    display: flex; align-items: center; justify-content: center;
    font-family: -apple-system, BlinkMacSystemFont, sans-serif;
  }
  #camFeed {
    width: 100vw; height: 100vh; object-fit: contain; display: block;
  }
  .hud {
    position: fixed; bottom: 16px; right: 16px;
    display: flex; gap: 8px; opacity: 0; transition: opacity 0.2s;
  }
  body:hover .hud { opacity: 1; }
  .hud button {
    background: rgba(20,24,33,0.85); color: #fff;
    border: 1px solid rgba(255,255,255,0.22); border-radius: 10px;
    padding: 7px 12px; font-size: 12px; font-weight: 700; cursor: pointer;
  }
</style>
</head>
<body>
  <img id="camFeed" alt="CamLink Wireless Webcam" />
  <div class="hud">
    <button onclick="toggleMirror()">↔️ 镜像</button>
    <button onclick="toggleFit()">⛶ 铺满/适应</button>
    <button onclick="cycleRotate()">🔄 旋转90°</button>
  </div>
  <script>
    const params = new URLSearchParams(location.search);
    const token = params.get('token') || '$safeToken';
    const img = document.getElementById('camFeed');
    let mirrored = params.get('mirror') === '1';
    let cover = params.get('fit') === 'cover';
    let rot = parseInt(params.get('rotate') || '0', 10) || 0;

    function applyStyle() {
      img.style.objectFit = cover ? 'cover' : 'contain';
      const t = [];
      if (mirrored) t.push('scaleX(-1)');
      if (rot) t.push('rotate(' + rot + 'deg)');
      img.style.transform = t.join(' ');
    }
    function toggleMirror() { mirrored = !mirrored; applyStyle(); }
    function toggleFit() { cover = !cover; applyStyle(); }
    function cycleRotate() { rot = (rot + 90) % 360; applyStyle(); }
    applyStyle();

    // Use native MJPEG stream directly for ultra-simple zero-JS-overhead rendering in OBS Browser Source!
    img.src = '/mjpeg?token=' + encodeURIComponent(token);
  </script>
</body>
</html>''';
  }

  static String _escapeHtml(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }

  static String _escapeJs(String s) {
    return s.replaceAll('\\', '\\\\').replaceAll("'", "\\'");
  }
}
