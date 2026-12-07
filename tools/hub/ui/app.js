/* 永夜资源台 —— 界面逻辑 */
'use strict';

let DATA = null;
let ASSETS = [];
let TASKS = [];

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

function toast(msg) {
  const t = $('toast');
  t.textContent = msg;
  t.classList.add('on');
  clearTimeout(t._h);
  t._h = setTimeout(() => t.classList.remove('on'), 1800);
}

/* ---------------------------------------------------------------- 加载 */
async function load() {
  const r = await fetch('/api/data');
  DATA = await r.json();
  ASSETS = DATA.assets || [];
  TASKS = DATA.tasks || [];
  renderMeta();
  renderStats();
  fillPacks();
  renderAssets();
  renderTasks();
}

function renderMeta() {
  const m = DATA.meta || {};
  $('meta').textContent = `${m.branch || '?'} @ ${m.head || '?'} · 采集于 ${m.generated || '?'}`;
}

function renderStats() {
  const s = DATA.stats || {};
  const cells = [
    ['模块', s.modules, 0],
    ['资产', s.assetsTotal, 0],
    ['模型', s.models, 0],
    ['有骨骼', s.modelsWithBones, 0],
    ['有动画', s.modelsWithAnims, 0],
    ['运动部件', s.modelsWithSpecParts, s.modelsWithSpecParts ? 0 : 1],
    ['三角面', s.trisTotal, 0],
    ['最大面数', s.trisMax, s.trisMax > 12000 ? 1 : 0],
    ['任务', s.tasksTotal, 0],
    ['已关联资产', s.tasksLinked, 0],
    ['提交', s.commits, 0],
    ['缩略图', s.modelsWithThumb, 0],
    ['可复现', s.modelsReproducible, 0],
  ];
  $('stats').innerHTML = cells.map(([k, v, warn]) =>
    `<div class="stat${warn ? ' warn' : ''}"><b>${v ?? 0}</b><span>${k}</span></div>`
  ).join('');
}

/* ---------------------------------------------------------------- 资产库 */
const aFilter = { q: '', kind: '', bone: false, anim: false, nparts: false, missing: false };

function renderAssets() {
  const q = aFilter.q.toLowerCase();
  const list = ASSETS.filter((a) => {
    if (q && !a.id.toLowerCase().includes(q)) return false;
    if (aFilter.kind && a.kind !== aFilter.kind) return false;
    if (aFilter.bone && !a.hasBones) return false;
    if (aFilter.anim && !(a.anims && a.anims.length)) return false;
    if (aFilter.nparts && a.kind !== 'model') return false;
    if (aFilter.nparts && a.specParts && a.specParts.length) return false;
    if (aFilter.missing && a.exists) return false;
    return true;
  });

  $('acount').textContent = `${list.length} / ${ASSETS.length}`;

  $('agrid').innerHTML = list.map((a) => {
    let thumb;
    if (a.kind === 'model') {
      // 源库有缩略图就用它——比逐个实时渲染 3D 快得多
      if (a.thumb) {
        thumb = `<img loading="lazy" src="/src/${esc(a.thumb)}" alt=""
          onerror="this.replaceWith(Object.assign(document.createElement('div'),
          {className:'ph',textContent:'3D · ${a.tris || 0} 面'}))">`;
      } else {
        thumb = `<div class="ph">3D · ${a.tris || 0} 面</div>`;
      }
    } else if (a.exists && a.file) {
      thumb = `<img loading="lazy" src="/${esc(a.file)}" alt="">`;
    } else {
      thumb = `<div class="ph">缺失</div>`;
    }
    const tags = [];
    if (a.kind === 'model') {
      tags.push(`<span class="tag">${a.tris || 0} 面</span>`);
      if (a.hasBones) tags.push(`<span class="tag bone">骨 ${a.bones}</span>`);
      if (a.anims && a.anims.length) tags.push(`<span class="tag anim">动 ${a.anims.length}</span>`);
      if (!a.specParts || !a.specParts.length) tags.push(`<span class="tag warn">无部件</span>`);
      // 可复现 = 源库有 Blender 生成脚本，模型能重新生成而非黑盒
      if (a.reproducible) tags.push(`<span class="tag src">可复现</span>`);
    } else {
      tags.push(`<span class="tag">${esc(a.kind)}</span>`);
    }
    if (!a.exists) tags.push(`<span class="tag warn">文件缺失</span>`);

    return `<div class="card" data-aid="${esc(a.id)}">
      <div class="thumb">${thumb}</div>
      <div class="body"><div class="id">${esc(a.id)}</div>
      <div class="tags">${tags.join('')}</div></div></div>`;
  }).join('');
}

/* ---------------------------------------------------------------- 任务看板 */
const tFilter = { q: '', pack: '', st: '', linked: false };

function fillPacks() {
  const packs = [...new Set(TASKS.map((t) => t.pack))];
  $('tpack').innerHTML = '<option value="">全部工作包</option>' +
    packs.map((p) => `<option value="${esc(p)}">${esc(p)}</option>`).join('');
}

function renderTasks() {
  const q = tFilter.q.toLowerCase();
  const list = TASKS.filter((t) => {
    if (q && !(t.id.toLowerCase().includes(q) || (t.title || '').toLowerCase().includes(q))) return false;
    if (tFilter.pack && t.pack !== tFilter.pack) return false;
    if (tFilter.st && t.status !== tFilter.st) return false;
    if (tFilter.linked && !(t.assets && t.assets.length)) return false;
    return true;
  });

  $('tcount').textContent = `${list.length} / ${TASKS.length}`;

  $('tbody').innerHTML = list.map((t) => {
    const opts = [
      ['todo', '待办'], ['wip', '进行中'], ['done', '已完成'],
      ['planned', '已规划'], ['blocked', '阻塞'],
    ].map(([v, l]) =>
      `<option value="${v}"${t.status === v ? ' selected' : ''}>${l}</option>`).join('');

    const assets = (t.assets || []).slice(0, 3).map((id) =>
      `<span class="link" data-aid="${esc(id)}">${esc(id)}</span>`).join(' ');
    const more = (t.assets || []).length > 3 ? ` <span class="faint">+${t.assets.length - 3}</span>` : '';

    return `<tr>
      <td class="id">${esc(t.id)}</td>
      <td>${esc(t.title)}${t.accept ? `<div class="faint">${esc(t.accept)}</div>` : ''}</td>
      <td class="dim">${esc(t.owner || '')}</td>
      <td class="dim">${esc(t.deps || '')}</td>
      <td class="st"><select class="st s-${t.status}" data-tid="${esc(t.id)}">${opts}</select></td>
      <td>${assets}${more}</td>
    </tr>`;
  }).join('');
}

async function saveState(id, status) {
  const r = await fetch('/api/state', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ id, status }),
  });
  if (r.ok) {
    const t = TASKS.find((x) => x.id === id);
    if (t) t.status = status;
    toast(`已保存 ${id} → ${status}`);
  } else {
    toast('保存失败');
  }
}

/* ---------------------------------------------------------------- 3D 查看器 */
let R = null; // three 渲染上下文

function disposeViewer() {
  if (!R) return;
  R.raf && cancelAnimationFrame(R.raf);
  R.controls && R.controls.dispose();
  R.renderer && R.renderer.dispose();
  R = null;
}

function openViewer(a) {
  if (a.kind !== 'model') {
    toast('该资产不是 3D 模型');
    return;
  }
  $('modal').classList.add('on');
  $('mTitle').textContent = a.id;
  $('mSub').textContent = `${a.tris || 0} 面 · ${a.hasBones ? a.bones + ' 骨骼' : '无骨骼'} · ${(a.anims || []).length} 动画`;
  $('err').textContent = '';
  renderSide(a);
  initThree(a);
}

function renderSide(a) {
  const kv = (k, v) => `<div class="kv"><span>${k}</span><span>${esc(v ?? '—')}</span></div>`;
  const chips = (arr) => arr && arr.length
    ? `<div class="chips">${arr.map((x) => `<span class="chip">${esc(x)}</span>`).join('')}</div>`
    : '<div class="faint">无</div>';
  const link = (href, text) => `<a href="${esc(href)}" target="_blank" rel="noopener">${esc(text)}</a>`;

  // 源库（game_source）信息：AI 改模型时必须知道源文件在哪
  let srcBlock;
  if (a.srcGlb || a.srcObjzip || (a.srcScripts && a.srcScripts.length)) {
    const rows = [];
    if (a.srcGlb) rows.push(kv('源 GLB', a.srcGlb));
    if (a.srcObjzip) rows.push(kv('OBJ 源', a.srcObjzip));
    if (a.srcScripts && a.srcScripts.length) {
      rows.push(`<div class="kv"><span>生成脚本</span><span>${
        a.srcScripts.map((s) => link('/src/' + s, s.split('/').pop())).join('、')
      }</span></div>`);
    }
    srcBlock = `<h4>源库 game_source</h4>
      ${rows.join('')}
      ${kv('可复现', a.reproducible ? '是（Blender 脚本可重新生成）' : '否（文生 3D，不可复现）')}
      <div class="faint" style="margin-top:6px">
        ${a.reproducible
          ? '改这个模型：改生成脚本后重跑，或用 Blender 直接编辑源 GLB。'
          : '文生 3D 产物无生成脚本，只能在 Blender 里手工改或重新生成。'}
      </div>`;
  } else if (a.kind === 'model') {
    srcBlock = `<h4>源库 game_source</h4>
      <div class="faint">源库无此资产（integration 侧生成或手工制作）。</div>`;
  } else {
    srcBlock = '';
  }

  $('side').innerHTML = `
    <h4>规格</h4>
    ${kv('文件', a.file)}
    ${kv('三角面', a.tris)}
    ${kv('尺寸', a.bbox ? a.bbox.join(' × ') : (a.size || []).join(' × '))}
    ${kv('朝向', a.facing)}
    ${kv('锚点', (a.anchor || []).join(', '))}
    ${kv('体积', a.bytes ? (a.bytes / 1024).toFixed(1) + ' KB' : '—')}
    ${kv('来源', a.source || '—')}
    <h4>骨架</h4>
    ${kv('有骨骼', a.hasBones ? '是' : '否')}
    ${kv('骨骼数', a.bones || 0)}
    <h4>动画（GLB 实际）</h4>
    ${chips(a.anims)}
    <h4>声明的动作（spec.anims）</h4>
    ${chips(a.specAnims)}
    <h4>运动部件（spec.parts）</h4>
    ${chips(a.specParts)}
    <div class="faint" style="margin-top:10px">
      ${a.specParts && a.specParts.length ? '' : '未声明运动部件：逻辑层按名字找不到节点，弩机转向/炮管后坐等做不了。'}
    </div>
    ${srcBlock}`;
}

function initThree(a) {
  disposeViewer();
  const cv = $('cv');
  const stage = $('stage');
  const w = stage.clientWidth || 800;
  const h = stage.clientHeight || 600;

  const renderer = new THREE.WebGLRenderer({ canvas: cv, antialias: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.setSize(w, h, false);

  const scene = new THREE.Scene();
  scene.background = new THREE.Color(0x0b0a08);

  const cam = new THREE.PerspectiveCamera(42, w / h, 0.01, 500);
  const controls = new THREE.OrbitControls(cam, cv);

  scene.add(new THREE.HemisphereLight(0xfff2dd, 0x221a12, 1.1));
  const key = new THREE.DirectionalLight(0xffe0b0, 1.6);
  key.position.set(4, 8, 5);
  scene.add(key);
  const rim = new THREE.DirectionalLight(0x88aaff, 0.5);
  rim.position.set(-5, 3, -4);
  scene.add(rim);

  const grid = new THREE.GridHelper(20, 20, 0x3a3226, 0x231f18);
  scene.add(grid);

  R = { renderer, scene, cam, controls, mixer: null, actions: [], root: null, showBones: false, wire: false, playing: true };

  const loader = new THREE.GLTFLoader();
  loader.load('/' + a.file, (gltf) => {
    const root = gltf.scene;
    scene.add(root);
    R.root = root;

    // 骨架辅助线
    R.helpers = [];
    root.traverse((o) => {
      if (o.isSkinnedMesh && o.skeleton) {
        const hlp = new THREE.SkeletonHelper(o.skeleton.bones[0] || o);
        hlp.visible = false;
        scene.add(hlp);
        R.helpers.push(hlp);
      }
      if (o.isMesh) {
        o.material.side = THREE.DoubleSide;
      }
    });

    // 动画
    if (gltf.animations && gltf.animations.length) {
      R.mixer = new THREE.AnimationMixer(root);
      const clip = gltf.animations.find((c) => /idle/i.test(c.name)) || gltf.animations[0];
      const act = R.mixer.clipAction(clip);
      act.play();
      R.actions.push({ name: clip.name, act });
      R.clipNames = gltf.animations.map((c) => c.name);
    }

    // 相机对焦
    const box = new THREE.Box3().setFromObject(root);
    const size = box.getSize(new THREE.Vector3());
    const center = box.getCenter(new THREE.Vector3());
    const radius = Math.max(size.x, size.y, size.z) || 1;
    cam.position.set(center.x + radius * 1.5, center.y + radius * 1.1, center.z + radius * 1.8);
    controls.target.copy(center);
    controls.update();
    grid.position.y = box.min.y;

    // 动画选择器
    if (R.clipNames && R.clipNames.length > 1) {
      const sel = document.createElement('select');
      sel.style.cssText = 'margin-top:8px;width:100%;background:#1f1b14;border:1px solid #2e2820;color:#e8e2d4;border-radius:6px;padding:5px';
      R.clipNames.forEach((n) => {
        const o = document.createElement('option');
        o.value = n; o.textContent = n;
        sel.appendChild(o);
      });
      sel.value = R.actions[0].name;
      sel.onchange = () => {
        R.actions.forEach((x) => x.act.stop());
        const clip = gltf.animations.find((c) => c.name === sel.value);
        const act = R.mixer.clipAction(clip);
        act.reset().play();
        R.actions = [{ name: clip.name, act }];
      };
      const h4 = document.createElement('h4');
      h4.textContent = '切换动作';
      $('side').appendChild(h4);
      $('side').appendChild(sel);
    }
  }, undefined, (e) => {
    $('err').textContent = '加载失败：' + (e && e.message ? e.message : e);
  });

  const clock = new THREE.Clock();
  const loop = () => {
    R.raf = requestAnimationFrame(loop);
    const dt = clock.getDelta();
    if (R.mixer && R.playing) R.mixer.update(dt);
    controls.update();
    renderer.render(scene, cam);
  };
  loop();
}

function toggleBones() {
  if (!R || !R.helpers) return;
  R.showBones = !R.showBones;
  R.helpers.forEach((h) => (h.visible = R.showBones));
  $('mBones').classList.toggle('on', R.showBones);
}

function toggleWire() {
  if (!R || !R.root) return;
  R.wire = !R.wire;
  R.root.traverse((o) => {
    if (o.isMesh && o.material) o.material.wireframe = R.wire;
  });
  $('mWire').classList.toggle('on', R.wire);
}

function togglePlay() {
  if (!R) return;
  R.playing = !R.playing;
  $('mPlay').textContent = R.playing ? '暂停' : '播放';
}

function resetView() {
  if (!R || !R.root) return;
  const box = new THREE.Box3().setFromObject(R.root);
  const size = box.getSize(new THREE.Vector3());
  const c = box.getCenter(new THREE.Vector3());
  const r = Math.max(size.x, size.y, size.z) || 1;
  R.cam.position.set(c.x + r * 1.5, c.y + r * 1.1, c.z + r * 1.8);
  R.controls.target.copy(c);
  R.controls.update();
}

function closeViewer() {
  $('modal').classList.remove('on');
  disposeViewer();
}

/* ---------------------------------------------------------------- 评价台 */
async function genPrompt() {
  const r = await fetch('/api/prompt');
  const j = await r.json();
  $('prompt').value = j.prompt || '';
  toast('已生成');
}

async function doEval() {
  $('evalHint').textContent = '处理中…';
  const r = await fetch('/api/evaluate', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
  const j = await r.json();
  $('prompt').value = j.prompt || '';
  if (!j.ok) {
    $('evalHint').textContent = j.hint || '云服务未激活';
    toast('云服务未激活，请手动复制提示词');
    return;
  }
  $('evalHint').textContent = '云服务已配置';
  toast('已生成提示词');
}

function applyResult() {
  const raw = $('result').value.trim();
  if (!raw) { toast('先粘贴 AI 返回的 JSON'); return; }
  let j;
  try { j = JSON.parse(raw); } catch (e) { toast('JSON 解析失败：' + e.message); return; }

  const gaps = (j.gaps || []).map((g) =>
    `<div class="gap ${esc(g.severity || '')}"><b>${esc(g.area)}</b> · ${esc(g.severity || '')}<br>${esc(g.problem)}</div>`).join('');
  const sugs = (j.suggestions || []).map((s) =>
    `<div class="sug"><b>${esc(s.id)}</b> ${esc(s.title)}
      <span class="faint">[${esc(s.pack || '')} · ${esc(s.priority || '')}]</span><br>
      <span class="dim">${esc(s.why || '')}</span>
      ${s.deps ? `<br><span class="faint">依赖：${esc(s.deps)}</span>` : ''}</div>`).join('');
  const praise = (j.praise || []).map((p) => `<li>${esc(p)}</li>`).join('');

  $('evalOut').innerHTML = `<div class="box">
    <div class="score">${esc(j.score ?? '—')}<span class="dim" style="font-size:14px"> / 100</span></div>
    <p>${esc(j.summary || '')}</p>
    ${gaps ? `<h4>缺口</h4>${gaps}` : ''}
    ${sugs ? `<h4>新任务建议</h4>${sugs}` : ''}
    ${praise ? `<h4>做得好的</h4><ul>${praise}</ul>` : ''}
  </div>`;
}

/* ---------------------------------------------------------------- 事件 */
document.addEventListener('DOMContentLoaded', () => {
  $('tabs').addEventListener('click', (e) => {
    const b = e.target.closest('button[data-v]');
    if (!b) return;
    document.querySelectorAll('#tabs button').forEach((x) => x.classList.toggle('on', x === b));
    document.querySelectorAll('.view').forEach((v) => v.classList.toggle('on', v.id === 'v-' + b.dataset.v));
  });

  $('aq').oninput = (e) => { aFilter.q = e.target.value; renderAssets(); };
  $('akind').onchange = (e) => { aFilter.kind = e.target.value; renderAssets(); };
  document.querySelectorAll('#v-assets .chip').forEach((c) => c.onclick = () => {
    const k = c.dataset.f;
    aFilter[k] = !aFilter[k];
    c.classList.toggle('on', aFilter[k]);
    renderAssets();
  });

  $('tq').oninput = (e) => { tFilter.q = e.target.value; renderTasks(); };
  $('tpack').onchange = (e) => { tFilter.pack = e.target.value; renderTasks(); };
  $('tst').onchange = (e) => { tFilter.st = e.target.value; renderTasks(); };
  document.querySelectorAll('#v-tasks .chip').forEach((c) => c.onclick = () => {
    tFilter.linked = !tFilter.linked;
    c.classList.toggle('on', tFilter.linked);
    renderTasks();
  });

  // 任务状态保存
  $('tbody').addEventListener('change', (e) => {
    const sel = e.target.closest('select.st');
    if (!sel) return;
    sel.className = 'st s-' + sel.value;
    saveState(sel.dataset.tid, sel.value);
  });

  // 点击资产（任务表里的链接 / 资产卡片）
  document.body.addEventListener('click', (e) => {
    const link = e.target.closest('[data-aid]');
    if (!link) return;
    const a = ASSETS.find((x) => x.id === link.dataset.aid);
    if (!a) { toast('未找到资产 ' + link.dataset.aid); return; }
    if (a.kind === 'model') openViewer(a);
    else if (a.exists) window.open('/' + a.file, '_blank');
    else toast('文件缺失');
  });

  $('mBones').onclick = toggleBones;
  $('mWire').onclick = toggleWire;
  $('mPlay').onclick = togglePlay;
  $('mReset').onclick = resetView;
  $('mClose').onclick = closeViewer;
  $('modal').addEventListener('click', (e) => { if (e.target.id === 'modal') closeViewer(); });

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && $('modal').classList.contains('on')) closeViewer();
  });

  $('btnPrompt').onclick = genPrompt;
  $('btnCopy').onclick = async () => {
    const v = $('prompt').value;
    if (!v) { toast('先生成提示词'); return; }
    try { await navigator.clipboard.writeText(v); toast('已复制到剪贴板'); }
    catch { $('prompt').select(); document.execCommand('copy'); toast('已复制'); }
  };
  $('btnEval').onclick = doEval;
  $('btnApply').onclick = applyResult;

  window.addEventListener('resize', () => {
    if (!R) return;
    const st = $('stage');
    const w = st.clientWidth, h = st.clientHeight;
    if (!w || !h) return;
    R.renderer.setSize(w, h, false);
    R.cam.aspect = w / h;
    R.cam.updateProjectionMatrix();
  });

  load().catch((e) => { $('meta').textContent = '加载失败：' + e.message; });
});
