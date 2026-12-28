import type { Meta, StoryObj } from "@storybook/nextjs-vite";
import { expect, screen } from "storybook/test";
import GroupsPage from "@/app/(dashboard)/groups/page";
import { LocaleProvider } from "@/i18n/LocaleProvider";
import { clickRole, inLayout, nav } from "@/storybook/core";

const GroupsDashboard = inLayout(GroupsPage);
const meta: Meta = {
  title: "Pages/Core/Localized Dashboard",
  parameters: nav("/groups"),
  render: () => (
    <LocaleProvider>
      <GroupsDashboard />
    </LocaleProvider>
  ),
};
export default meta;

async function switchToRussian() {
  await clickRole("button", "Interface language");
  await clickRole("menuitemradio", "Русский");
}

export const Russian: StoryObj<typeof meta> = {
  play: async () => {
    await switchToRussian();
    await expect(
      await screen.findByRole("heading", { name: /Группы/ }),
    ).toBeVisible();
    await expect(
      await screen.findByPlaceholderText("Поиск группы по имени…"),
    ).toBeVisible();
    await expect(
      await screen.findByRole("columnheader", { name: "Имя" }),
    ).toBeVisible();
  },
};
