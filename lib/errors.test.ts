import { describe, expect, it } from "vitest";
import { DbError, must, ok } from "./errors";

describe("must / ok", () => {
  it("return the data, or throw the error with its code", () => {
    expect(must({ data: [1], error: null })).toEqual([1]);
    expect(() => must({ data: null, error: { message: "boom", code: "23505" } })).toThrow(DbError);
    try {
      ok({ error: { message: "TypeError: fetch failed", code: "" } });
    } catch (e) {
      expect(e).toBeInstanceOf(DbError);
      expect((e as DbError).code).toBe("");
      expect((e as DbError).message).toBe("TypeError: fetch failed");
    }
  });
});
