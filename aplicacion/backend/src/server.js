const { crearApp } = require("./app");

const PUERTO = Number(process.env.PORT || 8000);
const servidor = crearApp().listen(PUERTO, () => {
  console.log(JSON.stringify({ evento: "INICIO", puerto: PUERTO,
    version: process.env.APP_VERSION || "local" }));
});

// ECS envía SIGTERM al reemplazar la tarea en un despliegue: se cierra ordenadamente.
process.on("SIGTERM", () => {
  console.log(JSON.stringify({ evento: "SIGTERM", detalle: "Cerrando servidor" }));
  servidor.close(() => process.exit(0));
});
