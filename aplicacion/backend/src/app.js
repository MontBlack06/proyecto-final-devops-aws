// API REST del gestor de tareas.
// Se separa de server.js para poder probarla sin abrir un puerto.
const express = require("express");
const os = require("os");

function crearApp() {
  const app = express();
  app.use(express.json({ limit: "10kb" }));

  // Datos en memoria (suficiente para la demo; cada tarea de ECS tiene su propia lista).
  let tareas = [
    { id: 1, titulo: "Pipeline 1: Terraform crea la infraestructura", hecha: true },
    { id: 2, titulo: "Pipeline 2: construir y publicar imágenes en ECR", hecha: true },
    { id: 3, titulo: "Pipeline 3: desplegar en ECS Fargate", hecha: false },
  ];
  let siguienteId = 4;

  // Registro sencillo de cada petición (va a CloudWatch Logs por el driver awslogs).
  app.use((req, res, next) => {
    const inicio = Date.now();
    res.on("finish", () => {
      if (req.path !== "/api/health") {
        console.log(JSON.stringify({ metodo: req.method, ruta: req.path,
          estado: res.statusCode, ms: Date.now() - inicio }));
      }
    });
    next();
  });

  // Salud: la usan el ALB (health check) y el Pipeline 3 (prueba de humo).
  app.get("/api/health", (req, res) => {
    res.json({
      estado: "ok",
      servicio: "backend",
      version: process.env.APP_VERSION || "local",
      contenedor: os.hostname(),
      hora: new Date().toISOString(),
    });
  });

  app.get("/api/tareas", (req, res) => res.json(tareas));

  app.post("/api/tareas", (req, res) => {
    const titulo = typeof req.body?.titulo === "string" ? req.body.titulo.trim() : "";
    if (!titulo) return res.status(400).json({ error: "El título es obligatorio" });
    if (titulo.length > 120) return res.status(400).json({ error: "Máximo 120 caracteres" });
    const tarea = { id: siguienteId++, titulo, hecha: false };
    tareas.push(tarea);
    res.status(201).json(tarea);
  });

  app.patch("/api/tareas/:id", (req, res) => {
    const tarea = tareas.find((t) => t.id === Number(req.params.id));
    if (!tarea) return res.status(404).json({ error: "Tarea no encontrada" });
    if (typeof req.body?.hecha === "boolean") tarea.hecha = req.body.hecha;
    res.json(tarea);
  });

  app.delete("/api/tareas/:id", (req, res) => {
    const antes = tareas.length;
    tareas = tareas.filter((t) => t.id !== Number(req.params.id));
    if (tareas.length === antes) return res.status(404).json({ error: "Tarea no encontrada" });
    res.status(204).end();
  });

  app.use("/api", (req, res) => res.status(404).json({ error: "Ruta no encontrada" }));

  // Errores no controlados (por ejemplo, JSON mal formado): respuesta limpia, sin trazas al cliente.
  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    console.error(JSON.stringify({ error: err.message, ruta: req.path }));
    const estado = err.type === "entity.parse.failed" ? 400 : 500;
    res.status(estado).json({ error: estado === 400 ? "JSON inválido" : "Error interno" });
  });

  return app;
}

module.exports = { crearApp };
