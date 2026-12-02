// El frontend llama a la API con rutas relativas (/api/...).
// En AWS, el Application Load Balancer envía /api/* al servicio backend
// y todo lo demás al servicio frontend, por eso no hace falta CORS.
const API = "/api";
const $ = (id) => document.getElementById(id);

let tareas = [];
let filtro = "todas";

function mostrarError(msg) {
  const e = $("error");
  e.textContent = msg;
  e.hidden = !msg;
}

async function pedir(ruta, opciones = {}) {
  const r = await fetch(API + ruta, {
    headers: { "Content-Type": "application/json" },
    cache: "no-store",
    ...opciones,
  });
  if (!r.ok && r.status !== 204) {
    const cuerpo = await r.json().catch(() => ({}));
    throw new Error(cuerpo.error || `Error ${r.status}`);
  }
  return r.status === 204 ? null : r.json();
}

// ---------- Estado del sistema ----------
function insignia(id, ok, texto) {
  const el = $(id);
  el.className = "insignia " + (ok ? "ok" : "mal");
  el.textContent = texto;
}

async function cargarEstado() {
  const inicio = performance.now();
  try {
    const info = await pedir("/health");
    const ms = Math.round(performance.now() - inicio);
    insignia("estado-back", true, "En línea");
    $("ver-back").textContent = info.version;
    $("cont-back").textContent = info.contenedor;
    $("latencia").textContent = `${ms} ms`;
  } catch {
    insignia("estado-back", false, "Sin conexión");
    $("latencia").textContent = "—";
  }
  try {
    const v = await (await fetch("version.json", { cache: "no-store" })).json();
    $("ver-front").textContent = v.version;
    $("ver-hero").textContent = v.version;
  } catch {
    $("ver-front").textContent = "local";
    $("ver-hero").textContent = "local";
  }
}

// ---------- Tareas ----------
function pintar() {
  const hechas = tareas.filter((t) => t.hecha).length;
  $("c-hechas").textContent = hechas;
  $("c-pend").textContent = tareas.length - hechas;
  $("barra-progreso").style.width = tareas.length ? `${(hechas / tareas.length) * 100}%` : "0";

  const visibles = tareas.filter((t) =>
    filtro === "todas" ? true : filtro === "hechas" ? t.hecha : !t.hecha);

  const lista = $("lista");
  lista.innerHTML = "";
  for (const t of visibles) {
    const li = document.createElement("li");
    if (t.hecha) li.className = "hecha";

    const check = document.createElement("input");
    check.type = "checkbox";
    check.className = "check";
    check.checked = t.hecha;
    check.setAttribute("aria-label", `Marcar "${t.titulo}" como completada`);
    check.onchange = () => accion(() =>
      pedir(`/tareas/${t.id}`, { method: "PATCH", body: JSON.stringify({ hecha: check.checked }) }));

    const texto = document.createElement("span");
    texto.className = "texto";
    texto.textContent = t.titulo;

    const borrar = document.createElement("button");
    borrar.className = "borrar";
    borrar.type = "button";
    borrar.innerHTML = "&times;";
    borrar.title = "Eliminar";
    borrar.setAttribute("aria-label", `Eliminar "${t.titulo}"`);
    borrar.onclick = () => accion(() => pedir(`/tareas/${t.id}`, { method: "DELETE" }));

    li.append(check, texto, borrar);
    lista.append(li);
  }
  $("vacio").hidden = visibles.length > 0;
}

async function cargarTareas() {
  try {
    tareas = await pedir("/tareas");
    mostrarError("");
    pintar();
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

document.querySelectorAll(".filtros button").forEach((b) => {
  b.onclick = () => {
    filtro = b.dataset.filtro;
    document.querySelectorAll(".filtros button").forEach((x) => x.classList.toggle("activo", x === b));
    pintar();
  };
});

cargarEstado();
cargarTareas();
setInterval(cargarEstado, 15000);
