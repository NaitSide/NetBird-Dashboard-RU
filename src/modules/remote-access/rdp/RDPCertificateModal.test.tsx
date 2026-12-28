import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";
import { LocaleProvider, useDashboardLocale } from "@/i18n/LocaleProvider";
import { RDPCertificateModal } from "./RDPCertificateModal";
import { FINGERPRINT_CALCULATION_FAILED } from "./useRDPCertificateHandler";

function Fixture() {
  const { setLocale } = useDashboardLocale();
  return (
    <>
      <button onClick={() => setLocale("ru")}>Russian</button>
      <RDPCertificateModal
        open
        certificateInfo={{
          hostname: "peer-a",
          isChange: false,
          certificate: {
            hostname: "peer-a",
            fingerprint: FINGERPRINT_CALCULATION_FAILED,
            parseFailed: true,
          },
        }}
        onAccept={() => {}}
        onReject={() => {}}
      />
    </>
  );
}

afterEach(() => {
  cleanup();
  localStorage.clear();
});

describe("RDP certificate localization", () => {
  it("updates parsing and fingerprint feedback while keeping the host identity", () => {
    localStorage.setItem("netbird-locale","en");
    render(
      <LocaleProvider>
        <Fixture />
      </LocaleProvider>,
    );
    expect(
      screen.getAllByText("Unable to parse").length,
    ).toBeGreaterThanOrEqual(2);
    fireEvent.click(screen.getByText("Russian"));
    expect(screen.getAllByText("Не удалось разобрать данные").length).toBeGreaterThanOrEqual(2);
    expect(screen.getByText("Не удалось вычислить отпечаток")).toBeTruthy();
    expect(screen.getAllByText("peer-a").length).toBeGreaterThanOrEqual(1);
    expect(screen.queryByText(FINGERPRINT_CALCULATION_FAILED)).toBeNull();
  });
});
