import { getDefaultConfig } from "@rainbow-me/rainbowkit";
import { sepolia } from "wagmi/chains";

export const config = getDefaultConfig({
  appName: "FlexxPay",
  projectId: "4d1bb01f1146b1cc4e44e4728e331bd5",
  chains: [sepolia],
  ssr: true,
});