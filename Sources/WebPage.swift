import Foundation

enum WebPage {
    static let html = #"""
<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>طيّر — ملفاتك من الآيفون لأي جهاز</title>
<style>
  :root {
    --bg: #0b1117;
    --card: #121a23;
    --row: #182330;
    --line: rgba(255,255,255,0.07);
    --ink: #f4f8fb;
    --muted: rgba(244,248,251,0.55);
    --accent: #34c79b;
    --accent-2: #22a884;
    --danger: #f26b6b;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    background: radial-gradient(1200px 600px at 80% -10%, rgba(52,199,155,0.16), transparent 60%), var(--bg);
    color: var(--ink);
    font-family: -apple-system, "Segoe UI", Tahoma, Arial, sans-serif;
    min-height: 100vh;
  }
  .wrap { max-width: 760px; margin: 0 auto; padding: 28px 18px 60px; }
  header { display: flex; align-items: flex-start; gap: 14px; margin-bottom: 22px; }
  .logo {
    font-size: 40px; font-weight: 800; letter-spacing: -1px;
    background: linear-gradient(90deg, #7ff0c8, var(--accent));
    -webkit-background-clip: text; background-clip: text; color: transparent;
  }
  .tag { color: var(--muted); font-size: 14px; line-height: 1.9; }
  .pin {
    margin-inline-start: auto; text-align: center; padding: 10px 14px;
    border: 1px solid var(--line); border-radius: 16px; background: var(--card);
    min-width: 110px;
  }
  .pin b { display: block; font-size: 24px; letter-spacing: 6px; color: var(--accent); font-family: ui-monospace, Menlo, monospace; }
  .pin span { font-size: 11px; color: var(--muted); }
  .card {
    background: var(--card); border: 1px solid var(--line); border-radius: 22px;
    padding: 18px; margin-bottom: 16px;
  }
  h2 { font-size: 17px; margin: 0 0 12px; }
  h2 small { color: var(--muted); font-weight: 400; font-size: 12px; margin-inline-start: 8px; }
  .files { display: flex; flex-direction: column; gap: 8px; }
  .file {
    display: flex; align-items: center; gap: 12px; background: var(--row);
    border-radius: 14px; padding: 10px 12px;
  }
  .tagkind {
    font-size: 10px; color: var(--accent); background: rgba(52,199,155,0.12);
    border-radius: 8px; padding: 6px 8px; min-width: 46px; text-align: center;
  }
  .file-meta { min-width: 0; flex: 1; display: flex; flex-direction: column; gap: 2px; }
  .file-meta b { font-size: 14px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .file-meta span { font-size: 11px; color: var(--muted); }
  .btn {
    display: inline-block; text-decoration: none; color: #05231a; background: var(--accent);
    border: 0; border-radius: 10px; padding: 8px 12px; font-size: 12px; font-weight: 700;
    cursor: pointer; white-space: nowrap;
  }
  .btn:active { transform: scale(0.98); }
  .btn.ghost { background: transparent; color: var(--accent); border: 1px solid rgba(52,199,155,0.35); }
  .empty { color: var(--muted); font-size: 13px; line-height: 1.9; padding: 8px 0; }
  .row-buttons { display: flex; gap: 8px; margin-top: 10px; }
  .drop {
    border: 1.5px dashed rgba(52,199,155,0.45); border-radius: 16px; padding: 22px;
    text-align: center; cursor: pointer; transition: background .15s ease;
  }
  .drop.over { background: rgba(52,199,155,0.08); }
  .drop b { display: block; font-size: 15px; margin-bottom: 4px; }
  .drop span { color: var(--muted); font-size: 12px; }
  .uploads { display: flex; flex-direction: column; gap: 8px; margin-top: 12px; }
  .up { background: var(--row); border-radius: 12px; padding: 10px 12px; font-size: 12px; }
  .up .up-head { display: flex; justify-content: space-between; gap: 8px; margin-bottom: 6px; }
  .up .bar { height: 5px; border-radius: 99px; background: rgba(255,255,255,0.08); overflow: hidden; }
  .up .bar i { display: block; height: 100%; width: 0%; background: linear-gradient(90deg, var(--accent), #7ff0c8); transition: width .15s linear; }
  .up.done .bar i { background: var(--accent); }
  .up.fail .bar i { background: var(--danger); }
  textarea {
    width: 100%; min-height: 90px; resize: vertical; background: var(--row); color: var(--ink);
    border: 1px solid var(--line); border-radius: 14px; padding: 12px; font: inherit; font-size: 14px;
  }
  textarea:focus { outline: none; border-color: rgba(52,199,155,0.5); }
  .send-row { display: flex; align-items: center; gap: 10px; margin-top: 10px; }
  .status { font-size: 12px; color: var(--muted); }
  footer { text-align: center; color: var(--muted); font-size: 12px; line-height: 2; margin-top: 26px; }
  #codebar {
    background: var(--card); border: 1px solid var(--line); border-radius: 22px; padding: 22px;
    max-width: 420px; margin: 30px auto; text-align: center;
  }
  #codebar input {
    width: 100%; text-align: center; letter-spacing: 10px; font-size: 26px; padding: 10px;
    background: var(--row); border: 1px solid var(--line); border-radius: 14px; color: var(--ink);
    font-family: ui-monospace, Menlo, monospace; margin: 12px 0;
  }
  .bad { color: var(--danger); font-size: 13px; margin-top: 8px; }
  @media (max-width: 560px) {
    .file { flex-wrap: wrap; }
    .file .btn { flex: 1; text-align: center; }
    header { flex-wrap: wrap; }
    .pin { margin-inline-start: 0; }
  }
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div>
      <div class="logo">طيّر</div>
      <div class="tag">ملفاتك من الآيفون للجهاز ده — من غير كابل، من غير تطبيق، من غير حساب.<br>كل حاجة على نفس الواي فاي.</div>
    </div>
    <div class="pin"><b id="pin">••••</b><span>كود الجلسة</span></div>
  </header>

  <div id="badCode" class="bad" hidden>الكود غلط أو الجلسة اتغيرت — افتح الـ QR الجديد من التطبيق.</div>

  <div id="codebar" hidden>
    <b>ادخل كود الجلسة</b>
    <div class="tag">هتلاقيه مكتوب تحت الـ QR في تطبيق طيّر.</div>
    <form id="codeForm">
      <input id="codeInput" inputmode="numeric" maxlength="4" placeholder="1234" autocomplete="off">
      <button class="btn" type="submit" style="width:100%">افتح الجلسة</button>
    </form>
  </div>

  <div id="content">
    <section class="card">
      <h2>ملفات من الآيفون <small id="count"></small></h2>
      <div class="files" id="folders"></div>
      <div class="files" id="files"></div>
      <div class="empty" id="empty">لسه مفيش ملفات جاهزة. ضيف فيديوهات أو ملفات من تطبيق طيّر على الآيفون وهتظهر هنا فورًا.</div>
      <div class="row-buttons">
        <button class="btn ghost" id="refresh">تحديث القائمة</button>
        <a class="btn" id="zipAll" href="#" hidden>تحميل الكل ZIP</a>
      </div>
    </section>

    <section class="card">
      <h2>ابعت ملفات أو مجلدات للآيفون <small>اسحب وأفلت</small></h2>
      <div class="drop" id="drop">
        <b>اسحب الملفات أو المجلدات هنا</b>
        <span>أو اضغط للاختيار — فيديو، صورة، PDF، أي ملف</span>
        <input type="file" id="pick" multiple hidden>
      </div>
      <div class="row-buttons">
        <button class="btn ghost" id="pickFolderBtn">اختيار مجلد كامل (بنفس ترتيب المجلدات)</button>
        <input type="file" id="pickFolder" webkitdirectory multiple hidden>
      </div>
      <div class="uploads" id="uploads"></div>
    </section>

    <section class="card">
      <h2>ابعت نص للآيفون <small>هيتنسخ على الكليبورد</small></h2>
      <textarea id="text" placeholder="الصق أي نص هنا وهيتنسخ على كليبورد الآيفون..."></textarea>
      <div class="send-row">
        <button class="btn" id="send">ابعت النص</button>
        <span class="status" id="textStatus"></span>
      </div>
    </section>
  </div>

  <footer>
    كل النقل بيحصل مباشرة على شبكتك المحلية — مفيش سيرفر خارجي.<br>
    سيب تطبيق طيّر مفتوح على الآيفون لحد ما تخلص النقل.
  </footer>
</div>

<script>
(function () {
  const params = new URLSearchParams(location.search);
  const k = params.get('k') || '';
  const $ = (id) => document.getElementById(id);
  const filesEl = $('files');
  const foldersEl = $('folders');
  const zipAllEl = $('zipAll');
  const emptyEl = $('empty');
  const countEl = $('count');
  const badEl = $('badCode');
  const codebar = $('codebar');
  const content = $('content');
  const pinEl = $('pin');
  const uploadsEl = $('uploads');

  if (k) pinEl.textContent = k;

  function showCode() {
    codebar.hidden = false;
    content.hidden = true;
  }

  if (!k) showCode();

  $('codeForm').addEventListener('submit', (event) => {
    event.preventDefault();
    const value = $('codeInput').value.replace(/\D/g, '').slice(0, 4);
    if (value.length === 4) {
      location.search = '?k=' + encodeURIComponent(value);
    }
  });

  function human(size) {
    const value = Number(size) || 0;
    if (value < 1024) return value + ' بايت';
    if (value < 1024 * 1024) return (value / 1024).toFixed(1) + ' كيلو';
    if (value < 1024 * 1024 * 1024) return (value / (1024 * 1024)).toFixed(1) + ' ميجا';
    return (value / (1024 * 1024 * 1024)).toFixed(2) + ' جيجا';
  }

  function kind(file) {
    if (file.video) return 'فيديو';
    if (file.image) return 'صورة';
    if (file.audio) return 'صوت';
    return 'ملف';
  }

  function render(files) {
    filesEl.replaceChildren();
    foldersEl.replaceChildren();
    emptyEl.hidden = files.length > 0;
    countEl.textContent = files.length ? '(' + files.length + ')' : '';
    if (zipAllEl) {
      zipAllEl.hidden = files.length === 0;
      zipAllEl.href = '/zip?k=' + encodeURIComponent(k) + '&t=' + Date.now();
    }
    const folderCounts = new Map();
    for (const file of files) {
      if (file.dir) folderCounts.set(file.dir, (folderCounts.get(file.dir) || 0) + 1);
    }
    for (const dir of Array.from(folderCounts.keys()).sort()) {
      const row = document.createElement('div');
      row.className = 'file';
      const tag = document.createElement('div');
      tag.className = 'tagkind';
      tag.textContent = 'مجلد';
      const meta = document.createElement('div');
      meta.className = 'file-meta';
      const name = document.createElement('b');
      name.textContent = dir + '/';
      const sub = document.createElement('span');
      sub.textContent = folderCounts.get(dir) + ' ملف — نفس ترتيب المجلدات';
      meta.append(name, sub);
      const download = document.createElement('a');
      download.className = 'btn';
      download.href = '/zip?k=' + encodeURIComponent(k) + '&dir=' + encodeURIComponent(dir) + '&t=' + Date.now();
      download.textContent = 'تحميل المجلد ZIP';
      row.append(tag, meta, download);
      foldersEl.append(row);
    }
    for (const file of files) {
      const relPath = file.path || file.name;
      const url = '/f/' + encodeURIComponent(relPath) + '?k=' + encodeURIComponent(k);
      const row = document.createElement('div');
      row.className = 'file';

      const tag = document.createElement('div');
      tag.className = 'tagkind';
      tag.textContent = kind(file);

      const meta = document.createElement('div');
      meta.className = 'file-meta';
      const name = document.createElement('b');
      name.textContent = relPath;
      const sub = document.createElement('span');
      sub.textContent = human(file.size);
      meta.append(name, sub);

      const open = document.createElement('a');
      open.className = 'btn ghost';
      open.href = url;
      open.target = '_blank';
      open.rel = 'noopener';
      open.textContent = 'فتح / تشغيل';

      const download = document.createElement('a');
      download.className = 'btn';
      download.href = url + '&dl=1';
      download.setAttribute('download', file.name);
      download.textContent = 'تحميل';

      row.append(tag, meta, open, download);
      filesEl.append(row);
    }
  }

  async function load() {
    if (!k) return;
    try {
      const response = await fetch('/api/files?k=' + encodeURIComponent(k), { cache: 'no-store' });
      if (response.status === 403) {
        badEl.hidden = false;
        showCode();
        return;
      }
      const data = await response.json();
      render(data.files || []);
    } catch (error) {
      emptyEl.hidden = true;
      filesEl.replaceChildren();
      const row = document.createElement('div');
      row.className = 'empty';
      row.textContent = 'فقدت الاتصال بالآيفون — اتأكد إنه على نفس الواي فاي والتطبيق مفتوح.';
      filesEl.append(row);
    }
  }

  $('refresh').addEventListener('click', load);
  setInterval(load, 5000);
  load();

  // Uploads
  const drop = $('drop');
  const pick = $('pick');

  function uploadRow(name) {
    const row = document.createElement('div');
    row.className = 'up';
    const head = document.createElement('div');
    head.className = 'up-head';
    const label = document.createElement('span');
    label.textContent = name;
    const percent = document.createElement('span');
    percent.textContent = '0%';
    head.append(label, percent);
    const bar = document.createElement('div');
    bar.className = 'bar';
    const fill = document.createElement('i');
    bar.append(fill);
    row.append(head, bar);
    uploadsEl.append(row);
    return { row, percent, fill };
  }

  const CHUNK_SIZE = 4 * 1024 * 1024;
  const MAX_TRIES = 12;
  const UPLOAD_STORE_KEY = 'tayyer.uploads.v1';

  function loadUploadMap() {
    try {
      return JSON.parse(localStorage.getItem(UPLOAD_STORE_KEY) || '{}') || {};
    } catch (error) {
      return {};
    }
  }

  function saveUploadMap(map) {
    try {
      localStorage.setItem(UPLOAD_STORE_KEY, JSON.stringify(map));
    } catch (error) {}
  }

  function uploadKeyFor(file, relPath) {
    return [relPath || file.name, file.size, file.lastModified || 0].join('|');
  }
  const FAIL_TEXT = {
    'no space': 'مساحة الآيفون مش كفاية',
    'cannot write': 'تعذّر الحفظ على الآيفون',
    'cannot create': 'تعذّر إنشاء الملف على الآيفون',
    'cannot seek': 'تعذّر تجهيز الملف على الآيفون',
    'cannot save': 'تعذّر حفظ الملف على الآيفون',
    'bad chunk': 'خطأ في الرفع',
    'bad chunk size': 'خطأ في حجم الرفع',
  };

  function failureText(status, body) {
    if (status === 507) return 'مساحة الآيفون مش كفاية';
    const code = body && body.error;
    let text = code && FAIL_TEXT[code] ? FAIL_TEXT[code] : (status ? 'فشل ' + status : 'فشل اتصال');
    if (body && body.detail && code !== 'no space') {
      const detail = String(body.detail);
      if (detail) text += ' — ' + detail.slice(0, 90);
    }
    return text;
  }

  function uploadId() {
    let id = Date.now().toString(36);
    for (let i = 0; i < 3; i += 1) id += Math.random().toString(36).slice(2, 8);
    return id.replace(/[^a-z0-9]/g, '') || 'upload';
  }

  function sendBlob(url, blob, onProgress) {
    return new Promise((resolve) => {
      const xhr = new XMLHttpRequest();
      let settled = false;
      const finish = (value) => {
        if (settled) return;
        settled = true;
        resolve(value);
      };
      xhr.open('PUT', url);
      xhr.timeout = 60000;
      xhr.upload.onprogress = (event) => {
        if (event.lengthComputable && onProgress) onProgress(event.loaded);
      };
      xhr.onload = () => {
        let body = null;
        try {
          body = JSON.parse(xhr.responseText || '{}');
        } catch (error) {
          body = null;
        }
        finish({ status: xhr.status, body });
      };
      xhr.onerror = () => finish({ status: 0, body: null });
      xhr.ontimeout = () => finish({ status: 0, body: null });
      xhr.onabort = () => finish({ status: 0, body: null });
      xhr.send(blob);
    });
  }

  async function upload(item) {
    const file = item.file;
    const relPath = item.relPath || file.name;
    const slash = relPath.lastIndexOf('/');
    const dirPath = slash > 0 ? relPath.slice(0, slash) : '';
    const ui = uploadRow(relPath);
    const show = (ratio, label) => {
      const percent = Math.max(0, Math.min(100, Math.round(ratio * 100)));
      ui.fill.style.width = percent + '%';
      ui.percent.textContent = label || percent + '%';
    };
    const markFail = (label) => {
      ui.row.classList.add('fail');
      ui.percent.textContent = label;
    };
    const markDone = () => {
      ui.row.classList.add('done');
      ui.fill.style.width = '100%';
      ui.percent.textContent = 'خلص';
    };

    const total = file.size;
    if (!total) {
      const empty = await sendBlob('/up/' + encodeURIComponent(relPath) + '?k=' + encodeURIComponent(k), file, null);
      if (empty.status >= 200 && empty.status < 300) {
        markDone();
      } else if (empty.status === 403) {
        markFail('كود غلط');
      } else {
        markFail(failureText(empty.status, empty.body));
      }
      return;
    }

    const key = uploadKeyFor(file, relPath);
    const map = loadUploadMap();
    const uid = map[key] || uploadId();
    map[key] = uid;
    saveUploadMap(map);
    const forgetUid = () => {
      const latest = loadUploadMap();
      delete latest[key];
      saveUploadMap(latest);
    };

    let offset = 0;
    try {
      const statusUrl =
        '/up-status?k=' + encodeURIComponent(k) +
        '&uid=' + encodeURIComponent(uid) +
        '&total=' + total;
      const statusResponse = await fetch(statusUrl, { cache: 'no-store' });
      if (statusResponse.status === 403) {
        markFail('كود غلط');
        return;
      }
      if (statusResponse.ok) {
        const status = await statusResponse.json();
        if (status && status.done) {
          forgetUid();
          markDone();
          return;
        }
        const received = Number(status && status.received) || 0;
        if (received > 0) {
          offset = Math.max(0, Math.min(total, received));
          show(offset / total, 'استكمال تلقائي…');
        }
      }
    } catch (error) {
      // Offline right now: keep the uid and let the chunk loop retry.
    }

    let errors = 0;
    let restarts = 0;
    while (offset < total) {
      const end = Math.min(total, offset + CHUNK_SIZE);
      const blob = file.slice(offset, end);
      const url =
        '/up-chunk?k=' + encodeURIComponent(k) +
        '&uid=' + encodeURIComponent(uid) +
        '&name=' + encodeURIComponent(file.name) +
        '&path=' + encodeURIComponent(dirPath) +
        '&offset=' + offset +
        '&total=' + total;
      const result = await sendBlob(url, blob, (loaded) => {
        show((offset + Math.min(loaded, blob.size)) / total);
      });
      const body = result.body;
      if (result.status === 403) {
        markFail('كود غلط');
        return;
      }
      if (body && body.ok) {
        const received = Number(body.received) || 0;
        if (received >= total) {
          forgetUid();
          markDone();
          load();
          return;
        }
        offset = received > offset ? Math.min(total, received) : end;
        errors = 0;
        show(offset / total);
        continue;
      }
      if (result.status === 409 && body && typeof body.received === 'number' && restarts < 8) {
        restarts += 1;
        offset = Math.max(0, Math.min(total, Number(body.received) || 0));
        show(offset / total, 'استكمال…');
        continue;
      }
      if (result.status !== 0) {
        if (result.status === 507) forgetUid();
        markFail(failureText(result.status, body));
        return;
      }
      errors += 1;
      if (errors >= MAX_TRIES) {
        markFail('الاتصال قطع — أعد اختيار نفس الملف وهيكمّل تلقائيًا');
        return;
      }
      show(offset / total, 'استكمال تلقائي…');
      await new Promise((resolve) => setTimeout(resolve, Math.min(4000, 300 * Math.pow(1.7, errors))));
    }
    forgetUid();
    markDone();
    load();
  }

  async function uploadAll(items) {
    await Promise.all(items.map((item) => upload(item)));
  }

  drop.addEventListener('click', () => pick.click());
  pick.addEventListener('change', () => {
    const items = Array.from(pick.files || []).map((file) => ({
      file,
      relPath: file.webkitRelativePath || file.name,
    }));
    if (items.length) uploadAll(items);
    pick.value = '';
  });
  const pickFolderEl = $('pickFolder');
  $('pickFolderBtn').addEventListener('click', () => pickFolderEl.click());
  pickFolderEl.addEventListener('change', () => {
    const items = Array.from(pickFolderEl.files || []).map((file) => ({
      file,
      relPath: file.webkitRelativePath || file.name,
    }));
    if (items.length) uploadAll(items);
    pickFolderEl.value = '';
  });
  ['dragenter', 'dragover'].forEach((name) =>
    drop.addEventListener(name, (event) => {
      event.preventDefault();
      drop.classList.add('over');
    })
  );
  ['dragleave', 'drop'].forEach((name) =>
    drop.addEventListener(name, (event) => {
      event.preventDefault();
      drop.classList.remove('over');
    })
  );

  async function collectDropped(dataTransfer) {
    const entries = [];
    const rawItems = dataTransfer && dataTransfer.items ? Array.from(dataTransfer.items) : [];
    for (const item of rawItems) {
      if (item.kind !== 'file') continue;
      const entry = item.webkitGetAsEntry && item.webkitGetAsEntry();
      if (entry) entries.push(entry);
    }
    const collected = [];
    async function walk(entry, prefix) {
      if (entry.isFile) {
        const file = await new Promise((resolve, reject) => entry.file(resolve, reject));
        collected.push({ file, relPath: (prefix ? prefix + '/' : '') + file.name });
        return;
      }
      if (!entry.isDirectory) return;
      const reader = entry.createReader();
      const readBatch = () =>
        new Promise((resolve, reject) => {
          const all = [];
          const next = () =>
            reader.readEntries((batch) => {
              if (!batch.length) return resolve(all);
              all.push(...batch);
              next();
            }, reject);
          next();
        });
      const children = await readBatch();
      const nextPrefix = (prefix ? prefix + '/' : '') + entry.name;
      for (const child of children) {
        try {
          await walk(child, nextPrefix);
        } catch (error) {}
      }
    }
    for (const entry of entries) {
      try {
        await walk(entry, '');
      } catch (error) {}
    }
    if (collected.length) return collected;
    return Array.from((dataTransfer && dataTransfer.files) || []).map((file) => ({
      file,
      relPath: file.webkitRelativePath || file.name,
    }));
  }

  drop.addEventListener('drop', (event) => {
    event.preventDefault();
    collectDropped(event.dataTransfer).then((items) => {
      if (items.length) uploadAll(items);
    });
  });

  // Text
  const send = $('send');
  const text = $('text');
  const textStatus = $('textStatus');

  send.addEventListener('click', async () => {
    const value = text.value.trim();
    if (!value) {
      textStatus.textContent = 'اكتب حاجة الأول';
      return;
    }
    send.disabled = true;
    textStatus.textContent = 'بيتبعت...';
    try {
      const response = await fetch('/text?k=' + encodeURIComponent(k), { method: 'POST', body: value });
      if (response.ok) {
        text.value = '';
        textStatus.textContent = 'وصل على كليبورد الآيفون';
      } else {
        textStatus.textContent = 'فشل الإرسال';
      }
    } catch (error) {
      textStatus.textContent = 'فشل الاتصال';
    }
    send.disabled = false;
  });
})();
</script>
</body>
</html>
"""#
}
