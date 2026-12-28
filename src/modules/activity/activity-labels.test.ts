import { describe, expect, it } from "vitest";
import { locales } from "@/i18n/locales";
import { createTranslations } from "@/i18n/translate";
import { getActivityCategory, getActivityLabel } from "./activity-labels";

const t = createTranslations("ru", locales["ru"].messages);

describe("audit event display labels", () => {
  it("uses stable codes to localize labels and service-user categories", () => {
    expect(getActivityLabel("user.peer.add", "Peer added", t)).toBe(
      "Устройство добавлено",
    );
    expect(getActivityLabel("policy.update", "Policy updated")).toBe(
      "Policy updated",
    );
    expect(getActivityCategory("service.user", t)).toBe("Служебный пользователь");
  });
  it("keeps events from newer servers readable without inventing a label", () => {
    expect(getActivityLabel("future.event", "New server event", t)).toBe(
      "New server event",
    );
    expect(getActivityCategory("future", t)).toBe("future");
    expect(getActivityLabel("constructor", "Server value", t)).toBe(
      "Server value",
    );
  });
});
