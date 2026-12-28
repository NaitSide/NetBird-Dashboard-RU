import { ToggleSwitch } from "@components/ToggleSwitch";
import * as React from "react";
import { useTranslations } from "@/i18n/LocaleProvider";
import { ExitNode } from "@/interfaces/ExitNode";
import { useExitNodes } from "@/modules/exit-nodes/ExitNodesProvider";
import { useExitNodePermissions } from "@/modules/exit-nodes/useExitNodePermissions";

type Props = {
  exitNode: ExitNode;
};

export default function ExitNodeActiveCell({ exitNode }: Readonly<Props>) {
  const t = useTranslations();
  const permission = useExitNodePermissions();
  const { updateExitNode } = useExitNodes();

  const toggle = (enabled: boolean) =>
    updateExitNode(
      exitNode,
      { enabled },
      enabled ? t("exitNodes.enabled") : t("exitNodes.disabled"),
    );

  return (
    <div className={"flex"} onClick={(e) => e.stopPropagation()}>
      <ToggleSwitch
        checked={exitNode.enabled}
        size={"small"}
        onClick={() => toggle(!exitNode.enabled)}
        disabled={!permission?.update}
        aria-label={t("exitNodes.enableNamed", { name: exitNode.name })}
      />
    </div>
  );
}
