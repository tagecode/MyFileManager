/* ============================================================
   MyFileManager design board — app mock renderer
   Static design prototype. No frameworks, no external assets.
   ============================================================ */
(() => {
  'use strict';

  const ICON = (id, cls = '') =>
    `<svg class="ico ${cls}" aria-hidden="true"><use href="#${id}"/></svg>`;

  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  }[c]));

  /* ------------------------------------------------------------
     File icons (mock only — implementation uses NSWorkspace icons)
     ------------------------------------------------------------ */
  const FILE_ICONS = {
    folder: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M1.2 4.25A1.4 1.4 0 0 1 2.6 2.85h2.7l1.35 1.5h6.75a1.2 1.2 0 0 1 1.2 1.2v6.3a1.2 1.2 0 0 1-1.2 1.2H2.4a1.2 1.2 0 0 1-1.2-1.2Z" fill="#45A2E6"/><path d="M1.3 5h13.5v1H1.3Z" fill="#86C9F3" opacity=".85"/><path d="M1.9 4.2A.9.9 0 0 1 2.7 3.5h2.4L6.4 5H2a.1.1 0 0 0-.1.1Z" fill="#6DB8EE"/></svg>`,
    png: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x=".8" y="1.8" width="14.4" height="12.4" rx="2.2" fill="#3D8BC0"/><circle cx="10.9" cy="5.5" r="1.8" fill="#FFD58A"/><path d="M1.2 11.7 5 8.1l3 2.7 2-1.8 4.8 4.3v.8H2.1c-.6 0-.9-.7-.9-1.5Z" fill="#1F5C86"/><path d="m1.2 11 3.7-3.2 2.5 2.3 2-1.7 4.8 4.2" fill="none" stroke="#B6DBF0" stroke-width="1" stroke-linejoin="round" opacity=".72"/></svg>`,
    pdf: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="2.6" y="1" width="10.8" height="14" rx="1.6" fill="#F8F7F4" stroke="#C7C3BA" stroke-width=".6"/><path d="M4.4 4.9h7.2M4.4 7h6.4M4.4 9.1h5.4" stroke="#9F9A90" stroke-width="1" stroke-linecap="round"/><rect x="7.8" y="9.7" width="6" height="4.3" rx="1" fill="#D64333"/><path d="M9.2 12.9v-2h1.3c.8 0 .8 1.2 0 1.2H9.2" fill="none" stroke="#FFF" stroke-width=".7" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    xlsx: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="1.5" y="1.3" width="13" height="13.4" rx="2" fill="#2A8A52"/><rect x="3.1" y="4.1" width="9.8" height="8.4" rx=".6" fill="#37A866"/><path d="M5 6.2 11 10.6M11 6.2 5 10.6" stroke="#F0FBF3" stroke-width="1.45" stroke-linecap="round"/><path d="M3.1 7.5h9.8" stroke="#8FD4A8" stroke-width=".55" opacity=".6"/></svg>`,
    sketch: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M8 1 14.2 6 8 15 1.8 6Z" fill="#F4C84B"/><path d="M8 1 6.3 6 8 15 9.7 6Z" fill="#E5AE2F"/><path d="M1.8 6h4.5L8 1l1.7 5h4.5" fill="none" stroke="#FFF1BB" stroke-width=".8" stroke-linejoin="round" opacity=".9"/></svg>`,
    mp4: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="1" y="2.3" width="14" height="11.4" rx="2.2" fill="#2C2C30"/><path d="M3.2 3.3v9.4M12.8 3.3v9.4" stroke="#57575D" stroke-width=".9" stroke-dasharray="1.1 1.1"/><circle cx="8" cy="8" r="3.2" fill="#D4674B"/><path d="M7.1 6.4 9.5 8l-2.4 1.6Z" fill="#FFF"/></svg>`,
    md: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="2" y="1.2" width="12" height="13.6" rx="2" fill="#F6F4EF" stroke="#C8C3B9" stroke-width=".6"/><path d="M4.3 4.7h7.4M4.3 7h5.2M4.3 9.3h6.2M4.3 11.6h4" stroke="#716C63" stroke-width="1" stroke-linecap="round"/><path d="M11.5 6.6 13 8l-1.5 1.5" fill="none" stroke="#928C81" stroke-width=".85" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    zip: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="2" y="2.1" width="12" height="11.8" rx="2" fill="#CBC6B8"/><path d="M2.5 4.4h11" stroke="#AAA596" stroke-width=".9"/><rect x="7.3" y="2.3" width="1.4" height="4.4" fill="#898474"/><rect x="7.3" y="7.6" width="1.4" height="1.4" fill="#898474"/><path d="M7.3 9.7h1.4v2.4H7.3Z" fill="#716C5C"/></svg>`,
    svg: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="2" y="1.4" width="12" height="13.2" rx="2" fill="#E8E3D7" stroke="#C4BEB0" stroke-width=".6"/><circle cx="5.4" cy="5.2" r="1.2" fill="#D0674B"/><rect x="4.2" y="7.5" width="7.6" height="4.4" rx=".5" fill="#6F9587"/><path d="m4.2 11.9 2.4-2.9 1.6 1.6 1.4-1.3 2.2 2.6" fill="none" stroke="#F2EEE3" stroke-width=".7" stroke-linejoin="round"/></svg>`,
    txt: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="2.4" y="1" width="11.2" height="14" rx="2" fill="#FFFEFA" stroke="#C7C3BA" stroke-width=".6"/><path d="M4.7 4.4h6.6M4.7 6.8h6.6M4.7 9.2h6.6M4.7 11.6h4.2" stroke="#8B867D" stroke-width=".95" stroke-linecap="round"/></svg>`,
    default: `<svg class="file-icon" viewBox="0 0 16 16" aria-hidden="true"><rect x="3" y="1.4" width="10" height="13.2" rx="1.8" fill="#F2F0EA" stroke="#C7C3BA" stroke-width=".6"/><path d="M5 5.5h6M5 8h6M5 10.5h4" stroke="#8B867D" stroke-width=".95" stroke-linecap="round"/></svg>`
  };
  const fileIcon = (kind) => FILE_ICONS[kind] || FILE_ICONS.default;

  const tagLabel = { red: '待评审', blue: '首页', green: '已确认', orange: '视频', purple: '参考' };

  /* ------------------------------------------------------------
     Data
     ------------------------------------------------------------ */
  const MAIN_PATH = ['Macintosh HD', '用户', 'tage', 'Projects', '网站改版'];
  const DOWNLOAD_PATH = ['Macintosh HD', '用户', 'tage', '下载'];

  const MAIN_ITEMS = [
    { name: 'assets', kind: 'folder', date: '今天 14:22', size: '1.2 GB', type: '文件夹', count: 128 },
    { name: 'src', kind: 'folder', date: '今天 13:40', size: '324 MB', type: '文件夹', count: 46 },
    { name: '交付文档', kind: 'folder', date: '昨天 18:10', size: '186 MB', type: '文件夹', count: 38 },
    { name: '视觉探索.sketch', kind: 'sketch', date: '昨天 19:02', size: '48.2 MB', type: 'Sketch 文稿', tags: ['red'], detail: '12 个画板' },
    { name: '设计规范.pdf', kind: 'pdf', date: '12月12日 11:30', size: '12.8 MB', type: 'PDF 文稿', tags: ['green'], detail: '24 页 · PDF 1.7' },
    { name: '竞品分析.xlsx', kind: 'xlsx', date: '12月11日 16:20', size: '2.1 MB', type: '电子表格', detail: '3 个工作表' },
    { name: '品牌宣传片.mp4', kind: 'mp4', date: '12月13日 18:04', size: '286 MB', type: 'MPEG-4 影片', cloud: true, tags: ['orange'], detail: '02:14 · 1080p' },
    { name: '首页-暗色.png', kind: 'png', date: '今天 14:22', size: '8.4 MB', type: 'PNG 图像', tags: ['red', 'blue'], git: 'M', detail: '2560 × 1600' },
    { name: '首页-亮色.png', kind: 'png', date: '今天 14:18', size: '8.1 MB', type: 'PNG 图像', git: 'M', detail: '2560 × 1600' },
    { name: '移动端-首页.png', kind: 'png', date: '今天 13:50', size: '6.2 MB', type: 'PNG 图像', git: 'A', detail: '1284 × 2778' },
    { name: '图标规范.pdf', kind: 'pdf', date: '12月9日 10:40', size: '5.4 MB', type: 'PDF 文稿', detail: '16 页 · PDF 1.7' },
    { name: '内容清单.xlsx', kind: 'xlsx', date: '12月12日 09:15', size: '1.2 MB', type: '电子表格', detail: '2 个工作表' },
    { name: '图标.svg', kind: 'svg', date: '12月9日 11:02', size: '28 KB', type: 'SVG 图像', git: 'A', detail: '矢量 · 24 × 24' },
    { name: 'README.md', kind: 'md', date: '今天 11:02', size: '12 KB', type: 'Markdown', detail: '1,284 字符' },
    { name: '上线检查清单.md', kind: 'md', date: '今天 09:40', size: '6 KB', type: 'Markdown', git: 'M', detail: '38 行' },
    { name: '素材清单.md', kind: 'md', date: '昨天 16:02', size: '3 KB', type: 'Markdown', detail: '21 行' },
    { name: '归档.zip', kind: 'zip', date: '12月10日 10:15', size: '4.2 MB', type: 'ZIP 归档', cloud: true, detail: '12 个文件' },
    { name: '字体说明.txt', kind: 'txt', date: '12月8日 17:30', size: '2 KB', type: '纯文本文稿', detail: '46 行' }
  ];

  const RIGHT_ITEMS = [
    { name: '安装包', kind: 'folder', date: '今天 09:20', size: '612 MB', type: '文件夹', count: 14 },
    { name: '截图', kind: 'folder', date: '昨天 21:14', size: '86 MB', type: '文件夹', count: 27 },
    { name: '合同-终稿.pdf', kind: 'pdf', date: '今天 10:12', size: '2.4 MB', type: 'PDF 文稿', tags: ['green'], detail: '6 页 · PDF 1.7' },
    { name: '客户资料.zip', kind: 'zip', date: '昨天 16:30', size: '18 MB', type: 'ZIP 归档', cloud: true, detail: '8 个文件' },
    { name: '发票-11月.pdf', kind: 'pdf', date: '12月1日 15:32', size: '412 KB', type: 'PDF 文稿', detail: '2 页 · PDF 1.4' },
    { name: '参考图.png', kind: 'png', date: '昨天 12:20', size: '3.2 MB', type: 'PNG 图像', detail: '1920 × 1080' },
    { name: '交付说明.txt', kind: 'txt', date: '12月8日 10:05', size: '1 KB', type: '纯文本文稿', detail: '18 行' },
    { name: '报价单.xlsx', kind: 'xlsx', date: '12月5日 14:50', size: '328 KB', type: '电子表格', detail: '1 个工作表' }
  ];

  const SEARCH_ITEMS = [
    { name: 'cover-light.png', kind: 'png', date: '今天 14:20', size: '12.2 MB', type: 'PNG 图像', location: 'assets · 封面', tags: ['red'] },
    { name: 'hero.png', kind: 'png', date: '今天 14:18', size: '8.4 MB', type: 'PNG 图像', location: 'assets · 网页' },
    { name: '首页-暗色.png', kind: 'png', date: '今天 14:22', size: '8.4 MB', type: 'PNG 图像', location: '网站改版', tags: ['blue'], git: 'M' },
    { name: '首页-亮色.png', kind: 'png', date: '今天 14:18', size: '8.1 MB', type: 'PNG 图像', location: '网站改版', git: 'M' },
    { name: '移动端-首页.png', kind: 'png', date: '今天 13:50', size: '6.2 MB', type: 'PNG 图像', location: '交付文档 · 移动端', git: 'A' },
    { name: '界面截图-02.png', kind: 'png', date: '昨天 12:20', size: '6.8 MB', type: 'PNG 图像', location: '交付文档 · 设计稿' }
  ];

  const FOLDERS = {
    left: { title: '网站改版', path: MAIN_PATH, count: 18, size: '1.4 GB', modified: '今天 14:22' },
    right: { title: '下载', path: DOWNLOAD_PATH, count: 8, size: '733 MB', modified: '今天 10:12' }
  };

  const DEFAULT_SELECTION = { left: ['首页-暗色.png'], right: [] };

  /* ------------------------------------------------------------
     Small formatting helpers
     ------------------------------------------------------------ */
  const fmtSize = (bytes) => {
    if (!bytes) return '0 KB';
    if (bytes >= 1024 ** 3) return `${(bytes / 1024 ** 3).toFixed(1)} GB`;
    if (bytes >= 1024 ** 2) return `${(bytes / 1024 ** 2).toFixed(1)} MB`;
    if (bytes >= 1024) return `${Math.round(bytes / 1024)} KB`;
    return `${bytes} B`;
  };

  const sizeToBytes = (s) => {
    const m = String(s).match(/([\d.]+)\s*(GB|MB|KB|B)/i);
    if (!m) return 0;
    const n = parseFloat(m[1]);
    const unit = m[2].toUpperCase();
    return n * ({ B: 1, KB: 1024, MB: 1024 ** 2, GB: 1024 ** 3 }[unit] || 1);
  };

  const totalSize = (items) => fmtSize(items.reduce((sum, it) => sum + sizeToBytes(it.size), 0));

  const selectionTotal = (items, names) =>
    fmtSize(items.filter((it) => names.includes(it.name)).reduce((sum, it) => sum + sizeToBytes(it.size), 0));

  const kindSummary = (items, names) => {
    const sel = items.filter((it) => names.includes(it.name));
    if (!sel.length) return '';
    const kinds = [...new Set(sel.map((it) => it.type))];
    return kinds.length === 1 ? kinds[0] : `${kinds.length} 种类型`;
  };

  /* ------------------------------------------------------------
     Toolbar, sidebar, pathbar
     ------------------------------------------------------------ */
  const toolbarHTML = (cfg, activeFolder, isSearch) => {
    const search = isSearch
      ? `<div class="searchbox expanded">
          ${ICON('i-search')}
          <span class="search-text">${esc(cfg.query)}</span>
          <span class="search-clear" title="清除搜索">${ICON('i-x')}</span>
        </div>`
      : `<div class="searchbox">
          ${ICON('i-search')}
          <span class="search-text">搜索 ${esc(activeFolder.title)}</span>
          <span class="keycap">⌘F</span>
        </div>`;

    const activity = cfg.transferCount > 0
      ? `<button class="activity-pill" data-action="activity" title="传输队列" aria-label="传输队列，${cfg.transferCount} 项">
          ${ringHTML(cfg.transferProgress || 58)}<span>${cfg.transferCount}</span>
        </button>`
      : `<button class="tb-btn" title="传输队列" aria-label="传输队列">${ICON('i-activity')}</button>`;

    return `
      <div class="toolbar">
        <button class="tb-btn" title="隐藏或显示侧栏" aria-label="隐藏或显示侧栏">${ICON('i-sidebar')}</button>
        <span class="tb-sep"></span>
        <div class="tb-group tb-nav">
          <button class="tb-btn" title="后退（⌘[）" aria-label="后退">${ICON('i-chev-left')}</button>
          <button class="tb-btn disabled" title="前进（⌘]）" aria-label="前进">${ICON('i-chev-right')}</button>
          <button class="tb-btn" title="上级文件夹（⌘↑）" aria-label="上级文件夹">${ICON('i-chev-up')}</button>
        </div>
        ${pathbarHTML(activeFolder.path, isSearch)}
        ${search}
        <div class="tb-actions">
          <button class="tb-btn caret" title="更改排序方式" aria-label="更改排序方式">${ICON('i-sort')}${ICON('i-chev-down', 'caret-ico')}</button>
          <button class="tb-btn caret" title="视图与显示选项" aria-label="视图与显示选项">${ICON('i-list')}${ICON('i-chev-down', 'caret-ico')}</button>
          <button class="tb-btn" title="新建文件夹（⇧⌘N）" aria-label="新建文件夹">${ICON('i-folder-plus')}</button>
          <span class="divider"></span>
          <button class="tb-btn ${cfg.layout === 'dual' ? 'on' : ''}" data-action="layout" title="切换双面板（⌃⌘D）" aria-label="切换双面板">${ICON('i-split')}</button>
          ${activity}
          <button class="tb-btn ${cfg.inspector ? 'on' : ''}" data-action="inspector" title="显示或隐藏检查器（⌥⌘I）" aria-label="显示或隐藏检查器">${ICON('i-inspector')}</button>
          <button class="tb-btn" title="更多操作" aria-label="更多操作">${ICON('i-more')}</button>
        </div>
      </div>`;
  };

  const pathbarHTML = (path, compact) => {
    if (compact) {
      return `<div class="pathbar compact">${path.slice(-1).map((name) => `<span class="crumb current">${ICON('i-folder')}${esc(name)}</span>`).join('')}</div>`;
    }
    return `<div class="pathbar">${path.map((name, i) => {
      const sep = i ? ICON('i-chev-right', 'crumb-sep') : '';
      const cls = i === path.length - 1 ? 'crumb current' : 'crumb';
      return `${sep}<span class="${cls}">${i === path.length - 1 ? ICON('i-folder') : ''}${esc(name)}</span>`;
    }).join('')}</div>`;
  };

  const sidebarHTML = (activeKey) => {
    const favorites = [
      ['home', '主目录', 'i-home'],
      ['desktop', '桌面', 'i-desktop'],
      ['documents', '文稿', 'i-doc'],
      ['download', '下载', 'i-download'],
      ['movies', '影片', 'i-film'],
      ['music', '音乐', 'i-music'],
      ['pictures', '图片', 'i-photo']
    ];

    const row = (key, label, icon, extra = '') => `
      <div class="side-row ${activeKey === key ? 'active' : ''}">
        ${ICON(icon)}<span class="side-name">${esc(label)}</span>${extra}
      </div>`;

    const volume = (name, free, fill) => `
      <div class="side-row volume">
        ${ICON('i-disk')}
        <div class="vol-copy">
          <div class="vol-top"><span class="vol-name">${esc(name)}</span><span class="vol-free">${esc(free)} 可用</span></div>
          <div class="vol-track"><div class="vol-fill" style="width:${fill}%"></div></div>
        </div>
      </div>`;

    return `
      <aside class="sidebar" aria-label="侧栏">
        <div class="sidebar-top">
          <span class="traffic r"></span><span class="traffic y"></span><span class="traffic g"></span>
        </div>
        <div class="sidebar-scroll">
          <div class="side-section">
            <div class="side-label">${ICON('i-chev-down')}个人收藏</div>
            ${favorites.map(([key, label, icon]) => row(key, label, icon)).join('')}
          </div>
          <div class="side-section">
            <div class="side-label">${ICON('i-chev-down')}iCloud</div>
            ${row('cloud', 'iCloud 云盘', 'i-cloud', `<span class="side-name" style="display:none"></span>`)}
          </div>
          <div class="side-section">
            <div class="side-label">${ICON('i-chev-down')}位置</div>
            ${volume('Macintosh HD', '184.2 GB', 74)}
            ${volume('素材盘', '1.2 TB', 62)}
          </div>
          <div class="side-section">
            <div class="side-label">${ICON('i-chev-down')}书签</div>
            ${row('bookmark-site', '网站改版', 'i-bookmark')}
            ${row('bookmark-client', '客户交付', 'i-bookmark')}
            ${row('bookmark-temp', '临时文件', 'i-bookmark')}
          </div>
        </div>
        <div class="sidebar-bottom"><span>2 个宗卷</span><span>⌘F 搜索</span></div>
      </aside>`;
  };

  /* ------------------------------------------------------------
     Tabs / query / list
     ------------------------------------------------------------ */
  const tabstripHTML = (tabs, activeName) => `
    <div class="tabstrip">
      ${tabs.map((name) => `
        <div class="tab ${name === activeName ? 'active' : ''}">
          ${ICON('i-folder', 'tab-ico')}
          <span class="tab-name">${esc(name)}</span>
          <span class="tab-close">${ICON('i-x')}</span>
        </div>`).join('')}
      <span class="tab-plus" title="新建标签页（⌘T）">${ICON('i-plus')}</span>
    </div>`;

  const querybarHTML = (cfg) => `
    <div class="querybar">
      <span class="qchip"><b>kind:</b>image ${ICON('i-x')}</span>
      <span class="qchip"><b>size:</b>&gt;5MB ${ICON('i-x')}</span>
      <span class="scope-pill">网站改版及子文件夹${ICON('i-chev-down')}</span>
      <span class="qstate"><span class="spinner"></span>扫描中<span class="qclear">清除</span></span>
    </div>`;

  const listHeadHTML = (isSearch) => isSearch ? `
    <div class="list-head search-grid">
      <span class="h-cell name">名称${ICON('i-chev-up', 'h-sort')}</span>
      <span class="h-cell">位置</span>
      <span class="h-cell">修改日期</span>
      <span class="h-cell right">大小</span>
    </div>` : `
    <div class="list-head">
      <span class="h-cell name">名称${ICON('i-chev-up', 'h-sort')}</span>
      <span class="h-cell">修改日期</span>
      <span class="h-cell right">大小</span>
      <span class="h-cell col-kind">种类</span>
    </div>`;

  const rowHTML = (item, paneKey, selected, isSearch) => {
    const tags = (item.tags || []).map((c) =>
      `<span class="tag-dot ${c}" title="标签：${tagLabel[c] || c}"></span>`).join('');
    const git = item.git ? `<span class="git-badge" title="Git 状态：${item.git === 'M' ? '已修改' : item.git === 'A' ? '新文件' : item.git}">${item.git}</span>` : '';
    const cloud = item.cloud ? `<span class="cloud-mark" title="iCloud 云盘">${ICON('i-cloud')}</span>` : '';
    const tagsMarkup = tags ? `<span class="row-tags">${tags}</span>` : '';
    const nameCell = `<span class="name-cell">${fileIcon(item.kind)}<span class="name-text">${esc(item.name)}</span>${tagsMarkup}${git}${cloud}</span>`;
    const cls = `list-row ${isSearch ? 'search-grid' : ''} ${selected ? 'selected' : ''}`;
    const attrs = `data-pane="${paneKey}" data-name="${esc(item.name)}" aria-selected="${selected ? 'true' : 'false'}"`;

    if (isSearch) {
      return `<div class="${cls}" ${attrs}>
        ${nameCell}
        <span class="loc-cell">${ICON('i-folder')}<span>${esc(item.location || '网站改版')}</span></span>
        <span class="meta">${esc(item.date)}</span>
        <span class="meta size">${esc(item.size)}</span>
      </div>`;
    }
    return `<div class="${cls}" ${attrs}>
      ${nameCell}
      <span class="meta">${esc(item.date)}</span>
      <span class="meta size">${esc(item.size)}</span>
      <span class="meta col-kind">${esc(item.type)}</span>
    </div>`;
  };

  const paneHTML = (cfg, paneKey) => {
    const isSearch = cfg.mode === 'search' && paneKey === 'left' && !cfg.dualSearchPane;
    const items = cfg.items[paneKey] || [];
    const selected = cfg.selection[paneKey] || [];
    const folders = cfg.folders[paneKey];
    const tabs = cfg.tabs[paneKey] || [folders.title];
    const showTabs = cfg.layout === 'dual' || tabs.length > 1;
    const compact = cfg.layout === 'dual';

    return `
      <div class="pane ${cfg.activePane === paneKey ? 'active' : 'inactive'} ${compact ? 'compact' : ''}" data-pane="${paneKey}">
        ${showTabs ? tabstripHTML(tabs, folders.title) : ''}
        ${isSearch ? querybarHTML(cfg) : ''}
        <div class="list-pane">
          ${listHeadHTML(isSearch)}
          <div class="list-body">
            ${items.map((item) => rowHTML(item, paneKey, selected.includes(item.name), isSearch)).join('')}
          </div>
        </div>
      </div>`;
  };

  /* ------------------------------------------------------------
     Preview art for inspector
     ------------------------------------------------------------ */
  const previewMiniSite = () => `
    <div class="preview-mini-site">
      <div class="ms-nav"><span class="ms-logo"></span><i></i><i></i><i></i></div>
      <div class="ms-hero">
        <div class="ms-copy">
          <span class="ms-eyebrow"></span>
          <span class="ms-line"></span>
          <span class="ms-line short"></span>
          <span class="ms-line thin"></span>
          <span class="ms-cta"></span>
        </div>
        <div class="ms-art"><span class="orb"></span><span class="bar"></span></div>
      </div>
    </div>`;

  const previewPaper = () => `
    <div class="preview-paper">
      <div class="page"><i></i><i></i><i></i><i></i><i></i><i></i></div>
    </div>`;

  const previewGrid = () => `
    <div class="preview-grid">
      <div class="sheet">${Array.from({ length: 20 }, () => '<i></i>').join('')}</div>
    </div>`;

  const previewSketch = () => `
    <div class="preview-sketch">
      <div class="artboard"><i></i><i></i><i></i><div class="block"></div></div>
    </div>`;

  const previewVideo = () => `
    <div class="preview-video">
      <span class="play">${ICON('i-play')}</span>
      <span class="time"></span>
    </div>`;

  const previewFolder = (item) => `
    <div class="preview-folder">
      ${fileIcon('folder')}
      <span class="count">${esc(item.count || 0)} 项</span>
    </div>`;

  const previewZip = () => `
    <div class="preview-zip">
      <div class="zip-stack"><i></i><i></i><i></i><span class="zipper"></span></div>
    </div>`;

  const previewSvg = () => `
    <div class="preview-svg">${fileIcon('svg')}</div>`;

  const previewPhoto = () => `
    <div class="preview-photo">
      <span class="pp-sun"></span>
      <span class="pp-mountain a"></span>
      <span class="pp-mountain b"></span>
    </div>`;

  const previewHTML = (item) => {
    if (item.kind === 'folder') return previewFolder(item);
    if (item.kind === 'pdf') return previewPaper();
    if (item.kind === 'xlsx') return previewGrid();
    if (item.kind === 'sketch') return previewSketch();
    if (item.kind === 'mp4') return previewVideo();
    if (item.kind === 'zip') return previewZip();
    if (item.kind === 'svg') return previewSvg();
    if (item.kind === 'md' || item.kind === 'txt') return previewPaper();
    if (item.kind === 'png') return item.name.includes('首页') ? previewMiniSite() : previewPhoto();
    return previewPhoto();
  };

  /* ------------------------------------------------------------
     Inspector
     ------------------------------------------------------------ */
  const metaRow = (label, value) =>
    `<div class="meta-row"><span class="label">${esc(label)}</span><span class="val">${value}</span></div>`;

  const inspectorTags = (tags) => {
    const chips = (tags || []).map((c) => `<span class="insp-tag"><span class="tag-dot ${c}"></span>${tagLabel[c] || c}</span>`).join('');
    return `<div class="insp-tags">${chips}<span class="insp-tag add">＋</span></div>`;
  };

  const gitRow = (item) => {
    if (!item.git) return '';
    const label = item.git === 'M' ? '已修改 · 尚未暂存' : item.git === 'A' ? '新文件 · 待提交' : '已跟踪';
    return `<div class="meta-row"><span class="label">版本控制</span><span class="val"><span class="insp-git"><span class="git-badge">${item.git}</span>${label}</span></span></div>`;
  };

  const singleInspectorBody = (item, folder) => `
    <div class="insp-preview">${previewHTML(item)}</div>
    <div class="insp-title">${esc(item.name)}</div>
    <div class="insp-kind">${esc(item.type)}${item.detail ? ` · ${esc(item.detail)}` : ''}</div>
    <div class="insp-actions">
      <button class="ibtn">${ICON('i-eye')}快速查看 <span class="keycap">空格</span></button>
      <button class="ibtn icon-only" title="复制路径">${ICON('i-copy')}</button>
    </div>
    <div class="insp-section">
      <div class="insp-label">信息</div>
      ${metaRow('种类', esc(item.type))}
      ${metaRow('大小', `${esc(item.size)}（磁盘占用 ${esc(item.size)}）`)}
      ${metaRow('修改', esc(item.date))}
      ${metaRow('创建', `${esc(item.name.includes('首页') ? '12月10日' : '12月8日')} 09:18`)}
    </div>
    <div class="insp-section">
      <div class="insp-label">标签</div>
      ${inspectorTags(item.tags)}
    </div>
    <div class="insp-section">
      <div class="insp-label">位置</div>
      ${metaRow('文件夹', `<span class="path-val"><span>${esc(folder.title)}</span><button class="copy" title="复制路径">${ICON('i-copy')}</button></span>`)}
      ${gitRow(item)}
    </div>`;

  const multiInspectorBody = (items, names, folder) => {
    const sel = items.filter((it) => names.includes(it.name));
    const previews = sel.slice(0, 3).map((it) => `<div class="card">${fileIcon(it.kind)}</div>`).join('');
    return `
      <div class="insp-multi-preview">${previews}</div>
      <div class="insp-title">已选择 ${sel.length} 项</div>
      <div class="insp-kind">${esc(kindSummary(items, names))}</div>
      <div class="insp-actions">
        <button class="ibtn">${ICON('i-folder-plus')}压缩 ${sel.length} 项</button>
        <button class="ibtn icon-only" title="更多操作">${ICON('i-more')}</button>
      </div>
      <div class="insp-section">
        <div class="insp-label">合计</div>
        ${metaRow('大小', esc(selectionTotal(items, names)))}
        ${metaRow('位置', esc(folder.title))}
      </div>
      <div class="insp-section">
        <div class="insp-label">共同标签</div>
        ${inspectorTags([...new Set(sel.flatMap((it) => it.tags || []))])}
      </div>
      <div class="insp-section">
        <div class="insp-label">下一步</div>
        <div class="meta-row"><span class="label">拖放</span><span class="val">拖到另一侧或文件夹即可复制</span></div>
        <div class="meta-row"><span class="label">键盘</span><span class="val">空格预览 · ⌥⌘C 复制路径</span></div>
      </div>`;
  };

  const overviewInspectorBody = (folder) => `
    <div class="insp-overview">
      <div class="ov-icon">${fileIcon('folder')}</div>
      <h3>${esc(folder.title)}</h3>
      <p>文件夹摘要 · 尚未选择项目</p>
      <div class="ov-stats">
        ${metaRow('项目', `${folder.count} 项`)}
        ${metaRow('大小', esc(folder.size))}
        ${metaRow('修改', esc(folder.modified))}
        ${metaRow('位置', esc(folder.path.slice(0, 1).join('') + ' › … › ' + folder.path.slice(-1)[0]))}
      </div>
      <div class="ov-hint"><span class="keycap">空格</span><span>选择文件后可快速查看并查看元数据</span></div>
    </div>`;

  const inspectorHTML = (cfg) => {
    const pane = cfg.activePane === 'right' && cfg.layout === 'dual' ? 'right' : 'left';
    const items = cfg.items[pane] || [];
    const names = cfg.selection[pane] || [];
    const folder = cfg.folders[pane];
    let body;
    if (names.length === 0) {
      body = `<div class="insp-scroll">${overviewInspectorBody(folder)}</div>`;
    } else if (names.length === 1) {
      const item = items.find((it) => it.name === names[0]) || items[0];
      body = `<div class="insp-scroll">${singleInspectorBody(item, folder)}</div>`;
    } else {
      body = `<div class="insp-scroll">${multiInspectorBody(items, names, folder)}</div>`;
    }
    return `<aside class="inspector" aria-label="检查器">${body}</aside>`;
  };

  /* ------------------------------------------------------------
     Status bar / drawer / conflict sheet
     ------------------------------------------------------------ */
  const statusbarHTML = (cfg) => {
    const pane = cfg.activePane === 'right' && cfg.layout === 'dual' ? 'right' : 'left';
    const items = cfg.items[pane] || [];
    const names = cfg.selection[pane] || [];
    const folder = cfg.folders[pane];
    const paneTag = cfg.layout === 'dual' ? `<span class="pane-tag">${pane === 'left' ? '左侧' : '右侧'}</span>` : '';

    if (cfg.mode === 'search') {
      return `<div class="statusbar">
        <div class="status-left"><span class="pane-tag">搜索</span><span>「${esc(folder.title)}」及子文件夹</span><span class="status-dot"></span><span>${items.length} 项结果</span></div>
        <div class="status-right"><span class="status-activity">${ICON('i-search')}已扫描 4,238 项</span><span class="status-dot"></span><span>停止</span></div>
      </div>`;
    }

    let left = `${folder.count} 项 · ${esc(folder.size)}`;
    if (names.length > 0) {
      left = `已选 ${names.length} 项 · ${esc(selectionTotal(items, names))}`;
    }

    const right = cfg.transferCount > 0
      ? `<span class="status-activity"><i class="pulse-dot"></i>${cfg.transferActive || 1} 传输中 · 34.2 MB/s</span><span class="status-dot"></span><span>184.2 GB 可用</span>`
      : `<span>184.2 GB 可用</span>`;

    return `<div class="statusbar">
      <div class="status-left">${paneTag}<span>${left}</span></div>
      <div class="status-right">${right}</div>
    </div>`;
  };

  const ringHTML = (p) => {
    const r = 6;
    const len = 2 * Math.PI * r;
    const dash = Math.max(0, Math.min(100, p)) / 100 * len;
    return `<span class="ring" aria-hidden="true">
      <svg class="ring-svg" viewBox="0 0 16 16">
        <circle cx="8" cy="8" r="${r}" fill="none" stroke="var(--track)" stroke-width="1.8"/>
        <circle cx="8" cy="8" r="${r}" fill="none" stroke="var(--accent)" stroke-width="1.8" stroke-linecap="round" stroke-dasharray="${dash} ${len}" transform="rotate(-90 8 8)"/>
      </svg>
      ${ICON('i-activity')}
    </span>`;
  };

  const jobHTML = ({ name, kind, status, route, progress, percent, state, action }) => {
    const actionButton = action === 'retry'
      ? `<button class="job-retry">${ICON('i-retry')}重试</button>`
      : `<button class="tb-btn" title="${state === 'paused' ? '继续' : '暂停'}" aria-label="${state === 'paused' ? '继续' : '暂停'}">${ICON(state === 'paused' ? 'i-play' : 'i-pause')}</button>`;
    return `<div class="job ${state || ''}">
      <div class="job-icon">${fileIcon(kind)}</div>
      <div class="job-main">
        <div class="job-line">
          <span class="job-name">${esc(name)}</span>
          <span class="job-status ${state === 'failed' ? 'error' : ''}">${state === 'failed' ? ICON('i-warning') : ''}${esc(status)}</span>
        </div>
        <div class="job-route">${ICON('i-folder')}${esc(route)}</div>
        <div class="job-progress"><i style="width:${progress}%"></i></div>
      </div>
      <div class="job-side">
        <span class="job-percent">${state === 'failed' ? '—' : `${percent}%`}</span>
        ${actionButton}
        <button class="tb-btn" title="取消" aria-label="取消">${ICON('i-x')}</button>
      </div>
    </div>`;
  };

  const drawerHTML = () => `
    <section class="activity-drawer" aria-label="传输队列">
      <div class="drawer-head">
        <span class="drawer-title">传输</span>
        <span class="drawer-summary">1 进行中 · 1 已暂停 · 1 需处理</span>
        <span class="drawer-spacer"></span>
        <button class="drawer-link">${ICON('i-pause')}全部暂停</button>
        <button class="tb-btn" title="收起传输抽屉" aria-label="收起传输抽屉">${ICON('i-chev-down')}</button>
      </div>
      <div class="drawer-body">
        ${jobHTML({ name: '品牌宣传片.mp4', kind: 'mp4', status: '复制中 · 34.2 MB/s · 还剩 12 秒', route: '下载 › 素材盘 / 2026', progress: 62, percent: 62, state: 'running', action: 'pause' })}
        ${jobHTML({ name: '设计规范.pdf', kind: 'pdf', status: '已暂停 · 等待 Wi‑Fi', route: '素材盘 / 交付文档', progress: 31, percent: 31, state: 'paused', action: 'play' })}
        ${jobHTML({ name: '归档.zip', kind: 'zip', status: '磁盘空间不足 · 还需要 1.8 GB', route: '素材盘 / 备份 / 2026', progress: 86, percent: 86, state: 'failed', action: 'retry' })}
      </div>
    </section>`;

  const sheetHTML = () => `
    <div class="sheet-layer">
      <section class="conflict-sheet" role="dialog" aria-modal="true" aria-labelledby="sheet-title">
        <div class="sheet-head">
          <div class="warning-ico">${ICON('i-warning')}</div>
          <div>
            <h2 class="sheet-title" id="sheet-title">2 个文件已存在</h2>
            <div class="sheet-sub">复制到「网站改版 / 交付文档」时发现同名文件</div>
          </div>
          <div class="sheet-step">2 / 13</div>
        </div>
        <div class="compare-grid">
          <div class="compare-card">
            <div class="compare-label"><span>源文件 · assets</span><span class="new">较新</span></div>
            <div class="compare-main">
              <div class="compare-thumb"><div class="doc-thumb"><div class="page"><i></i><i></i><i></i><i></i><i></i></div></div></div>
              <div class="compare-file">
                <div class="compare-name">设计规范.pdf</div>
                <div class="compare-meta">12.8 MB<br>12月12日 11:30</div>
              </div>
            </div>
            <div class="compare-diff">${ICON('i-arrow-right')}源文件较新 1 天</div>
          </div>
          <div class="compare-card">
            <div class="compare-label"><span>目标 · 交付文档</span><span>已存在</span></div>
            <div class="compare-main">
              <div class="compare-thumb"><div class="doc-thumb"><div class="page"><i></i><i></i><i></i><i></i><i></i></div></div></div>
              <div class="compare-file">
                <div class="compare-name">设计规范.pdf</div>
                <div class="compare-meta">12.4 MB<br>12月11日 16:20</div>
              </div>
            </div>
            <div class="compare-diff" style="color:var(--secondary)">${ICON('i-info')}目标版本将被保留或替换</div>
          </div>
        </div>
        <div class="choice-label">如何处理这个文件？</div>
        <div class="choice-group" role="radiogroup" aria-label="冲突处理方式">
          <button class="choice" role="radio" aria-checked="false">
            <span class="radio"></span>
            <span><span class="choice-title">跳过</span><span class="choice-sub">保留目标，跳过这个源文件</span></span>
          </button>
          <button class="choice selected" role="radio" aria-checked="true">
            <span class="radio"></span>
            <span><span class="choice-title">保留两者</span><span class="choice-sub">源文件重命名为「设计规范 2.pdf」</span></span>
          </button>
          <button class="choice" role="radio" aria-checked="false">
            <span class="radio"></span>
            <span><span class="choice-title">替换</span><span class="choice-sub">目标移到废纸篓，源文件写入</span></span>
          </button>
        </div>
        <div class="sheet-options">
          <label class="check-row"><span class="checkbox checked">${ICON('i-check')}</span>替换时将原文件移到废纸篓（可撤销）</label>
          <label class="check-row"><span class="checkbox"></span>将相同选择应用于其余 12 个冲突</label>
        </div>
        <div class="sheet-foot">
          <div class="sheet-hint">${ICON('i-info')}冲突 2 / 13 · 还有 12 个待处理</div>
          <button class="sheet-btn">取消</button>
          <button class="sheet-btn primary">保留两者并继续</button>
        </div>
      </section>
    </div>`;

  /* ------------------------------------------------------------
     Assemble window
     ------------------------------------------------------------ */
  const appHTML = (cfg) => {
    const activeKey = cfg.activePane === 'right' ? 'download' : 'bookmark-site';
    const current = cfg.folders[cfg.activePane] || cfg.folders.left;
    const isSearch = cfg.mode === 'search';
    const panes = cfg.layout === 'dual'
      ? paneHTML(cfg, 'left') + paneHTML(cfg, 'right')
      : paneHTML(cfg, 'left');

    return `
      <div class="app-window theme-${cfg.theme}">
        ${sidebarHTML(activeKey)}
        <div class="main">
          ${toolbarHTML(cfg, current, isSearch)}
          <div class="body">
            <div class="content-col">
              <div class="panes">${panes}</div>
              ${statusbarHTML(cfg)}
              ${cfg.drawer ? drawerHTML() : ''}
            </div>
            ${cfg.inspector ? inspectorHTML(cfg) : ''}
          </div>
        </div>
        ${cfg.conflict ? sheetHTML() : ''}
      </div>`;
  };

  /* ------------------------------------------------------------
     State factories
     ------------------------------------------------------------ */
  const stateBase = (overrides = {}) => ({
    theme: 'light',
    layout: 'single',
    inspector: false,
    activePane: 'left',
    selection: { left: [...DEFAULT_SELECTION.left], right: [...DEFAULT_SELECTION.right] },
    mode: 'browse',
    query: '',
    transferCount: 0,
    transferActive: 1,
    transferProgress: 0,
    drawer: false,
    conflict: false,
    tabs: { left: ['网站改版'], right: ['下载'] },
    ...overrides
  });

  const configFromState = (state) => ({
    ...state,
    items: { left: state.mode === 'search' ? SEARCH_ITEMS : MAIN_ITEMS, right: RIGHT_ITEMS },
    folders: {
      left: state.mode === 'search' ? { ...FOLDERS.left, count: SEARCH_ITEMS.length, size: totalSize(SEARCH_ITEMS) } : FOLDERS.left,
      right: FOLDERS.right
    },
    tabs: {
      left: state.layout === 'dual' ? ['网站改版', '下载'] : ['网站改版'],
      right: ['下载', '交付文档']
    }
  });

  const dualState = stateBase({
    layout: 'dual',
    selection: { left: ['视觉探索.sketch'], right: ['合同-终稿.pdf'] },
  });

  const searchState = stateBase({
    mode: 'search',
    query: 'kind:image size:>5MB',
    inspector: false,
    selection: { left: ['cover-light.png'], right: [] }
  });

  const transferState = stateBase({
    theme: 'dark',
    mode: 'browse',
    selection: { left: ['品牌宣传片.mp4'], right: [] },
    transferCount: 3,
    transferActive: 1,
    transferProgress: 58,
    drawer: true
  });

  const conflictState = stateBase({
    selection: { left: ['设计规范.pdf'], right: [] },
    conflict: true
  });

  /* ------------------------------------------------------------
     Mount helpers
     ------------------------------------------------------------ */
  const fitMount = (mount) => {
    const width = mount.clientWidth || 1360;
    mount.style.setProperty('--window-scale', width / 1360);
  };

  const renderStatic = (mount, state) => {
    const cfg = configFromState(state);
    mount.innerHTML = appHTML(cfg);
    fitMount(mount);
  };

  /* ------------------------------------------------------------
     Hero interactive preview
     ------------------------------------------------------------ */
  const heroEl = document.getElementById('hero-window');

  const heroState = stateBase();

  const renderHero = () => {
    if (!heroEl) return;
    renderStatic(heroEl, heroState);
  };

  const updateControls = () => {
    document.querySelectorAll('[data-control]').forEach((btn) => {
      const control = btn.dataset.control;
      const value = btn.dataset.value;
      if (control === 'theme') btn.classList.toggle('active', heroState.theme === value);
      if (control === 'layout') btn.classList.toggle('active', heroState.layout === value);
      if (control === 'inspector') btn.setAttribute('aria-pressed', String(heroState.inspector));
    });
  };

  const setLayout = (layout) => {
    heroState.layout = layout;
    if (layout === 'single') {
      heroState.activePane = 'left';
    } else {
      heroState.activePane = 'left';
    }
    renderHero();
    updateControls();
  };

  const toggleInspector = () => {
    heroState.inspector = !heroState.inspector;
    renderHero();
    updateControls();
  };

  document.querySelectorAll('[data-control]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const control = btn.dataset.control;
      if (control === 'theme') {
        heroState.theme = btn.dataset.value;
        renderHero();
      } else if (control === 'layout') {
        setLayout(btn.dataset.value);
      } else if (control === 'inspector') {
        toggleInspector();
      }
      updateControls();
    });
  });

  if (heroEl) {
    heroEl.addEventListener('click', (e) => {
      const action = e.target.closest('[data-action]');
      if (action) {
        const act = action.dataset.action;
        if (act === 'inspector') toggleInspector();
        if (act === 'layout') setLayout(heroState.layout === 'dual' ? 'single' : 'dual');
        return;
      }

      const row = e.target.closest('.list-row');
      if (row) {
        const pane = row.dataset.pane;
        const name = row.dataset.name;
        if (!pane || !name) return;
        heroState.activePane = pane;
        const current = heroState.selection[pane] || [];
        if (e.metaKey || e.ctrlKey) {
          heroState.selection[pane] = current.includes(name)
            ? current.filter((n) => n !== name)
            : [...current, name];
        } else {
          heroState.selection[pane] = [name];
        }
        renderHero();
        return;
      }

      if (e.target.closest('.list-body') && !e.target.closest('.list-row')) {
        const pane = e.target.closest('.pane')?.dataset.pane;
        if (pane) {
          heroState.activePane = pane;
          heroState.selection[pane] = [];
          renderHero();
        }
      }
    });
  }

  /* ------------------------------------------------------------
     Boot
     ------------------------------------------------------------ */
  const init = () => {
    renderHero();
    updateControls();

    const dualMount = document.getElementById('dual-window');
    if (dualMount) renderStatic(dualMount, dualState);

    const searchMount = document.getElementById('search-window');
    if (searchMount) renderStatic(searchMount, searchState);

    const transferMount = document.getElementById('transfer-window');
    if (transferMount) renderStatic(transferMount, transferState);

    const conflictMount = document.getElementById('conflict-window');
    if (conflictMount) renderStatic(conflictMount, conflictState);

    document.querySelectorAll('.window-mount').forEach((mount) => {
      fitMount(mount);
      if (typeof ResizeObserver !== 'undefined') {
        const ro = new ResizeObserver(() => fitMount(mount));
        ro.observe(mount);
      }
    });

    document.querySelectorAll('[data-inspector-sample]').forEach((el) => {
      const kind = el.dataset.inspectorSample;
      let body;
      if (kind === 'overview') body = overviewInspectorBody(FOLDERS.left);
      if (kind === 'single') body = singleInspectorBody(MAIN_ITEMS.find((it) => it.name === '首页-暗色.png'), FOLDERS.left);
      if (kind === 'multi') body = multiInspectorBody(MAIN_ITEMS, ['视觉探索.sketch', '首页-暗色.png', '品牌宣传片.mp4'], FOLDERS.left);
      el.innerHTML = `<aside class="inspector" aria-label="检查器示例"><div class="insp-scroll">${body}</div></aside>`;
    });

    /* Scroll reveal */
    const revealEls = document.querySelectorAll('.reveal');
    if ('IntersectionObserver' in window) {
      const io = new IntersectionObserver((entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add('in');
            io.unobserve(entry.target);
          }
        });
      }, { rootMargin: '0px 0px -8% 0px', threshold: 0.06 });
      revealEls.forEach((el) => io.observe(el));
    } else {
      revealEls.forEach((el) => el.classList.add('in'));
    }

    window.addEventListener('resize', () => {
      document.querySelectorAll('.window-mount').forEach(fitMount);
    });
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
