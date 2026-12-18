import { getTranslations } from "@/lib/i18n/server";
import type { Metadata } from "next";

import { AdminCronSections } from "@/components/admin/AdminCronSections";
import { requireAdminPage } from "@/lib/admin-guard";
import { listCronStatuses } from "@/lib/github-engine";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getTranslations();
  return {
    title: t("Admin · Cron & Telemetry"),
  };
}

export const dynamic = "force-dynamic";

export default async function AdminCronPage() {
  await requireAdminPage();

  const statuses = await listCronStatuses(8);

  const alertsConfigured = Boolean(
    process.env.TELEGRAM_BOT_TOKEN?.trim() &&
      process.env.TELEGRAM_ALERTS_CHAT_ID?.trim(),
  );

  return (
    <div className="flex w-full flex-col gap-5">
      <AdminCronSections
        statuses={statuses}
        alertsConfigured={alertsConfigured}
      />
    </div>
  );
}
