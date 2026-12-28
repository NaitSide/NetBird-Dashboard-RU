import { describe, expect, it, vi } from "vitest";
import { locales } from "@/i18n/locales";
import { createTranslations, englishTranslations } from "@/i18n/translate";
import { IronRDPWASMBridge } from "./ironrdp-wasm-bridge";
import { formatRDCleanPathError, getRDPErrorMessage } from "./rdp-errors";

const russian = createTranslations("ru", locales["ru"].messages);
const ironError = (kind: number, backtrace = "") => ({
  __wbg_ptr: 1,
  kind: () => kind,
  backtrace: () => backtrace,
});

describe("RDP error messages", () => {
  it.each([
    [1, "Incorrect username or password.", "Неверное имя пользователя или пароль."],
    [
      2,
      "Login failed. Check your username and password.",
      "Не удалось войти. Проверьте имя пользователя и пароль.",
    ],
    [3, "The remote host denied access.", "Удалённый узел отказал в доступе."],
    [
      4,
      "Could not establish the RDP connection to the host.",
      "Не удалось подключиться к узлу по RDP.",
    ],
    [5, "Could not reach the remote host.", "Удалённый узел недоступен."],
    [
      6,
      "RDP negotiation failed. The host may not support the required security protocol.",
      "Ошибка согласования параметров RDP. Возможно, узел не поддерживает требуемый протокол безопасности.",
    ],
  ])("localizes structured error kind %i", (kind, en, zh) => {
    expect(getRDPErrorMessage(ironError(kind as number))).toBe(en);
    expect(getRDPErrorMessage(ironError(kind as number), russian)).toBe(zh);
  });

  it("localizes socket errors while preserving the numeric diagnostic code", () => {
    const error = ironError(0, "[proxy] WSA last error = 10061");
    expect(getRDPErrorMessage(error)).toBe(
      "Connection failed: connection refused (WSA 10061)",
    );
    expect(getRDPErrorMessage(error, russian)).toBe(
      "Ошибка подключения: соединение отклонено (WSA 10061)",
    );
    expect(formatRDCleanPathError("WSA last error = 99999", russian)).toBe(
      "Ошибка подключения: неизвестная ошибка (WSA 99999)",
    );
    expect(formatRDCleanPathError("HTTP status code = 502", russian)).toBe(
      "Ошибка подключения: HTTP 502",
    );
  });

  it("retains unrecognized remote reasons and handles broken foreign errors", () => {
    expect(
      getRDPErrorMessage(
        ironError(0, '[IO channel] reason: unhandled PDU: "Update PDU"'),
        russian,
      ),
    ).toBe('Ошибка сеанса RDP: unhandled PDU: "Update PDU"');
    expect(
      getRDPErrorMessage(new Error("remote-specific diagnostic"), russian),
    ).toBe("remote-specific diagnostic");
    expect(
      getRDPErrorMessage(
        {
          __wbg_ptr: 1,
          kind: () => {
            throw new Error("disposed");
          },
        },
        russian,
      ),
    ).toBe("Не удалось подключиться по RDP");
    expect(getRDPErrorMessage(null, russian)).toBe("Не удалось подключиться по RDP");
  });

  it("uses the current translator without replacing a bridge instance", async () => {
    let t = englishTranslations;
    const bridge = new IronRDPWASMBridge((...args) => t(...args));
    vi.spyOn(bridge, "initialize").mockResolvedValue();
    await expect(
      bridge.connect("peer-a", 3389, "user", "password"),
    ).rejects.toThrow("IronRDP module not loaded");
    t = russian;
    await expect(
      bridge.connect("peer-a", 3389, "user", "password"),
    ).rejects.toThrow("Модуль IronRDP не загружен");
  });
});
