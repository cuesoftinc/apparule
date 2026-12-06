// B7 sub-screen — Edit Profile.
import type { Metadata } from "next";
import { EditProfilePane } from "@/components/dashboard/settings/EditProfilePane";

export const metadata: Metadata = {
  title: "Edit profile — Apparule",
};

export default function EditProfilePage() {
  return <EditProfilePane />;
}
