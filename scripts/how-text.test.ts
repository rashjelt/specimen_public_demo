import { describe, expect, it } from "vitest";
import { readHowAreas, readHowBoxes, words } from "./how-text";

// How the app works (Specimen's Insights → How the app works) lives in
// ios/HealthApp/Views/HowText.swift, edited by hand; the full detail is in
// docs/how-the-app-works.md. Limits: the user's request (2026-11-21).
const MAX_INTRO_WORDS = 15;
const MAX_BULLETS = 5;
const MAX_WORDS = 160;

describe("How the app works text", () => {
  const areas = readHowAreas();
  const boxes = readHowBoxes();

  it("reads every area, topic and box", () => {
    expect(areas.length).toBeGreaterThanOrEqual(7);
    expect(areas.flatMap((a) => a.topics).length).toBeGreaterThanOrEqual(21);
    expect(boxes.map((b) => b.id).sort()).toEqual(["substances-sleep", "supplements-sleep"]);
  });

  it("has unique area ids and topic ids unique in their area", () => {
    const ids = areas.map((a) => a.id);
    expect(new Set(ids).size).toBe(ids.length);
    for (const a of areas) {
      const topicIds = a.topics.map((t) => t.id);
      expect(new Set(topicIds).size, a.id).toBe(topicIds.length);
    }
  });

  it("keeps each area's intro to one sentence of at most 15 words", () => {
    for (const a of areas) {
      expect(words(a.intro), a.id).toBeLessThanOrEqual(MAX_INTRO_WORDS);
      expect(a.intro.replace(/\.$/, "").includes(". "), a.id).toBe(false);
    }
  });

  it("keeps every topic and box to at most 5 bullets and 160 words, none empty", () => {
    const all = [...areas.flatMap((a) => a.topics.map((t) => ({ where: `${a.id}#${t.id}`, items: t.items }))), ...boxes.map((b) => ({ where: b.id, items: b.items }))];
    for (const { where, items } of all) {
      expect(items.length, where).toBeGreaterThan(0);
      expect(items.length, where).toBeLessThanOrEqual(MAX_BULLETS);
      expect(items.every((x) => x.trim().length > 0), where).toBe(true);
      expect(items.reduce((n, x) => n + words(x), 0), where).toBeLessThanOrEqual(MAX_WORDS);
    }
  });
});
