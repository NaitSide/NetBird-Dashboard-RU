import { cleanup, render } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";
import { LocaleProvider } from "@/i18n/LocaleProvider";
import { localeStorageKey } from "@/i18n/locales";
import ExpirationDateRow from "./ExpirationDateRow";

afterEach(() => {
  cleanup();
  localStorage.removeItem(localeStorageKey);
});

describe("ExpirationDateRow", () => {
  it.each(["ru", "en"])("renders API timestamps and Dates in %s", (locale) => {
    localStorage.setItem(localeStorageKey, locale);
    const expires = "2026-12-29T12:00:00Z";
    const view = (date: string | Date) => (
      <LocaleProvider>
        <ExpirationDateRow date={date} />
      </LocaleProvider>
    );
    const { container, rerender } = render(view(expires));
    const text = container.textContent;
    expect(text).toContain(locale === "ru" ? "дек" : "Dec");
    expect(text).toContain("2026");
    rerender(view(new Date(expires)));
    expect(container.textContent).toBe(text);
    rerender(view("invalid"));
    expect(container.textContent).toBe("-");
  });
});
