"use client";

import { useTranslations } from "@/i18n/LocaleProvider";
import type { MessageId } from "@/i18n/translate";
import { MODEL_REFUSALS } from "@/modules/assistant/lib/contract";
import { ERROR_MESSAGES } from "@/modules/assistant/lib/session-client";

const errorKeys = new Map<string, MessageId>([
  [ERROR_MESSAGES.sessionExpired, "assistant.errors.sessionExpired"],
  [ERROR_MESSAGES.wrongAddress, "assistant.errors.wrongAddress"],
  [ERROR_MESSAGES.tooManyRequests, "assistant.errors.tooManyRequests"],
  [ERROR_MESSAGES.temporarilyUnavailable, "assistant.errors.temporarilyUnavailable"],
  [ERROR_MESSAGES.requestFailed, "assistant.errors.requestFailed"],
  [ERROR_MESSAGES.timeout, "assistant.errors.timeout"],
  [ERROR_MESSAGES.unreachable, "assistant.errors.unreachable"],
  [ERROR_MESSAGES.unexpected, "assistant.errors.unexpected"],
  [ERROR_MESSAGES.chatTooLong, "assistant.errors.chatTooLong"],
  [MODEL_REFUSALS.budgetSpent, "assistant.errors.budgetSpent"],
  [MODEL_REFUSALS.turnTooLong, "assistant.errors.turnTooLong"],
  [MODEL_REFUSALS.accountMismatch, "assistant.errors.accountMismatch"],
  [MODEL_REFUSALS.accountQuotaSpent, "assistant.errors.accountQuotaSpent"],
]);

export function AssistantErrorNotice({
  error,
}: Readonly<{ error: string | null }>) {
  const t = useTranslations();
  if (!error) return null;
  const key = errorKeys.get(error);

  return (
    <div role="alert" className="mb-6 mt-1.5 flex">
      <div className="max-w-[85%] whitespace-pre-wrap break-words rounded-lg rounded-bl-sm bg-red-950/80 border border-red-900/70 px-3 py-2 text-sm text-red-200/90">
        {key ? t(key) : error}
      </div>
    </div>
  );
}
