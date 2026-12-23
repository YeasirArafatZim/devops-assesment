import app from "./app.js";
import { config } from "./config/index.js";
import { logger } from "./utils/logger.js";

const server = app.listen(config.port, () => {
  logger.info(
    {
      port: config.port,
      environment: config.environment,
      version: config.appVersion,
    },
    "Application server started",
  );
});

let shuttingDown = false;

function gracefulShutdown(signal: string) {
  if (shuttingDown) return;

  shuttingDown = true;

  logger.info({ signal }, "Graceful shutdown initiated");

  const forceShutdown = setTimeout(() => {
    logger.error("Shutdown timeout exceeded; closing connections");
    server.closeAllConnections();
    process.exitCode = 1;
  }, 10000);

  forceShutdown.unref();

  server.close((error) => {
    clearTimeout(forceShutdown);

    if (error) {
      logger.error({ err: error }, "Error during server shutdown");
      process.exitCode = 1;
      return;
    }

    logger.info("Application server stopped gracefully");
  });
}

process.on("SIGTERM", () => gracefulShutdown("SIGTERM"));
process.on("SIGINT", () => gracefulShutdown("SIGINT"));
