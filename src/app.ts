import express from "express";
import { pinoHttp } from "pino-http";

import { config } from "./config/index.js";
import { logger } from "./utils/logger.js";
import { metricsMiddleware, register } from "./middleware/metrics.js";

const app = express();

app.disable("x-powered-by");

app.use(express.json());

app.use(
  pinoHttp({
    logger,
    customLogLevel(req, res, err) {
      if (err || res.statusCode >= 500) return "error";
      if (res.statusCode >= 400) return "warn";
      return "info";
    },
  }),
);

app.use(metricsMiddleware);

// Application information
app.get("/", (_req, res) => {
  res.status(200).json({
    message: "Hello from DevOps Task!",
    status: "running",
    version: config.appVersion,
  });
});

// Liveness and readiness check
app.get("/health", (_req, res) => {
  res.status(200).json({
    status: "healthy",
    environment: config.environment,
  });
});

// Prometheus metrics
app.get("/metrics", async (_req, res, next) => {
  try {
    res.setHeader("Content-Type", register.contentType);
    res.end(await register.metrics());
  } catch (error) {
    next(error);
  }
});

// Handle unknown routes
app.use((_req, res) => {
  res.status(404).json({
    status: "error",
    message: "Route not found",
  });
});

// Centralized error handler
app.use(
  (
    err: Error,
    _req: express.Request,
    res: express.Response,
    _next: express.NextFunction,
  ) => {
    logger.error({ err }, "Request failed");

    res.status(500).json({
      status: "error",
      message: "Internal server error",
    });
  },
);

export default app;
