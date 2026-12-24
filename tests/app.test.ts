import { describe, it, expect } from "vitest";
import request from "supertest";
import app from "../src/app";
import { config } from "../src/config/index";

describe("Application API Tests", () => {
  it("GET / should return the required payload", async () => {
    const response = await request(app).get("/");

    expect(response.status).toBe(200);
    expect(response.body).toEqual({
      message: "Hello from DevOps Task!",
      status: "running",
      version: config.appVersion,
    });
  });

  it("GET /health should report liveness", async () => {
    const response = await request(app).get("/health");

    expect(response.status).toBe(200);
    expect(response.body).toEqual({
      status: "healthy",
      environment: config.environment,
    });
  });

  it("GET /metrics should expose Prometheus request, error, and latency metrics", async () => {
    await request(app).get("/");
    await request(app).get("/unknown-route");

    const response = await request(app).get("/metrics");

    expect(response.status).toBe(200);
    expect(response.headers["content-type"]).toMatch(/text\/plain/);
    expect(response.text).toContain("http_requests_total");
    expect(response.text).toContain("http_errors_total");
    expect(response.text).toContain("http_request_duration_seconds");
  });

  it("Unknown endpoint should return 404", async () => {
    const response = await request(app).get("/unknown-route");

    expect(response.status).toBe(404);
    expect(response.body).toEqual({
      status: "error",
      message: "Route not found",
    });
  });
});
