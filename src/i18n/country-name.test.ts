import { describe, expect, it } from "vitest";
import { getCountryName } from "./country-name";

describe("country display names", () => {
  it("preserves the English server name and translates a valid region code", () => {
    expect(getCountryName("DE", "Germany", "en")).toBe("Germany");
    expect(getCountryName("de", "Germany", "ru")).toBe("Германия");
  });
  it("keeps unknown and invalid server values without throwing", () => {
    expect(getCountryName("XY", "Custom region", "ru")).toBe(
      "Custom region",
    );
    expect(getCountryName("invalid", "Custom region", "ru")).toBe(
      "Custom region",
    );
  });
});
