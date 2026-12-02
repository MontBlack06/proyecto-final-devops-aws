// El frontend llama a la API con rutas relativas (/api/...).
// En AWS, el Application Load Balancer envía /api/* al servicio backend
// y todo lo demás al servicio frontend, por eso no hace falta CORS.
const API = "/api";

const $ = (id) => document.getElementById(id);

function mostrarError(msg) {
  const e = $("error");
  e.textContent = msg;
  e.hidden = !msg;
}

async function pedir(ruta, opciones = {}) {
  const r = await fetch(API + ruta, {
    headers: { "Content-Type": "application/json" },
    ...opciones,
  });
  if (!r.ok && r.status !== 204) {
    const cuerpo = await r.json().catch(() => ({}));
    throw new Error(cuerpo.error || `Error ${r.status}`);
  }
  return r.status === 204 ? null : r.json();
}

async function cargarEstado() {
  try {
    const info = await pedir("/health");
    $("estado-back").innerHTML = '<span class="punto ok"></span> En línea';
    $("ver-back").textContent = info.version;
    $("cont-back").textContent = info.contenedor;
  } catch {
    $("estado-back").innerHTML = '<span class="punto mal"></span> Sin conexión';
  }
  try {
    const v = await (await fetch("version.json", { cache: "no-store" })).json();
    $("ver-front").textContent = v.version;
  } catch {
    $("ver-front").textContent = "local";
  }
}

function pintar(tareas) {
  const lista = $("lista");
  lista.innerHTML = "";
  for (const t of tareas) {
    const li = document.createElement("li");
    li.className = t.hecha ? "hecha" : "";

    const check = document.createElement("input");
    check.type = "checkbox";
    check.checked = t.hecha;
    check.setAttribute("aria-label", "Marcar como hecha");
    check.onchange = () => accion(() =>
      pedir(`/tareas/${t.id}`, { method: "PATCH", body: JSON.stringify({ hecha: check.checked }) }));

    const texto = document.createElement("span");
    texto.textContent = t.titulo;

    const borrar = document.createElement("button");
    borrar.className = "borrar";
    borrar.textContent = "Eliminar";
    borrar.onclick = () => accion(() => pedir(`/tareas/${t.id}`, { method: "DELETE" }));

    li.append(check, texto, borrar);
    lista.append(li);
  }
}

async function cargarTareas() {
  try {
    pintar(await pedir("/tareas"));
    mostrarError("");
  } catch (e) {
    mostrarError("No se pudo cargar la lista: " + e.message);
  }
}

async function accion(fn) {
  try {
    await fn();
    await cargarTareas();
  } catch (e) {
    mostrarError(e.message);
  }
}

$("form").onsubmit = (ev) => {
  ev.preventDefault();
  const titulo = $("titulo").value.trim();
  if (!titulo) return;
  accion(async () => {
    await pedir("/tareas", { method: "POST", body: JSON.stringify({ titulo }) });
    $("titulo").value = "";
  });
};

cargarEstado();
cargarTareas();
