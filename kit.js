// Small helpers shared by both apps.
export const ku = n => String(n).replace(/\d/g, d => '٠١٢٣٤٥٦٧٨٩'[d]);

export const lat = s => String(s ?? '').replace(/[٠-٩۰-۹]/g, d => d.charCodeAt(0) & 15);
export const over100 = r => r ? r.mark ?? (r.total ? Math.floor(r.score * 100 / r.total) : 0) : 0;

// A field that shows every digit typed or pasted into it as a Kurdish digit.
export function digits(props) {
  const n = el('input', { type: 'text', inputMode: 'numeric', dir: 'ltr', autocomplete: 'off', ...props, className: 'kn', value: ku(props.value ?? '') });
  n.addEventListener('input', () => { const v = ku(n.value); if (v !== n.value) { const at = n.selectionStart; n.value = v; try { n.setSelectionRange(at, at); } catch { /* not focused */ } } });
  return n;
}
// Pictures the admin added. An id never changes its picture, so each phone downloads it once.
const pics = {};
export function picture(id, call) {
  return pics[id] ||= (async () => {
    let c = null; const k = 'khaki-img-' + id;
    try { c = await caches.open('khaki-images'); const hit = await c.match('/' + k); if (hit) return await hit.text(); } catch { /* no cache here */ }
    const { data } = await call('image', { id }); if (!/^data:image\/(jpeg|webp|png);base64,/.test(data)) throw new Error('bad picture');
    try { await c?.put('/' + k, new Response(data)); } catch { /* full */ }
    return data;
  })().catch(e => { delete pics[id]; throw e; });
}
export function photo(id, call, alt = '') { const n = el('img', { alt, className: 'own' }); picture(id, call).then(d => n.src = d, () => n.remove()); return n; }
// Everything on the site the admin can reword, recolour or replace. An empty value means "use this default".
export const DEF = {
  name: 'تەحینی خۆماڵی خاکی', title1: 'پاکترین', title2: 'تەحین', slogan: 'لە دڵی سروشتەوە بۆ خوانەکەت', enter: 'دەستپێبکە',
  wa: '07731153524', vb: '07731153524', fb: 'https://www.facebook.com/share/1ABNVXgV6f/', fbName: 'پەیجی خاکی', waOn: 'on', vbOn: 'on', fbOn: 'on',
  tabHome: 'سەرەکی', tabQuiz: 'پێشبڕکێ', tabOrder: 'داواکردن', tabAbout: 'دەربارە', quizOn: 'on', orderOn: 'on', aboutOn: 'on', howOn: 'on', photosOn: 'on', welcomeOn: 'on',
  openTitle: 'بەشداری بکە و بچۆ ناو تیروپشک', soonTitle: 'پێشبڕکێی نوێ بەم زووانە', soonText: 'چاوەڕێمان بە', soonBtn: 'بەم زووانە دەست پێ دەکات', endTitle: 'خولەکە کۆتایی هات', endText: 'سوپاس بۆ بەشداربووان', startBtn: 'دەستپێکردنی پێشبڕکێ',
  goodsTitle: 'تەحینەکەمان', howTitle: 'چۆن بەشداری دەکەیت؟', how1: 'ناو و شارەکەت بنووسە', how1s: 'هەر کەسێک لە هەر خولێکدا یەک جار', how2: 'وەڵامی پرسیارەکان بدەوە', how3: 'بچۆ ناو تیروپشکەکەوە',
  entryTitle: 'ناو و شارەکەت بنووسە', entryText: 'ئەگەر لە تیروپشکدا دەرچوویت، ناو و شارەکەت ڕادەگەیەنین.',
  mcqTitle: 'پرسیارەکانی هەڵبژاردن', mcqText: 'لە هەر پرسیارێکدا یەک وەڵام ڕاستە.', tfTitle: 'پرسیارەکانی ڕاست و هەڵە', tfText: 'ڕستەکە بخوێنەوە و بڕیار بدە.',
  winText: 'ناوت چووە تیروپشکەوە', loseText: 'سوپاس بۆ بەشداریت', keepText: 'وێنەی شاشەکە هەڵبگرە. ئەگەر ببیتە براوە، تەنها بەم کۆدە خەڵاتەکەت وەردەگریت.', noteOn: 'on', noteTitle: 'تێبینییەکت هەیە؟', noteText: 'پێشنیار یان ڕەخنەت بۆمان بنووسە. تەنها بەڕێوەبەر دەیبینێت.', shareText: 'لە پێشبڕکێی تەحینی خۆماڵی خاکی نمرەی {نمرە} لە ١٠٠م هێنا. تۆش خۆت تاقی بکەرەوە:',
  orderMsg: 'سڵاو، دەمەوێت تەحینی خاکی داوا بکەم:', aboutTitle: 'دەربارەی خاکی', wonTitle: 'براوەکان', wonText: 'ئەگەر ناوی خۆتت لێرە بینی، کۆدی بەشداریکردنەکەت بە وەتسئەپ بۆمان بنێرە.',
  cMain: '#a86e26', cQuiz: '#8c2f27', cOrder: '#4b5b2a', cAbout: '#22645b', cBg: '#f8f1e5', imgLogo: '', imgHero: '', imgBanner: '', imgAbout: '',
};
export const T = (site, k) => (site && site[k]) || DEF[k];
export const phoneOf = p => { let d = lat(p).replace(/\D/g, '').replace(/^00/, ''); return d.startsWith('0') ? '964' + d.slice(1) : d; };
export const phoneText = p => { const d = lat(p).replace(/\D/g, ''); return ku(/^0\d{10}$/.test(d) ? `${d.slice(0, 4)} ${d.slice(4, 7)} ${d.slice(7)}` : d); };
// White lettering has to stay readable, so a colour that is too light is deepened.
export function deep(hex) {
  let c = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)); const lum = v => v.map(x => (x /= 255) <= .03928 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4).reduce((s, x, i) => s + x * [.2126, .7152, .0722][i], 0);
  for (let i = 0; i < 40 && 1.05 / (lum(c) + .05) < 4.2; i++) c = c.map(x => x * .94); return '#' + c.map(x => Math.round(x).toString(16).padStart(2, '0')).join('');
}
export function paintSite(site, call, root = document.documentElement) {
  const hex = k => /^#[0-9a-f]{6}$/i.test(T(site, k)) ? T(site, k) : DEF[k], set = (n, v) => root.style.setProperty(n, v), dark = (c, p) => `color-mix(in srgb, ${c} ${p}%, #1b120b)`;
  for (const [k, n] of [['cMain', '--cta'], ['cQuiz', '--pom'], ['cOrder', '--olive'], ['cAbout', '--pine']]) { if (!site?.[k]) { root.style.removeProperty(n); root.style.removeProperty(n + '2'); continue; } const c = deep(hex(k)); set(n, c); set(n + '2', dark(c, 80)); }
  site?.cBg ? set('--bg', hex('cBg')) : root.style.removeProperty('--bg');
  for (const [k, n] of [['imgHero', '--hero'], ['imgBanner', '--banner']]) { if (site?.[k]) picture(site[k], call).then(d => { set(n, `url(${d})`); root.classList.toggle('own-' + k, true); }, () => {}); else { root.style.removeProperty(n); root.classList.remove('own-' + k); } }
  document.querySelectorAll('[data-img]').forEach(n => { const id = site?.[n.dataset.img], base = n.dataset.base ||= n.getAttribute('src'); if (n.dataset.now === (id || '')) return; n.dataset.now = id || ''; if (id) picture(id, call).then(d => n.src = d, () => {}); else n.src = base; });
}

export const tel = p => el('span', { className: 'kn' }, ku(p));

export function el(tag, props = {}, ...kids) {
  const svg = /^(svg|path|g|circle|ellipse|rect|line|text|defs|clipPath|use)$/.test(tag);
  const n = svg ? document.createElementNS('http://www.w3.org/2000/svg', tag) : document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (v == null || v === false) continue;
    if (k.startsWith('on')) n.addEventListener(k.slice(2), v);
    else if (k in n && !svg && k !== 'style' && k !== 'list') n[k] = v;
    else n.setAttribute(k, v === true ? '' : v);
  }
  n.append(...kids.flat(9).filter(k => k != null && k !== false));
  return n;
}

export const store = {
  get(k) { try { return JSON.parse(localStorage.getItem(k)); } catch { return null; } },
  set(k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, JSON.stringify(v)); } catch { /* private mode */ } },
};

// Interface icons: Lucide (ISC licence).
const ICONS = {
 "house": "<path d=\"M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8\" /> <path d=\"M3 10a2 2 0 0 1 .709-1.528l7-6a2 2 0 0 1 2.582 0l7 6A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z\" />",
 "trophy": "<path d=\"M10 14.66V17a1 1 0 0 1-1 1 2 2 0 0 0-2 2v2\" /> <path d=\"M14 14.66V17a1 1 0 0 0 1 1 2 2 0 0 1 2 2v2\" /> <path d=\"M17.916 10H19.5A2.5 2.5 0 0 0 22 7.5V5a1 1 0 0 0-1-1h-3\" /> <path d=\"M4 22h16\" /> <path d=\"M6 9a6 6 0 0 0 12 0V3a1 1 0 0 0-1-1H7a1 1 0 0 0-1 1z\" /> <path d=\"M6.084 10H4.5A2.5 2.5 0 0 1 2 7.5V5a1 1 0 0 1 1-1h3\" />",
 "shopping-bag": "<path d=\"M16 10a4 4 0 0 1-8 0\" /> <path d=\"M3.103 6.034h17.794\" /> <path d=\"M3.4 5.467a2 2 0 0 0-.4 1.2V20a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6.667a2 2 0 0 0-.4-1.2l-2-2.667A2 2 0 0 0 17 2H7a2 2 0 0 0-1.6.8z\" />",
 "info": "<circle cx=\"12\" cy=\"12\" r=\"10\" /> <path d=\"M12 16v-4\" /> <path d=\"M12 8h.01\" />",
 "chevron-left": "<path d=\"m15 18-6-6 6-6\" />",
 "arrow-right": "<path d=\"M5 12h14\" /> <path d=\"m12 5 7 7-7 7\" />",
 "plus": "<path d=\"M5 12h14\" /> <path d=\"M12 5v14\" />",
 "minus": "<path d=\"M5 12h14\" />",
 "map-pin": "<path d=\"M20 10c0 4.993-5.539 10.193-7.399 11.799a1 1 0 0 1-1.202 0C9.539 20.193 4 14.993 4 10a8 8 0 0 1 16 0\" /> <circle cx=\"12\" cy=\"10\" r=\"3\" />",
 "message-circle": "<path d=\"M2.992 16.342a2 2 0 0 1 .094 1.167l-1.065 3.29a1 1 0 0 0 1.236 1.168l3.413-.998a2 2 0 0 1 1.099.092 10 10 0 1 0-4.777-4.719\" />",
 "phone": "<path d=\"M13.832 16.568a1 1 0 0 0 1.213-.303l.355-.465A2 2 0 0 1 17 15h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2A18 18 0 0 1 2 4a2 2 0 0 1 2-2h3a2 2 0 0 1 2 2v3a2 2 0 0 1-.8 1.6l-.468.351a1 1 0 0 0-.292 1.233 14 14 0 0 0 6.392 6.384\" />",
 "clock": "<circle cx=\"12\" cy=\"12\" r=\"10\" /> <path d=\"M12 6v6l4 2\" />",
 "check": "<path d=\"M20 6 9 17l-5-5\" />",
 "share-2": "<circle cx=\"18\" cy=\"5\" r=\"3\" /> <circle cx=\"6\" cy=\"12\" r=\"3\" /> <circle cx=\"18\" cy=\"19\" r=\"3\" /> <line x1=\"8.59\" x2=\"15.42\" y1=\"13.51\" y2=\"17.49\" /> <line x1=\"15.41\" x2=\"8.59\" y1=\"6.51\" y2=\"10.49\" />",
 "list-checks": "<path d=\"M13 5h8\" /> <path d=\"M13 12h8\" /> <path d=\"M13 19h8\" /> <path d=\"m3 17 2 2 4-4\" /> <path d=\"m3 7 2 2 4-4\" />",
 "sliders-horizontal": "<path d=\"M10 5H3\" /> <path d=\"M12 19H3\" /> <path d=\"M14 3v4\" /> <path d=\"M16 17v4\" /> <path d=\"M21 12h-9\" /> <path d=\"M21 19h-5\" /> <path d=\"M21 5h-7\" /> <path d=\"M8 10v4\" /> <path d=\"M8 12H3\" />",
 "users": "<path d=\"M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2\" /> <path d=\"M16 3.128a4 4 0 0 1 0 7.744\" /> <path d=\"M22 21v-2a4 4 0 0 0-3-3.87\" /> <circle cx=\"9\" cy=\"7\" r=\"4\" />",
 "pencil": "<path d=\"M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32a2 2 0 0 0 .83-.497z\" /> <path d=\"m15 5 4 4\" />",
 "trash-2": "<path d=\"M10 11v6\" /> <path d=\"M14 11v6\" /> <path d=\"M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6\" /> <path d=\"M3 6h18\" /> <path d=\"M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2\" />",
 "arrow-up": "<path d=\"m5 12 7-7 7 7\" /> <path d=\"M12 19V5\" />",
 "arrow-down": "<path d=\"M12 5v14\" /> <path d=\"m19 12-7 7-7-7\" />",
 "user": "<path d=\"M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2\" /> <circle cx=\"12\" cy=\"7\" r=\"4\" />",
 "gift": "<path d=\"M12 7v14\" /> <path d=\"M20 11v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-8\" /> <path d=\"M7.5 7a1 1 0 0 1 0-5A4.8 8 0 0 1 12 7a4.8 8 0 0 1 4.5-5 1 1 0 0 1 0 5\" /> <rect x=\"3\" y=\"7\" width=\"18\" height=\"4\" rx=\"1\" />",
 "external-link": "<path d=\"M15 3h6v6\" /> <path d=\"M10 14 21 3\" /> <path d=\"M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6\" />",
 "lightbulb": "<path d=\"M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.7.7 1.3 1.5 1.5 2.5\" /> <path d=\"M9 18h6\" /> <path d=\"M10 22h4\" />",
 "x": "<path d=\"M18 6 6 18\" /> <path d=\"m6 6 12 12\" />",
 "ticket": "<path d=\"M2 9a3 3 0 0 1 0 6v2a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-2a3 3 0 0 1 0-6V7a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2Z\" /> <path d=\"M13 5v2\" /> <path d=\"M13 17v2\" /> <path d=\"M13 11v2\" />",
 "log-out": "<path d=\"m16 17 5-5-5-5\" /> <path d=\"M21 12H9\" /> <path d=\"M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4\" />",
 "lock": "<rect width=\"18\" height=\"11\" x=\"3\" y=\"11\" rx=\"2\" ry=\"2\" /> <path d=\"M7 11V7a5 5 0 0 1 10 0v4\" />",
 "calendar": "<path d=\"M8 2v3\" /> <path d=\"M16 2v3\" /> <rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"2\" /> <path d=\"M3 9h18\" />"
};
export function icon(name, size = 22) {
  const s = el('svg', { viewBox: '0 0 24 24', width: size, height: size, fill: 'none', stroke: 'currentColor', 'stroke-width': 1.8, 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' });
  s.innerHTML = ICONS[name]; return s;
}
export const money = n => ku(Number(n).toLocaleString('en-US')) + ' د.ع';
