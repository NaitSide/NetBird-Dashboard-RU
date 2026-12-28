import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";
import { LocaleProvider, useDashboardLocale } from "@/i18n/LocaleProvider";
import { FeatureCardStatus } from "./FeatureCard";

function Fixture() {
  const { setLocale } = useDashboardLocale();
  return (
    <>
      <button onClick={() => setLocale("ru")}>Russian</button>
      <FeatureCardStatus enabled />
      <FeatureCardStatus enabled={false} />
    </>
  );
}

afterEach(() => {
  cleanup();
  localStorage.clear();
});

describe("feature status language", () => {
  it("updates both status labels on mounted cards", () => {
    localStorage.setItem("netbird-locale","en");
    render(
      <LocaleProvider>
        <Fixture />
      </LocaleProvider>,
    );
    expect(screen.getByText("Enabled")).toBeTruthy();
    expect(screen.getByText("Disabled")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Russian" }));
    expect(screen.getByText("Включено")).toBeTruthy();
    expect(screen.getByText("Отключено")).toBeTruthy();
  });
});
