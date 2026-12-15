// Shared by the demo apps: saved state, a message line, and copying pictures from one app to another.
export const load = (key, fresh) => { try { return JSON.parse(localStorage.getItem(key)) ?? fresh() } catch { return fresh() } }
export const save = (key, value) => localStorage.setItem(key, JSON.stringify(value))
export const el = (tag, props = {}, ...kids) => {
  const e = document.createElement(tag)
  for (const [k, v] of Object.entries(props)) k.startsWith('on') ? e.addEventListener(k.slice(2), v) : k in e && !k.includes('-') ? e[k] = v : e.setAttribute(k, v)
  e.append(...kids.filter(k => k != null))
  return e
}
let timer
export const say = text => {
  const t = document.getElementById('toast') ?? document.body.appendChild(el('div', { id: 'toast', role: 'status' }))
  t.textContent = text
  clearTimeout(timer)
  timer = setTimeout(() => t.textContent = '', 2600)
}
export const copyPicture = async (canvas, name) => {
  const url = canvas.toDataURL('image/png')
  save('clip', { name, url })
  window.webkit?.messageHandlers?.copy?.postMessage({ name, url })  // Inside Skylight Demo
  try {
    const blob = await new Promise(done => canvas.toBlob(done))
    await navigator.clipboard.write([new ClipboardItem({ 'image/png': blob })])
  } catch {}  // The apps can still hand it to each other.
  say(`${name} copied`)
}
export const clip = () => window.COPIED ?? load('clip', () => null)  // Skylight Demo sets COPIED in every window: shared storage can lag
if ('serviceWorker' in navigator && location.protocol === 'http:') navigator.serviceWorker.register('/sw.js').catch(() => {})
