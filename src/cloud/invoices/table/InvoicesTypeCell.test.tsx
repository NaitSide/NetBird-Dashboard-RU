import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { Invoice } from "@/cloud/msp/interfaces/Invoice";
import { LocaleProvider, useDashboardLocale } from "@/i18n/LocaleProvider";
import InvoicesTypeCell from "./InvoicesTypeCell";

vi.mock("@/cloud/distributor/contexts/DistributorProvider", () => ({
  useDistributor: () => ({ isActive: false }),
}));

function Fixture() {
  const { setLocale } = useDashboardLocale();
  return (
    <>
      <button onClick={() => setLocale("ru")}>Russian</button>
      <InvoicesTypeCell invoice={{ type: "account" } as Invoice} />
    </>
  );
}

afterEach(() => {
  cleanup();
  localStorage.clear();
});

describe("invoice types", () => {
  it("keeps an account invoice classified as an account when language changes", () => {
    localStorage.setItem("netbird-locale","en");
    render(
      <LocaleProvider>
        <Fixture />
      </LocaleProvider>,
    );
    expect(screen.getByText("Account")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Russian" }));
    expect(screen.getByText("Аккаунт")).toBeTruthy();
    expect(screen.queryByText("Клиент")).toBeNull();
  });
});
