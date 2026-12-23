import "dotenv/config";

const port = Number(process.env.PORT ?? 8080);

const logLevel = process.env.LOG_LEVEL ?? "info";

const validLogLevels = [
  "fatal",
  "error",
  "warn",
  "info",
  "debug",
  "trace",
] as const;

if (!Number.isInteger(port) || port < 1 || port > 65535) {
  throw new Error("Invalid PORT environment variable");
}

if (!validLogLevels.includes(logLevel as (typeof validLogLevels)[number])) {
  throw new Error(`Invalid LOG_LEVEL: ${logLevel}`);
}

export const config = Object.freeze({
  port,
  logLevel: logLevel as (typeof validLogLevels)[number],
  environment: process.env.NODE_ENV ?? "development",
  appVersion: process.env.APP_VERSION ?? "1.0.0",
});
