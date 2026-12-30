import { TooltipProvider } from "@components/Tooltip";
import * as Tabs from "@radix-ui/react-tabs";
import { cleanup, render, screen } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
import { LocaleProvider } from "@/i18n/LocaleProvider";
import { localeStorageKey } from "@/i18n/locales";
import SetupKeysTab from "./SetupKeysTab";

vi.mock("next/navigation", () => ({ usePathname: () => "/settings" }));
vi.mock("@/contexts/PermissionsProvider", () => ({
  usePermissions: () => ({
    permission: { setup_keys: { read: true, create: true }, groups: {} },
  }),
}));
vi.mock("@utils/api", () => ({
  default: () => ({
    data: [
      {
        id: "1",
        name: "Test registration",
        type: "one-off",
        expires: "2026-12-29T12:00:00Z",
        last_used: "2026-12-28T12:00:00Z",
        auto_groups: [],
        used_times: 1,
        valid: false,
      },
    ],
    isLoading: false,
  }),
  useApiCall: () => ({}),
}));

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  localStorage.removeItem(localeStorageKey);
});

it.each(["ru", "en"])(
  "opens setup keys with an existing key in %s",
  async (locale) => {
    vi.stubGlobal(
      "ResizeObserver",
      class {
        observe() {}
        unobserve() {}
        disconnect() {}
      },
    );
    localStorage.setItem(localeStorageKey, locale);
    render(
      <LocaleProvider>
        <TooltipProvider>
          <Tabs.Root defaultValue="setup-keys">
            <SetupKeysTab />
          </Tabs.Root>
        </TooltipProvider>
      </LocaleProvider>,
    );
    await screen.findByText("Test registration", {}, { timeout: 10000 });
    expect(screen.getByTestId("open-create-setup-key")).toBeTruthy();
    expect(
      screen.getByText(locale === "ru" ? /дек.*2026/ : /Dec 2026/),
    ).toBeTruthy();
  },
  15000,
);
