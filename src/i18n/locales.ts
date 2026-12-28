import { enUS, ru as ruCalendar } from "react-day-picker/locale";
import type { AbstractIntlMessages } from "use-intl/core";
import en from "./messages/en.json";
import ru from "./messages/ru.json";

export const defaultLocale = "en";
export const initialLocale: Locale = "ru";
export const localeStorageKey = "netbird-locale";

export const locales = {
  en: {
    label: "English",
    direction: "ltr",
    calendarLocale: enUS,
    messages: en,
  },
  ru: {
    label: "Русский",
    direction: "ltr",
    calendarLocale: ruCalendar,
    messages: ru,
  },
} as const satisfies Record<
  string,
  {
    label: string;
    direction: "ltr" | "rtl";
    calendarLocale: typeof enUS;
    messages: AbstractIntlMessages;
  }
>;

export type Locale = keyof typeof locales;
export const localeIds = Object.keys(locales) as Locale[];

export function isLocale(value: string): value is Locale {
  return Object.hasOwn(locales, value);
}
