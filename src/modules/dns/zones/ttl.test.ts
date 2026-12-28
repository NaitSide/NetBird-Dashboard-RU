import { describe, expect, it } from "vitest";
import { locales } from "@/i18n/locales";
import { createTranslations } from "@/i18n/translate";
import { getTTLLabel } from "./ttl";

const russian = createTranslations("ru", locales["ru"].messages);

describe("DNS TTL display", () => {
  it.each([
    [1, "1 Sec.", "1 с"],
    [59, "59 Sec.", "59 с"],
    [60, "1 Min.", "1 мин"],
    [90, "1.5 Min.", "1.5 мин"],
    [3600, "1 Hour", "1 час"],
    [7200, "2 Hours", "2 часа"],
    [86400, "1 Day", "1 день"],
    [172800, "2 Days", "2 дня"],
  ])(
    "formats %i seconds without changing the stored value",
    (seconds, en, zh) => {
      expect(getTTLLabel(seconds)).toBe(en);
      expect(getTTLLabel(seconds, russian)).toBe(zh);
    },
  );
});
