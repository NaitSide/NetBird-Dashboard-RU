const sections = [...document.querySelectorAll('[data-section]')];
const stage = document.querySelector('.stage');
const shot = document.querySelector('#shot');
const full = document.querySelector('#full');
const closeButton = document.querySelector('#close');
const state = { section: 'peers', width: matchMedia('(max-width: 720px)').matches ? '820' : '1680', locale: 'ru' };

function render() {
  const section = sections.find(b => b.dataset.section === state.section);
  const title = section.textContent;
  const src = 'demo/' + [state.section, state.locale, state.width].join('-') + '.png';
  shot.src = src;
  shot.alt = title + ' · ' + (state.locale === 'ru' ? 'Русский' : 'English') + ' · ' + state.width + ' px';
  document.querySelector('#open').href = src;
  document.querySelector('output').textContent = (sections.indexOf(section) + 1) + ' / ' + sections.length;
  for (const [key, value] of Object.entries(state)) {
    document.querySelectorAll('[data-' + key + ']').forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset[key] === value));
    });
  }
}
for (const key of Object.keys(state)) {
  document.querySelectorAll('[data-' + key + ']').forEach(button => {
    button.onclick = () => {
      state[key] = button.dataset[key];
      render();
    };
  });
}
function step(delta) {
  const index = sections.findIndex(b => b.dataset.section === state.section);
  state.section = sections[(index + delta + sections.length) % sections.length].dataset.section;
  render();
}
document.querySelector('#prev').onclick = () => step(-1);
document.querySelector('#next').onclick = () => step(1);

function expand(enabled) {
  stage.classList.toggle('expanded', enabled);
  for (const element of document.querySelectorAll('header,.sections,.controls,.caption,footer')) element.inert = enabled;
  (enabled ? closeButton : full).focus({preventScroll:true});
}
async function toggle() {
  if (stage.classList.contains('expanded')) {
    if (document.fullscreenElement) await document.exitFullscreen();
    expand(false);
  } else {
    expand(true);
    // Keep the viewport-sized fallback when the Fullscreen API is unavailable.
    try { await stage.requestFullscreen?.(); } catch {}
  }
}
full.onclick = closeButton.onclick = shot.onclick = toggle;
document.addEventListener('fullscreenchange', () => expand(document.fullscreenElement === stage));
document.addEventListener('keydown', event => {
  if (event.ctrlKey || event.altKey || event.metaKey) return;
  if (event.key === 'ArrowLeft') step(-1);
  if (event.key === 'ArrowRight') step(1);
  if (event.key === 'Escape' && stage.classList.contains('expanded')) toggle();
});
render();
