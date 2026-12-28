import type { Meta, StoryObj } from "@storybook/nextjs-vite";
import type { ComponentType } from "react";
import { expect, screen, waitFor, within } from "storybook/test";
import NameserversPage from "@/app/(dashboard)/dns/nameservers/page";
import PeersPage from "@/app/(dashboard)/peers/page";
import { formatRelativeDate } from "@/i18n/date-time";
import { LocaleProvider } from "@/i18n/LocaleProvider";
import { click, clickRole, inLayout, nav, text } from "@/storybook/core";
import { peers } from "@/storybook/fixtures";

function localizedPage(Page: ComponentType) {
  const Dashboard = inLayout(Page);
  return function DashboardWithLocale() {
    return (
      <LocaleProvider>
        <Dashboard />
      </LocaleProvider>
    );
  };
}

const meta: Meta = {
  title: "Pages/Core/Localized Tables",
  parameters: nav("/peers"),
  render: localizedPage(PeersPage),
};
export default meta;

async function switchToRussian() {
  await clickRole("button", "Interface language");
  await clickRole("menuitemradio", "Русский");
}

export const PeersInRussian: StoryObj<typeof meta> = {
  parameters: nav("/peers"),
  render: localizedPage(PeersPage),
  play: async () => {
    await text("olivias-macbook-pro");
    await switchToRussian();
    await expect(
      await screen.findByText(/К вашей сети подключены устройства/),
    ).toBeVisible();
    await expect(
      await screen.findByRole("button", { name: /Не прошли проверку/ }),
    ).toBeVisible();
    await expect(
      await screen.findByRole("button", { name: /Исключения/ }),
    ).toBeVisible();
    await expect(
      await screen.findByPlaceholderText("Имя, IP, MAC, владелец, группа…"),
    ).toBeVisible();
    await expect(
      await screen.findByRole("columnheader", { name: "Был в сети" }),
    ).toBeVisible();
    const offline = peers.find((peer) => !peer.connected && peer.last_seen)!;
    const relativeDate = formatRelativeDate(
      new Date(offline.last_seen),
      "ru",
    );
    const offlineRow = await screen.findByRole("row", {
      name: new RegExp(offline.name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")),
    });
    await expect(within(offlineRow).getByText(relativeDate)).toBeVisible();
    await click(screen.findByTestId("table-filters-button"));
    await waitFor(async () => {
      await expect(
        screen.getByRole("button", { name: "ОС" }),
      ).toBeVisible();
    });
  },
};

export const SwitchLanguageWithActiveFilter: StoryObj<typeof meta> = {
  parameters: nav("/dns/nameservers"),
  render: localizedPage(NameserversPage),
  play: async () => {
    await click(screen.findByTestId("table-filters-button"));
    await click(screen.findByTestId("table-filter-enabled"));
    await click(screen.findByTestId("radio-option-active"));
    await expect(
      await screen.findByRole("button", { name: "Status: Active" }),
    ).toBeVisible();

    await switchToRussian();
    await expect(
      await screen.findByRole("button", { name: /Статус:.*Активен/ }),
    ).toBeVisible();
    await expect(
      await screen.findByRole("button", { name: "Убрать фильтр «Статус»" }),
    ).toBeVisible();
    await expect(
      await screen.findByRole("columnheader", { name: "Обслуживаемые домены" }),
    ).toBeVisible();
  },
};
