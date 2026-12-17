import { describe, expect, it } from "vitest";
import { appRedirectUrl, isAppState } from "./app-flow";

describe("Oura connect from the iPhone app", () => {
  it("knows a state made by the app by its prefix", () => {
    expect(isAppState("app.abc_DEF-123")).toBe(true);
    expect(isAppState("abc_DEF-123")).toBe(false);
    expect(isAppState("xapp.abc")).toBe(false);
    expect(isAppState("")).toBe(false);
    expect(isAppState(null)).toBe(false);
  });

  it("builds the redirect back to the app", () => {
    expect(appRedirectUrl("connected")).toBe("specimen://oura?status=connected");
    expect(appRedirectUrl("connected", "")).toBe("specimen://oura?status=connected");
    expect(appRedirectUrl("sync_failed", "Oura sleep failed (500)")).toBe(
      "specimen://oura?status=sync_failed&message=Oura+sleep+failed+%28500%29",
    );
  });

  it("encodes a message so it cannot add or change parameters", () => {
    const url = new URL(appRedirectUrl("error", "a&status=connected#x=1 — é"));
    expect(url.protocol).toBe("specimen:");
    expect(url.searchParams.get("status")).toBe("error");
    expect(url.searchParams.get("message")).toBe("a&status=connected#x=1 — é");
    expect([...url.searchParams.keys()]).toEqual(["status", "message"]);
  });
});
