import { navigateTo } from "../helpers/auth";
import { expect, test } from "../helpers/fixtures";

test("switches the dashboard language and remembers the preference", async ({
  dashboardAsOwner: page,
}) => {
  await navigateTo(page, "/groups");
  try {
    await page.getByRole("button", { name: "Interface language" }).click();
    await page.getByRole("menuitemradio", { name: "Русский" }).click();
    await expect(page.locator("html")).toHaveAttribute("lang", "ru");
    await expect(
      page.getByRole("heading", { name: /Группы/ }).first(),
    ).toBeVisible();

    await expect(page.getByPlaceholder("Поиск группы по имени…")).toBeVisible();
    await expect(
      page.getByRole("columnheader", { name: "Имя" }),
    ).toBeVisible();
    await page.getByTestId("table-filters-button").click();
    await page.getByTestId("table-filter-in_use").click();
    await page.getByTestId("radio-option-used").click();
    await expect(
      page.getByRole("button", { name: /Использование:.*Используется/ }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Язык интерфейса" }).click();
    await page.getByRole("menuitemradio", { name: "English" }).click();
    await expect(
      page.getByRole("button", { name: "Usage: Used" }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Remove Usage filter" }).click();
    await page.getByRole("button", { name: "Interface language" }).click();
    await page.getByRole("menuitemradio", { name: "Русский" }).click();

    await page.reload();
    await expect(page.getByRole("button", { name: "Язык интерфейса" })).toBeVisible();
    await page.getByRole("button", { name: "Язык интерфейса" }).click();
    await expect(
      page.getByRole("menuitemradio", { name: "Русский" }),
    ).toHaveAttribute("aria-checked", "true");

    await page.getByRole("menuitemradio", { name: "Русский" }).click();
    await navigateTo(page, "/dns/zones");
    await page.getByTestId("add-dns-zone").click();
    await page.getByTestId("dns-zone-domain-input").fill("invalid domain");
    await expect(
      page.getByText("Укажите корректный домен, например example.com или intra.example.com"),
    ).toBeVisible();
    await expect(page.getByTestId("submit-dns-zone")).toBeDisabled();
    await page.getByRole("button", { name: "Отмена", exact: true }).click();
    await page.getByRole("button", { name: "Язык интерфейса" }).click();
    await page.getByRole("menuitemradio", { name: "English" }).click();
    await expect(page.locator("html")).toHaveAttribute("lang", "en");
  } finally {
    await page.evaluate(() => localStorage.removeItem("netbird-locale"));
    await page.reload();
  }
});
