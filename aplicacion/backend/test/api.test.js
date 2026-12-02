// Pruebas que ejecuta el Pipeline 2 antes de construir la imagen.
// Si alguna falla, no se publica nada en ECR.
const { test } = require("node:test");
const assert = require("node:assert");
const { crearApp } = require("../src/app");

async function conServidor(fn) {
  const servidor = crearApp().listen(0);
  const base = `http://127.0.0.1:${servidor.address().port}`;
  try { await fn(base); } finally { servidor.close(); }
}

test("GET /api/health responde ok", () => conServidor(async (base) => {
  const r = await fetch(`${base}/api/health`);
  assert.strictEqual(r.status, 200);
  assert.strictEqual((await r.json()).estado, "ok");
}));

test("GET /api/tareas devuelve una lista", () => conServidor(async (base) => {
  const datos = await (await fetch(`${base}/api/tareas`)).json();
  assert.ok(Array.isArray(datos) && datos.length > 0);
}));

test("POST /api/tareas crea una tarea", () => conServidor(async (base) => {
  const r = await fetch(`${base}/api/tareas`, { method: "POST",
    headers: { "Content-Type": "application/json" }, body: JSON.stringify({ titulo: "Probar" }) });
  assert.strictEqual(r.status, 201);
  assert.strictEqual((await r.json()).titulo, "Probar");
}));

test("POST sin título devuelve 400", () => conServidor(async (base) => {
  const r = await fetch(`${base}/api/tareas`, { method: "POST",
    headers: { "Content-Type": "application/json" }, body: JSON.stringify({}) });
  assert.strictEqual(r.status, 400);
}));

test("JSON mal formado devuelve 400", () => conServidor(async (base) => {
  const r = await fetch(`${base}/api/tareas`, { method: "POST",
    headers: { "Content-Type": "application/json" }, body: "{malo" });
  assert.strictEqual(r.status, 400);
}));

test("PATCH y DELETE de una tarea inexistente devuelven 404", () => conServidor(async (base) => {
  const p = await fetch(`${base}/api/tareas/999`, { method: "PATCH",
    headers: { "Content-Type": "application/json" }, body: JSON.stringify({ hecha: true }) });
  const d = await fetch(`${base}/api/tareas/999`, { method: "DELETE" });
  assert.strictEqual(p.status, 404);
  assert.strictEqual(d.status, 404);
}));
