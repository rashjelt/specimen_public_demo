import { readFileSync } from "node:fs";

/**
 * The areas, topics and Insights boxes of How the app works, read from
 * Specimen's `ios/HealthApp/Views/HowText.swift` (the file you edit). Used by
 * `scripts/how-text.test.ts` and `scripts/doc-map.test.ts`.
 */
export const HOW_TEXT = "ios/HealthApp/Views/HowText.swift";

export type HowTopic = { id: string; title: string; items: string[] };
export type HowArea = { id: string; title: string; intro: string; topics: HowTopic[] };
export type HowBox = { id: string; title: string; items: string[] };

/** Swift string literals in a slice of the file, unescaped enough to check them. */
const strings = (text: string) => [...text.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((m) => m[1].replace(/\\n/g, "\n").replace(/\\"/g, '"'));

export function readHowAreas(source = readFileSync(HOW_TEXT, "utf8")): HowArea[] {
  const start = source.indexOf("static let areas: [HowArea] = [");
  if (start < 0) throw new Error(`${HOW_TEXT}: no "static let areas"`);
  return source
    .slice(start)
    .split(/\n\s*HowArea\(\n/)
    .slice(1)
    .map((chunk) => {
      const area = chunk.match(/^\s*id: "([^"]+)", title: "([^"]+)",\s*intro: "((?:[^"\\]|\\.)*)"/);
      if (!area) throw new Error(`${HOW_TEXT}: an area without id, title and intro`);
      const topics = chunk
        .split(/\n\s*HowTopic\(\n/)
        .slice(1)
        .map((t) => {
          const head = t.match(/^\s*id: "([^"]+)", title: "([^"]+)"/);
          if (!head) throw new Error(`${HOW_TEXT}: a topic in ${area[1]} without id and title`);
          const itemsAt = t.indexOf("items:");
          return { id: head[1], title: head[2], items: itemsAt < 0 ? [] : strings(t.slice(itemsAt)) };
        });
      return { id: area[1], title: area[2], intro: area[3], topics };
    });
}

/** Insights' "How it's worked out" boxes (HowText.explanations). */
export function readHowBoxes(source = readFileSync(HOW_TEXT, "utf8")): HowBox[] {
  const start = source.indexOf("static let explanations");
  const end = source.indexOf("static let areas");
  if (start < 0 || end < 0) throw new Error(`${HOW_TEXT}: no "static let explanations"`);
  return [...source.slice(start, end).matchAll(/"([a-z-]+)": HowExplanation\(title: "([^"]+)", items: \[([\s\S]*?)\n {4}\]\)/g)].map(
    (m) => ({ id: m[1], title: m[2], items: strings(m[3]) }),
  );
}

/** Words in a bullet, without the numbers of a numbered line ("(1)"). */
export const words = (text: string) => text.split(/\s+/).filter((w) => w.length > 0 && !/^\(\d+\)$/.test(w)).length;
