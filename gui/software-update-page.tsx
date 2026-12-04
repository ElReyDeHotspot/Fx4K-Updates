import CustomGuiUpdateCard from "@/components/system-settings/software-update/customgui-update-card";
import InseegoFirmwareOTA from "@/components/system-settings/inseego-firmware-ota";
export default function SoftwareUpdatePage() {
  return <div className="grid gap-5"><header><h1 className="text-2xl font-semibold">Software Update</h1><p className="mt-2 text-sm text-muted-foreground">Manage QManager software updates and Inseego firmware OTA separately.</p></header><CustomGuiUpdateCard /><InseegoFirmwareOTA /></div>;
}
