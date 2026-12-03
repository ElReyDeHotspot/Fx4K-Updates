import { InseegoInfo } from "@/components/inseego";
import InseegoIMEIRepair from "@/components/system-settings/inseego-imei-repair";
import InseegoFirmwareOTA from "@/components/system-settings/inseego-firmware-ota";

export default function SystemSettingsPage() {
  return <div className="grid gap-5"><h1 className="text-2xl font-semibold">System settings</h1><InseegoFirmwareOTA /><InseegoIMEIRepair /><InseegoInfo /></div>;
}
