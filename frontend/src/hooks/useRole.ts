import { useAccount, useReadContract } from "wagmi";
import { FLEXXPAY_ADDRESS, FLEXXPAY_ABI } from "@/config/contracts";

export type Role = "admin" | "seller" | "buyer" | "disconnected";

export function useRole(): { role: Role; address: string | undefined } {
  const { address, isConnected } = useAccount();

  const { data: owner } = useReadContract({
    address: FLEXXPAY_ADDRESS,
    abi: FLEXXPAY_ABI,
    functionName: "owner",
  });

  const { data: isSeller } = useReadContract({
    address: FLEXXPAY_ADDRESS,
    abi: FLEXXPAY_ABI,
    functionName: "approvedSellers",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  if (!isConnected || !address) return { role: "disconnected", address: undefined };
  if (owner && address.toLowerCase() === (owner as string).toLowerCase()) return { role: "admin", address };
  if (isSeller) return { role: "seller", address };
  return { role: "buyer", address };
}