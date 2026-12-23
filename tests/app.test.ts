import { describe, it, expect } from "vitest";
import request from "supertest";
import app from "../src/app";

describe("Application API Tests", () => {
  it("GET / should return 200", async () => {
    const response = await request(app).get("/");

    expect(response.status).toBe(200);
  });

  it("GET /health should return 200", async () => {
    const response = await request(app).get("/health");

    expect(response.status).toBe(200);
  });

  it("GET /metrics should return Prometheus metrics", async () => {
    const response = await request(app).get("/metrics");

    expect(response.status).toBe(200);
    expect(response.text).toContain("http_requests_total");
  });

  it("Unknown endpoint should return 404", async () => {
    const response = await request(app).get("/unknown-route");

    expect(response.status).toBe(404);
  });
});
